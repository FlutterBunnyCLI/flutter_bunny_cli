import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:universal_io/io.dart';

/// Android 15+ devices can use 16 KB memory pages, and Google Play rejects
/// app updates whose 64-bit native libraries can't load on them. A library
/// is compatible when every loadable ELF segment is aligned to 16 KB, and,
/// in an APK that stores it uncompressed, when it starts at a 16 KB offset.
///
/// See https://developer.android.com/guide/practices/page-sizes.
const pageSize16Kb = 16 * 1024;

/// ABIs the 16 KB requirement applies to (64-bit only).
const sixtyFourBitAbis = {'arm64-v8a', 'x86_64'};

/// One native library inside an APK or AAB.
class NativeLibrary {
  NativeLibrary({
    required this.entry,
    required this.abi,
    required this.name,
    required this.loadAlignment,
    required this.storedUncompressed,
    required this.dataOffset,
    required this.checkZipAlignment,
    this.contents,
  });

  /// The library's bytes, used to find which dependency ships it.
  final Uint8List? contents;

  /// Path inside the archive, e.g. `lib/arm64-v8a/libflutter.so`.
  final String entry;
  final String abi;
  final String name;

  /// Smallest alignment of the ELF's PT_LOAD segments, or null if the file
  /// isn't a readable ELF.
  final int? loadAlignment;

  final bool storedUncompressed;

  /// Offset of the file's data in the archive.
  final int dataOffset;

  /// Whether zip alignment matters (APKs; Play aligns AABs itself).
  final bool checkZipAlignment;

  bool get requires16Kb => sixtyFourBitAbis.contains(abi);

  bool get elfAligned =>
      loadAlignment != null && loadAlignment! >= pageSize16Kb;

  bool get zipAligned =>
      !checkZipAlignment ||
      !storedUncompressed ||
      dataOffset % pageSize16Kb == 0;

  bool get compatible => !requires16Kb || (elfAligned && zipAligned);

  /// Why it isn't compatible, in plain words.
  List<String> get problems => [
        if (requires16Kb && loadAlignment == null) 'not a readable ELF file',
        if (requires16Kb && loadAlignment != null && !elfAligned)
          'ELF segments aligned to ${_kb(loadAlignment!)} (needs 16 KB)',
        if (requires16Kb && !zipAligned)
          'stored uncompressed at an offset that is not 16 KB-aligned',
      ];
}

String _kb(int bytes) =>
    bytes >= 1024 ? '${bytes ~/ 1024} KB' : '$bytes bytes';

/// Reads every native library in [artifact] (an .apk or .aab).
List<NativeLibrary> scanNativeLibraries(File artifact) {
  final bytes = artifact.readAsBytesSync();
  final isApk = artifact.path.toLowerCase().endsWith('.apk');
  final libraries = <NativeLibrary>[];

  for (final entry in _ZipReader(bytes).entries()) {
    // APK: lib/<abi>/x.so   AAB: <module>/lib/<abi>/x.so
    final match =
        RegExp(r'(?:^|/)lib/([^/]+)/([^/]+\.so)$').firstMatch(entry.name);
    if (match == null) continue;
    final data = entry.read();
    libraries.add(
      NativeLibrary(
        entry: entry.name,
        abi: match[1]!,
        name: match[2]!,
        loadAlignment: data == null ? null : minLoadAlignment(data),
        storedUncompressed: entry.method == 0,
        dataOffset: entry.dataOffset,
        checkZipAlignment: isApk,
        contents: data,
      ),
    );
  }
  return libraries;
}

/// The smallest `p_align` of the PT_LOAD segments in an ELF file, or null if
/// [elf] isn't a valid ELF or has no loadable segments.
int? minLoadAlignment(Uint8List elf) {
  if (elf.length < 52 ||
      elf[0] != 0x7f ||
      elf[1] != 0x45 ||
      elf[2] != 0x4c ||
      elf[3] != 0x46) {
    return null;
  }
  final is64 = elf[4] == 2;
  final endian = elf[5] == 2 ? Endian.big : Endian.little;
  final view = ByteData.sublistView(elf);

  int read(int offset, int size) => switch (size) {
        2 => view.getUint16(offset, endian),
        4 => view.getUint32(offset, endian),
        _ => view.getUint64(offset, endian),
      };

  final phOffset = is64 ? read(0x20, 8) : read(0x1C, 4);
  final phEntrySize = is64 ? read(0x36, 2) : read(0x2A, 2);
  final phCount = is64 ? read(0x38, 2) : read(0x2C, 2);

  int? minimum;
  for (var i = 0; i < phCount; i++) {
    final header = phOffset + i * phEntrySize;
    if (header + phEntrySize > elf.length) return null;
    const ptLoad = 1;
    if (read(header, 4) != ptLoad) continue;
    final align = is64 ? read(header + 0x30, 8) : read(header + 0x1C, 4);
    if (minimum == null || align < minimum) minimum = align;
  }
  return minimum;
}

/// Where a native library came from, for the report: a Flutter plugin, a
/// Maven dependency, the Flutter engine, or the app's own Dart code.
///
/// Several dependencies can ship a library with the same name, so when
/// [contents] is given, a byte-identical copy wins; otherwise every
/// candidate is listed.
String librarySource(
  String projectDir,
  String abi,
  String name, {
  Uint8List? contents,
}) {
  if (name == 'libflutter.so') return 'Flutter engine';
  if (name == 'libapp.so') return "the app's compiled Dart code";

  final candidates = <String, File>{};

  // Flutter plugins build in build/<plugin>/.
  final build = Directory(p.join(projectDir, 'build'));
  if (build.existsSync()) {
    for (final module in build.listSync().whereType<Directory>()) {
      final moduleName = p.basename(module.path);
      if (moduleName == 'app') continue;
      final intermediates = Directory(p.join(module.path, 'intermediates'));
      if (!intermediates.existsSync()) continue;
      for (final file in intermediates
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()) {
        if (p.basename(file.path) == name &&
            file.path.contains('${p.separator}$abi${p.separator}')) {
          candidates['Flutter plugin "$moduleName"'] ??= file;
        }
      }
    }
  }

  // Maven dependencies (AARs) are unpacked into Gradle's transform cache:
  // caches/<version>/transforms/<hash>/transformed/<artifact>/jni/<abi>/
  final home =
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
  if (home != null) {
    final caches = Directory(p.join(home, '.gradle', 'caches'));
    if (caches.existsSync()) {
      for (final transforms in _transformDirs(caches)) {
        for (final hash in transforms.listSync().whereType<Directory>()) {
          final transformed = Directory(p.join(hash.path, 'transformed'));
          if (!transformed.existsSync()) continue;
          for (final artifact
              in transformed.listSync().whereType<Directory>()) {
            final lib = File(p.join(artifact.path, 'jni', abi, name));
            if (lib.existsSync()) {
              candidates['dependency "${p.basename(artifact.path)}"'] ??= lib;
            }
          }
        }
      }
    }
  }

  if (candidates.isEmpty) return 'unknown dependency';
  if (contents != null) {
    for (final entry in candidates.entries) {
      if (entry.value.lengthSync() == contents.length &&
          _sameBytes(entry.value.readAsBytesSync(), contents)) {
        return entry.key;
      }
    }
  }
  if (candidates.length == 1) return candidates.keys.single;
  return 'one of: ${candidates.keys.join(', ')}';
}

bool _sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Iterable<Directory> _transformDirs(Directory caches) sync* {
  for (final dir in caches.listSync().whereType<Directory>()) {
    final name = p.basename(dir.path);
    if (name.startsWith('transforms-')) yield dir;
    final nested = Directory(p.join(dir.path, 'transforms'));
    if (nested.existsSync()) yield nested;
  }
}

/// Minimal zip reader: the central directory, plus each entry's data.
class _ZipReader {
  _ZipReader(this.bytes) : _view = ByteData.sublistView(bytes);

  final Uint8List bytes;
  final ByteData _view;

  int _u16(int o) => _view.getUint16(o, Endian.little);
  int _u32(int o) => _view.getUint32(o, Endian.little);

  Iterable<_ZipEntry> entries() sync* {
    // End of central directory: signature 0x06054b50, within the last
    // 64 KB + 22 bytes (the comment is at most 64 KB).
    var eocd = -1;
    final stop = bytes.length - 22 - 0xFFFF;
    for (var i = bytes.length - 22; i >= 0 && i >= stop; i--) {
      if (_u32(i) == 0x06054b50) {
        eocd = i;
        break;
      }
    }
    if (eocd < 0) throw const FormatException('Not a zip file');

    final count = _u16(eocd + 10);
    var offset = _u32(eocd + 16);
    for (var i = 0; i < count; i++) {
      if (_u32(offset) != 0x02014b50) {
        throw const FormatException('Corrupt zip central directory');
      }
      final method = _u16(offset + 10);
      final compressedSize = _u32(offset + 20);
      final size = _u32(offset + 24);
      final nameLength = _u16(offset + 28);
      final extraLength = _u16(offset + 30);
      final commentLength = _u16(offset + 32);
      final localHeader = _u32(offset + 42);
      final name = String.fromCharCodes(
        bytes.sublist(offset + 46, offset + 46 + nameLength),
      );
      final localNameLength = _u16(localHeader + 26);
      final localExtraLength = _u16(localHeader + 28);
      yield _ZipEntry(
        this,
        name: name,
        method: method,
        compressedSize: compressedSize,
        size: size,
        dataOffset: localHeader + 30 + localNameLength + localExtraLength,
      );
      offset += 46 + nameLength + extraLength + commentLength;
    }
  }
}

class _ZipEntry {
  _ZipEntry(
    this._zip, {
    required this.name,
    required this.method,
    required this.compressedSize,
    required this.size,
    required this.dataOffset,
  });

  final _ZipReader _zip;
  final String name;

  /// 0 = stored, 8 = deflated.
  final int method;
  final int compressedSize;
  final int size;
  final int dataOffset;

  /// The uncompressed contents, or null for unsupported compression.
  Uint8List? read() {
    final raw = Uint8List.sublistView(
      _zip.bytes,
      dataOffset,
      dataOffset + compressedSize,
    );
    return switch (method) {
      0 => raw,
      8 => Uint8List.fromList(ZLibDecoder(raw: true).convert(raw)),
      _ => null,
    };
  }
}
