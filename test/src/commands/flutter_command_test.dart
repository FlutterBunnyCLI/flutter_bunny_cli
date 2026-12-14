import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:flutter_bunny/src/commands/flutter_command.dart';
import 'package:flutter_bunny/src/flutter/flutter_releases.dart';
import 'package:mason_logger/mason_logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

class _MockLogger extends Mock implements Logger {}

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('bunny_use_'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('updateSdkConstraint', () {
    test('replaces environment.sdk', () {
      final pubspec = File(p.join(dir.path, 'pubspec.yaml'))
        ..writeAsStringSync('name: a\n\nenvironment:\n  sdk: ^3.14.0\n\n'
            'dependencies:\n  sdk: flutter\n');
      expect(
          updateSdkConstraint(pubspec, FlutterRelease.find('3.32')!), isTrue);
      final content = pubspec.readAsStringSync();
      expect(content, contains('environment:\n  sdk: ^3.8.0\n'));
      // Only environment.sdk changes, not `sdk: flutter` entries.
      expect(content, contains('dependencies:\n  sdk: flutter\n'));
    });

    test('keeps comments under environment', () {
      final pubspec = File(p.join(dir.path, 'pubspec.yaml'))
        ..writeAsStringSync(
            'environment:\n  # Dart\n  sdk: ">=3.0.0 <4.0.0"\n');
      updateSdkConstraint(pubspec, FlutterRelease.find('3.44')!);
      expect(
        pubspec.readAsStringSync(),
        'environment:\n  # Dart\n  sdk: ^3.12.0\n',
      );
    });

    test('false when already set', () {
      final pubspec = File(p.join(dir.path, 'pubspec.yaml'))
        ..writeAsStringSync('environment:\n  sdk: ^3.12.0\n');
      expect(
          updateSdkConstraint(pubspec, FlutterRelease.find('3.44')!), isFalse);
    });
  });

  group('nativeWarnings', () {
    void writeAndroid({required String agp, required bool kotlinPlugin}) {
      File(p.join(dir.path, 'android', 'settings.gradle.kts'))
        ..createSync(recursive: true)
        ..writeAsStringSync('plugins {\n'
            '    id("com.android.application") version "$agp" apply false\n}\n');
      File(p.join(dir.path, 'android', 'app', 'build.gradle.kts'))
        ..createSync(recursive: true)
        ..writeAsStringSync('plugins {\n    id("com.android.application")\n'
            '${kotlinPlugin ? '    id("kotlin-android")\n' : ''}}\n');
    }

    test('AGP 9 project moved below 3.50', () {
      writeAndroid(agp: '9.1.0', kotlinPlugin: false);
      expect(
        nativeWarnings(dir, FlutterRelease.find('3.47')!).single,
        contains('Android Gradle Plugin 9'),
      );
      expect(nativeWarnings(dir, FlutterRelease.find('3.50')!), isEmpty);
    });

    test('kotlin-android project moved to 3.50', () {
      writeAndroid(agp: '8.11.1', kotlinPlugin: true);
      expect(
        nativeWarnings(dir, FlutterRelease.find('3.50')!).single,
        contains('Kotlin Android plugin'),
      );
      expect(nativeWarnings(dir, FlutterRelease.find('3.44')!), isEmpty);
    });

    test('no android folder', () {
      expect(nativeWarnings(dir, FlutterRelease.find('3.32')!), isEmpty);
    });
  });

  group('flutter use', () {
    late _MockLogger logger;
    late CommandRunner<int> runner;

    setUp(() {
      logger = _MockLogger();
      runner = CommandRunner<int>('flutter_bunny', '')
        ..addCommand(FlutterCommand(logger: logger));
    });

    test('needs exactly one version', () {
      expect(
        () => runner.run(['flutter', 'use', '-C', dir.path]),
        throwsA(isA<UsageException>()),
      );
    });

    test('rejects unsupported versions', () async {
      final code = await runner.run(['flutter', 'use', '3.10', '-C', dir.path]);
      expect(code, ExitCode.usage.code);
      verify(() => logger.err(any(that: contains('not supported')))).called(1);
    });

    test('needs a pubspec.yaml', () async {
      final code = await runner.run(['flutter', 'use', '3.44', '-C', dir.path]);
      expect(code, ExitCode.usage.code);
      verify(() => logger.err(any(that: contains('No pubspec.yaml'))))
          .called(1);
    });
  });
}
