import 'dart:typed_data';

import 'package:flutter_bunny/src/doctor/page_size_check.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:universal_io/io.dart';

/// A minimal ELF file with one PT_LOAD program header per [alignments].
Uint8List elf({required List<int> alignments, bool is64 = true}) {
  final headerSize = is64 ? 64 : 52;
  final phSize = is64 ? 56 : 32;
  final bytes = ByteData(headerSize + phSize * alignments.length);
  bytes
    ..setUint32(0, 0x7f454c46) // \x7fELF (big-endian write of the magic)
    ..setUint8(4, is64 ? 2 : 1)
    ..setUint8(5, 1); // little-endian
  if (is64) {
    bytes
      ..setUint64(0x20, headerSize, Endian.little)
      ..setUint16(0x36, phSize, Endian.little)
      ..setUint16(0x38, alignments.length, Endian.little);
  } else {
    bytes
      ..setUint32(0x1C, headerSize, Endian.little)
      ..setUint16(0x2A, phSize, Endian.little)
      ..setUint16(0x2C, alignments.length, Endian.little);
  }
  for (var i = 0; i < alignments.length; i++) {
    final header = headerSize + i * phSize;
    bytes.setUint32(header, 1, Endian.little); // PT_LOAD
    if (is64) {
      bytes.setUint64(header + 0x30, alignments[i], Endian.little);
    } else {
      bytes.setUint32(header + 0x1C, alignments[i], Endian.little);
    }
  }
  return bytes.buffer.asUint8List();
}

/// One file for [zip]: stored or deflated, starting at [align] if given.
class Entry {
  Entry(this.name, this.data, {this.deflate = false, this.align});

  final String name;
  final Uint8List data;
  final bool deflate;
  final int? align;
}

/// Writes a zip with [entries], padding local headers' extra field so a
/// stored entry's data starts at a multiple of its [Entry.align].
Uint8List zip(List<Entry> entries) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  void u16(BytesBuilder b, int v) =>
      b.add((ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  void u32(BytesBuilder b, int v) =>
      b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());

  for (final e in entries) {
    final stored = e.deflate
        ? Uint8List.fromList(ZLibEncoder(raw: true).convert(e.data))
        : e.data;
    final offset = out.length;
    final name = e.name.codeUnits;
    var extra = 0;
    if (e.align != null) {
      final dataStart = offset + 30 + name.length;
      extra = (e.align! - dataStart % e.align!) % e.align!;
    }
    u32(out, 0x04034b50);
    u16(out, 20);
    u16(out, 0);
    u16(out, e.deflate ? 8 : 0);
    u32(out, 0);
    u32(out, 0); // crc (not checked)
    u32(out, stored.length);
    u32(out, e.data.length);
    u16(out, name.length);
    u16(out, extra);
    out
      ..add(name)
      ..add(Uint8List(extra))
      ..add(stored);

    u32(central, 0x02014b50);
    u16(central, 20);
    u16(central, 20);
    u16(central, 0);
    u16(central, e.deflate ? 8 : 0);
    u32(central, 0);
    u32(central, 0);
    u32(central, stored.length);
    u32(central, e.data.length);
    u16(central, name.length);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u32(central, 0);
    u32(central, offset);
    central.add(name);
  }
  final centralOffset = out.length;
  final centralBytes = central.takeBytes();
  out.add(centralBytes);
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, entries.length);
  u16(out, entries.length);
  u32(out, centralBytes.length);
  u32(out, centralOffset);
  u16(out, 0);
  return out.takeBytes();
}

void main() {
  group('minLoadAlignment', () {
    test('smallest PT_LOAD alignment of a 64-bit ELF', () {
      expect(minLoadAlignment(elf(alignments: [0x4000, 0x1000])), 0x1000);
      expect(minLoadAlignment(elf(alignments: [0x4000, 0x10000])), 0x4000);
    });

    test('32-bit ELF', () {
      expect(minLoadAlignment(elf(alignments: [0x1000], is64: false)), 0x1000);
    });

    test('null for non-ELF data or no loadable segments', () {
      expect(minLoadAlignment(Uint8List.fromList(List.filled(80, 1))), isNull);
      expect(minLoadAlignment(elf(alignments: [])), isNull);
    });
  });

  group('scanNativeLibraries', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('bunny_16kb_'));
    tearDown(() => dir.deleteSync(recursive: true));

    File write(String name, List<Entry> entries) =>
        File(p.join(dir.path, name))..writeAsBytesSync(zip(entries));

    test('APK: aligned ELF stored at a 16 KB offset is compatible', () {
      final apk = write('app-release.apk', [
        Entry('AndroidManifest.xml', Uint8List(10)),
        Entry(
          'lib/arm64-v8a/libgood.so',
          elf(alignments: [0x4000]),
          align: pageSize16Kb,
        ),
      ]);
      final lib = scanNativeLibraries(apk).single;
      expect(lib.abi, 'arm64-v8a');
      expect(lib.name, 'libgood.so');
      expect(lib.storedUncompressed, isTrue);
      expect(lib.compatible, isTrue, reason: '${lib.problems}');
    });

    test('APK: 4 KB ELF segments are reported', () {
      final apk = write('app-release.apk', [
        Entry(
          'lib/x86_64/libold.so',
          elf(alignments: [0x1000]),
          deflate: true,
        ),
      ]);
      final lib = scanNativeLibraries(apk).single;
      expect(lib.compatible, isFalse);
      expect(lib.problems.single, contains('aligned to 4 KB'));
    });

    test('APK: uncompressed library at an unaligned offset is reported', () {
      final apk = write('app-release.apk', [
        Entry('classes.dex', Uint8List(100)),
        Entry('lib/arm64-v8a/libmisplaced.so', elf(alignments: [0x4000])),
      ]);
      final lib = scanNativeLibraries(apk).single;
      expect(lib.elfAligned, isTrue);
      expect(lib.zipAligned, isFalse);
      expect(lib.problems.single, contains('not 16 KB-aligned'));
    });

    test('32-bit ABIs are exempt', () {
      final apk = write('app-release.apk', [
        Entry('lib/armeabi-v7a/libold.so', elf(alignments: [0x1000])),
      ]);
      expect(scanNativeLibraries(apk).single.compatible, isTrue);
    });

    test('AAB: Play aligns the zip, so only the ELF is checked', () {
      final aab = write('app-release.aab', [
        Entry('base/manifest/AndroidManifest.xml', Uint8List(10)),
        Entry('base/lib/arm64-v8a/libgood.so', elf(alignments: [0x4000])),
        Entry('base/lib/arm64-v8a/libold.so', elf(alignments: [0x1000])),
      ]);
      final libs = {for (final l in scanNativeLibraries(aab)) l.name: l};
      expect(libs['libgood.so']!.compatible, isTrue);
      expect(libs['libold.so']!.compatible, isFalse);
    });

    test('rejects files that are not zips', () {
      final file = File(p.join(dir.path, 'notes.apk'))
        ..writeAsStringSync('hello');
      expect(() => scanNativeLibraries(file), throwsFormatException);
    });
  });

  test('librarySource picks the plugin that ships identical bytes', () {
    final project = Directory.systemTemp.createTempSync('bunny_source_');
    addTearDown(() => project.deleteSync(recursive: true));
    void plugin(String name, List<int> bytes) => File(p.join(
          project.path,
          'build',
          name,
          'intermediates',
          'stripped_native_libs',
          'release',
          'out',
          'lib',
          'arm64-v8a',
          'libbunnyduplicate.so',
        ))
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes);
    plugin('plugin_a', [1, 2, 3]);
    plugin('plugin_b', [4, 5, 6]);

    expect(
      librarySource(project.path, 'arm64-v8a', 'libbunnyduplicate.so',
          contents: Uint8List.fromList([4, 5, 6])),
      'Flutter plugin "plugin_b"',
    );
    final unknown = librarySource(
      project.path,
      'arm64-v8a',
      'libbunnyduplicate.so',
      contents: Uint8List.fromList([9]),
    );
    expect(unknown, startsWith('one of: '));
    expect(unknown, contains('plugin_a'));
    expect(unknown, contains('plugin_b'));
  });

  test('librarySource names the engine and app code', () {
    expect(librarySource('.', 'arm64-v8a', 'libflutter.so'), 'Flutter engine');
    expect(
      librarySource('.', 'arm64-v8a', 'libapp.so'),
      "the app's compiled Dart code",
    );
  });
}
