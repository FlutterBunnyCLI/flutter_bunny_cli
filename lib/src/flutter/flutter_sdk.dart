import 'dart:convert';

import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;
import 'package:universal_io/io.dart';

/// Finds and drives the Flutter SDKs on this machine: the `flutter` on PATH
/// and, when installed, the SDKs managed by FVM.
class FlutterSdk {
  FlutterSdk({required Logger logger}) : _logger = logger;

  final Logger _logger;
  String? _fvmExecutable;
  bool _fvmChecked = false;

  /// The `fvm` executable, or `null` when FVM is not installed.
  Future<String?> fvmExecutable() async {
    if (_fvmChecked) return _fvmExecutable;
    _fvmChecked = true;

    final candidates = [
      'fvm',
      p.join(_homeDirectory, '.pub-cache', 'bin', 'fvm'),
    ];
    for (final candidate in candidates) {
      try {
        final result = await Process.run(
          candidate,
          ['--version'],
          runInShell: true,
        );
        if (result.exitCode == 0) return _fvmExecutable = candidate;
      } on ProcessException {
        continue;
      }
    }
    return null;
  }

  Future<bool> get hasFvm async => await fvmExecutable() != null;

  /// Version of the `flutter` on PATH, e.g. `3.50.1`.
  Future<String?> pathFlutterVersion() async {
    try {
      final result = await Process.run(
        'flutter',
        ['--version', '--machine'],
        runInShell: true,
      );
      if (result.exitCode != 0) return null;
      final json = _decodeObject(result.stdout.toString());
      return json?['frameworkVersion'] as String?;
    } on ProcessException {
      return null;
    }
  }

  /// Versions installed in the FVM cache.
  Future<Set<String>> fvmInstalledVersions() async {
    final fvm = await fvmExecutable();
    if (fvm == null) return {};
    final result = await Process.run(fvm, ['api', 'list'], runInShell: true);
    if (result.exitCode != 0) return {};
    final json = _decodeObject(result.stdout.toString());
    final versions = json?['versions'] as List<dynamic>? ?? const [];
    return versions
        .whereType<Map<String, dynamic>>()
        .map((v) => (v['name'] ?? v['flutterSdkVersion']) as String?)
        .whereType<String>()
        .toSet();
  }

  /// Installs [version] with FVM, downloading it if needed.
  Future<bool> fvmInstall(String version) async {
    final fvm = await fvmExecutable();
    if (fvm == null) return false;
    final progress = _logger.progress(
      'Installing Flutter $version with FVM (first install can take a while)',
    );
    final result = await Process.run(
      fvm,
      ['install', version, '--setup'],
      runInShell: true,
    );
    if (result.exitCode != 0) {
      progress.fail('Could not install Flutter $version');
      _logger.detail('${result.stdout}\n${result.stderr}');
      return false;
    }
    progress.complete('Flutter $version installed');
    return true;
  }

  /// Pins [version] for the project in [projectDir] (writes `.fvmrc`).
  Future<bool> fvmUse(String version, Directory projectDir) async {
    final fvm = await fvmExecutable();
    if (fvm == null) return false;
    final result = await Process.run(
      fvm,
      ['use', version, '--force', '--skip-pub-get'],
      workingDirectory: projectDir.path,
      runInShell: true,
    );
    if (result.exitCode != 0) {
      _logger.detail('${result.stdout}\n${result.stderr}');
    }
    return result.exitCode == 0;
  }

  /// The command the template should use to run Flutter [version]:
  /// `fvm spawn <version>` with FVM, otherwise `flutter`.
  Future<String> commandFor(String version) async {
    final fvm = await fvmExecutable();
    return fvm == null ? 'flutter' : '$fvm spawn $version';
  }

  /// How to run `flutter` inside [projectDir]: through FVM when the project
  /// pins a version in `.fvmrc`, otherwise the `flutter` on PATH.
  static Future<(String, List<String>)> flutterInvocation(
    String projectDir,
  ) async {
    final pinned = File(p.join(projectDir, '.fvmrc')).existsSync();
    if (pinned) {
      final fvm = await FlutterSdk(logger: Logger()).fvmExecutable();
      if (fvm != null) return (fvm, ['flutter']);
    }
    return ('flutter', <String>[]);
  }

  /// The version pinned in [projectDir]'s `.fvmrc`, if any.
  static String? pinnedVersion(String projectDir) {
    final file = File(p.join(projectDir, '.fvmrc'));
    if (!file.existsSync()) return null;
    return _decodeObject(file.readAsStringSync())?['flutter'] as String?;
  }

  static String get _homeDirectory =>
      Platform.environment['HOME'] ??
      Platform.environment['USERPROFILE'] ??
      '.';

  static Map<String, dynamic>? _decodeObject(String text) {
    final start = text.indexOf('{');
    if (start < 0) return null;
    try {
      return jsonDecode(text.substring(start)) as Map<String, dynamic>;
    } on FormatException {
      return null;
    }
  }
}
