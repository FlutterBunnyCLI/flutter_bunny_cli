import 'package:args/command_runner.dart';
import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;
import 'package:universal_io/io.dart';

import '../flutter/flutter_releases.dart';
import '../flutter/flutter_sdk.dart';

/// `flutter_bunny flutter`: list supported Flutter releases and switch a
/// project between them with FVM.
class FlutterCommand extends Command<int> {
  FlutterCommand({required Logger logger}) {
    addSubcommand(_ListCommand(logger));
    addSubcommand(_UseCommand(logger));
  }

  @override
  String get name => 'flutter';

  @override
  String get description =>
      'List supported Flutter versions and switch a project between them.';
}

class _ListCommand extends Command<int> {
  _ListCommand(this._logger);

  final Logger _logger;

  @override
  String get name => 'list';

  @override
  String get description => 'Show supported Flutter versions and which are installed.';

  @override
  Future<int> run() async {
    final sdk = FlutterSdk(logger: _logger);
    final pathVersion = await sdk.pathFlutterVersion();
    final installed = await sdk.fvmInstalledVersions();
    final pinned = FlutterSdk.pinnedVersion(Directory.current.path);

    _logger.info('Supported Flutter versions:\n');
    for (final release in FlutterRelease.supported) {
      final notes = [
        release.released,
        'Dart ${release.dartVersion}',
        if (pinned == release.version) lightGreen.wrap('pinned here')!,
        if (installed.contains(release.version)) 'installed with FVM',
        if (pathVersion != null &&
            FlutterRelease.find(pathVersion)?.minorLine == release.minorLine)
          'PATH has $pathVersion',
      ];
      _logger.info('  ${release.version.padRight(9)} ${notes.join(' · ')}');
    }

    if (!await sdk.hasFvm) {
      _logger.info(
        '\nInstall FVM to switch versions: dart pub global activate fvm',
      );
    }
    return ExitCode.success.code;
  }
}

class _UseCommand extends Command<int> {
  _UseCommand(this._logger) {
    argParser
      ..addOption(
        'directory',
        abbr: 'C',
        help: 'Project directory.',
        defaultsTo: '.',
      )
      ..addFlag(
        'pub-get',
        help: 'Run `flutter pub get` with the new version.',
        defaultsTo: true,
      );
  }

  final Logger _logger;

  @override
  String get name => 'use';

  @override
  String get description =>
      'Pin a project to a Flutter version with FVM, e.g. `flutter_bunny flutter use 3.44`.';

  @override
  String get invocation => 'flutter_bunny flutter use <version>';

  @override
  Future<int> run() async {
    final args = argResults!;
    if (args.rest.length != 1) {
      throw UsageException('Give one Flutter version, e.g. 3.44.', usage);
    }

    final release = FlutterRelease.find(args.rest.single);
    if (release == null) {
      _logger.err(
        'Flutter ${args.rest.single} is not supported. Choose one of: '
        '${FlutterRelease.supported.map((r) => r.minorLine).join(', ')}.',
      );
      return ExitCode.usage.code;
    }

    final projectDir = Directory(args['directory'] as String);
    final pubspec = File(p.join(projectDir.path, 'pubspec.yaml'));
    if (!pubspec.existsSync()) {
      _logger.err('No pubspec.yaml in ${projectDir.path}; run this in a Flutter project.');
      return ExitCode.usage.code;
    }

    final sdk = FlutterSdk(logger: _logger);
    if (!await sdk.hasFvm) {
      _logger.err(
        'Switching versions needs FVM. Install it with '
        '`dart pub global activate fvm` and run this again.',
      );
      return ExitCode.unavailable.code;
    }

    final installed = await sdk.fvmInstalledVersions();
    if (!installed.contains(release.version) &&
        !await sdk.fvmInstall(release.version)) {
      return ExitCode.unavailable.code;
    }

    if (!await sdk.fvmUse(release.version, projectDir)) {
      _logger.err('fvm use ${release.version} failed.');
      return ExitCode.software.code;
    }
    _logger.success('Pinned Flutter ${release.version} in .fvmrc');

    if (_updateSdkConstraint(pubspec, release)) {
      _logger.info('Set environment.sdk to ${release.dartConstraint} in pubspec.yaml');
    }

    for (final warning in [
      ..._nativeWarnings(projectDir, release),
      ...await sdk.toolchainWarnings(release),
    ]) {
      _logger.warn(warning);
    }

    if (args['pub-get'] as bool) {
      final (flutter, prefix) =
          await FlutterSdk.flutterInvocation(projectDir.path);
      final progress = _logger.progress('Running flutter pub get');
      final result = await Process.run(
        flutter,
        [...prefix, 'pub', 'get'],
        workingDirectory: projectDir.path,
        runInShell: true,
      );
      if (result.exitCode != 0) {
        progress.fail('flutter pub get failed');
        _logger.info(result.stderr.toString());
        _logger.info(
          'Some dependencies may need a different version for Flutter '
          '${release.version}. Try `fvm flutter pub upgrade --major-versions` '
          'or pick a newer Flutter version.',
        );
        return ExitCode.software.code;
      }
      progress.complete('Dependencies resolved for Flutter ${release.version}');
    }

    return ExitCode.success.code;
  }

  /// Points `environment.sdk` at the release's Dart version.
  bool _updateSdkConstraint(File pubspec, FlutterRelease release) {
    final content = pubspec.readAsStringSync();
    final updated = content.replaceFirstMapped(
      RegExp(r'(environment:\s*\n(?:\s+#.*\n)*\s+sdk:\s*)(.+)'),
      (match) => '${match[1]}${release.dartConstraint}',
    );
    if (updated == content) return false;
    pubspec.writeAsStringSync(updated);
    return true;
  }

  /// Android setups that a given Flutter release can't build.
  List<String> _nativeWarnings(Directory projectDir, FlutterRelease release) {
    final warnings = <String>[];
    final settings = [
      File(p.join(projectDir.path, 'android', 'settings.gradle.kts')),
      File(p.join(projectDir.path, 'android', 'settings.gradle')),
    ].where((file) => file.existsSync()).firstOrNull;
    final app = [
      File(p.join(projectDir.path, 'android', 'app', 'build.gradle.kts')),
      File(p.join(projectDir.path, 'android', 'app', 'build.gradle')),
    ].where((file) => file.existsSync()).firstOrNull;

    final agp = settings == null
        ? null
        : RegExp(r'com\.android\.application"?\)?\s+version\s+"(\d+)\.')
            .firstMatch(settings.readAsStringSync())
            ?.group(1);
    final isAtLeast350 = compareVersions(release.version, '3.50') >= 0;

    if (agp != null && int.parse(agp) >= 9 && !isAtLeast350) {
      warnings.add(
        'android/ uses Android Gradle Plugin $agp, which Flutter '
        '${release.minorLine} does not support. Lower AGP to 8.x in '
        'android/settings.gradle.kts before building.',
      );
    }
    if (isAtLeast350 &&
        app != null &&
        RegExp(r'kotlin-android|org\.jetbrains\.kotlin\.android"\)')
            .hasMatch(app.readAsStringSync())) {
      warnings.add(
        'android/app applies the Kotlin Android plugin, which fails on '
        'Flutter 3.50 (AGP 9 has built-in Kotlin). See '
        'https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin',
      );
    }
    return warnings;
  }
}
