import 'dart:convert';

import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;
import 'package:universal_io/io.dart';

import 'flutter_releases.dart';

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

  /// Problems this machine's toolchain will have building [release], with
  /// the fix for each. Empty when nothing is known to break.
  Future<List<String>> toolchainWarnings(FlutterRelease release) async =>
      toolchainWarningsFor(
        release,
        java: await javaMajorVersion(),
        xcode: await xcodeMajorVersion(),
      );

  /// [toolchainWarnings] for a machine with JDK [java] and Xcode [xcode]
  /// (either `null` when not installed or unknown).
  static List<String> toolchainWarningsFor(
    FlutterRelease release, {
    required int? java,
    required int? xcode,
  }) {
    final warnings = <String>[];

    // Flutter before 3.44 creates projects with Gradle 8, which can't run on
    // the Java 25 that current Android Studio bundles (24 for Gradle < 8.14).
    final maxJava = compareVersions(release.version, '3.38') >= 0 ? 24 : 23;
    if (java != null &&
        compareVersions(release.version, '3.44') < 0 &&
        java > maxJava) {
      warnings.add(
        'Android builds on Flutter ${release.minorLine} need JDK 17 or 21, but '
        'Flutter will use Java $java. Install JDK 21 (for example '
        '`brew install --cask temurin@21`) and run '
        '`flutter config --jdk-dir <path-to-jdk-21>`; that JDK also works '
        'with newer Flutter versions.',
      );
    }

    // Before 3.44, Flutter's simulator framework fails Xcode 27's
    // architecture check (seen on 3.32 and 3.38).
    if (xcode != null &&
        xcode >= 27 &&
        compareVersions(release.version, _oldestForXcode27) < 0) {
      warnings.add(
        'iOS simulator builds on Flutter ${release.minorLine} fail with Xcode '
        '$xcode (Flutter.framework "does not contain architectures"). Use '
        'Flutter $_oldestForXcode27 or newer for iOS, or Xcode 26 or older.',
      );
    }
    return warnings;
  }

  /// Oldest Flutter release verified to build for iOS on Xcode 27.
  static const _oldestForXcode27 = '3.44';

  /// Major version of the JDK Flutter uses for Android builds.
  Future<int?> javaMajorVersion() async {
    String? javaHome;
    try {
      final config = await Process.run(
        'flutter',
        ['config', '--list'],
        runInShell: true,
      );
      javaHome = RegExp(r'jdk-dir:\s*(\S+)')
          .firstMatch(config.stdout.toString())
          ?.group(1);
    } on ProcessException {
      // Fall through to the defaults below.
    }

    final candidates = [
      if (javaHome != null && javaHome != '(Not') p.join(javaHome, 'bin', 'java'),
      '/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/java',
      if (Platform.environment['JAVA_HOME'] case final home?)
        p.join(home, 'bin', 'java'),
      'java',
    ];
    for (final java in candidates) {
      if (java != 'java' && !File(java).existsSync()) continue;
      try {
        final result = await Process.run(java, ['-version'], runInShell: true);
        final match = RegExp(r'version "(\d+)')
            .firstMatch('${result.stderr}${result.stdout}');
        if (match != null) return int.parse(match.group(1)!);
      } on ProcessException {
        continue;
      }
    }
    return null;
  }

  /// Installed Xcode major version (macOS only).
  Future<int?> xcodeMajorVersion() async {
    if (!Platform.isMacOS) return null;
    try {
      final result = await Process.run('xcodebuild', ['-version']);
      final match =
          RegExp(r'Xcode (\d+)').firstMatch(result.stdout.toString());
      return match == null ? null : int.parse(match.group(1)!);
    } on ProcessException {
      return null;
    }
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
