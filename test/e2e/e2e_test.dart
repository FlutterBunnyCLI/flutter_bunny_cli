// End-to-end tests: run the CLI as a user would and check the generated
// apps resolve, generate code, analyze cleanly and pass their own tests.
//
// Needs Flutter on PATH. The FVM tests also need FVM with a supported
// release installed other than the PATH one (`fvm install 3.44.9`).
//
//   dart test test/e2e              # everything
//   dart test test/e2e -n create    # only the create scenarios
@Tags(['e2e'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_bunny/flutter_bunny.dart';
import 'package:flutter_bunny/src/flutter/flutter_releases.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/test_process_runner.dart';
import 'helpers/test_utils.dart';

/// One `create` invocation and what the generated app must contain.
class Scenario {
  const Scenario(
    this.name, {
    required this.architecture,
    required this.stateManagement,
    required this.modules,
    this.apiClient,
    this.flavors = const [],
    this.tests,
    this.e2e,
    this.routing,
    this.expectFiles = const [],
    this.expectMissing = const [],
    this.expectOutput = const [],
  });

  final String name;
  final String architecture;
  final String stateManagement;
  final List<String> modules;
  final String? apiClient;
  final List<String> flavors;

  /// `--tests` value; omitted means the default (unit, widget).
  final String? tests;

  /// `--e2e` value.
  final String? e2e;

  /// `--routing` value; omitted means the default.
  final String? routing;
  final List<String> expectFiles;
  final List<String> expectMissing;

  /// Text the CLI must print (stdout or stderr), such as warnings.
  final List<String> expectOutput;

  List<String> args(String outputDir) => [
        'create',
        'app',
        '--name',
        name,
        '--output-directory',
        outputDir,
        '--architecture',
        architecture,
        '--state-management',
        stateManagement,
        '--features',
        'authentication',
        for (final module in modules) ...['--modules', module],
        if (apiClient != null) ...['--api-client', apiClient!],
        '--flavors',
        flavors.isEmpty ? 'none' : flavors.join(','),
        if (tests != null) ...['--tests', tests!],
        if (e2e != null) ...['--e2e', e2e!],
        if (routing != null) ...['--routing', routing!],
        '--no-interactive',
      ];
}

const _scenarios = [
  Scenario(
    'clean_bloc_dio',
    architecture: 'clean_architecture',
    stateManagement: 'bloc',
    modules: [
      'network_layer',
      'localization',
      'push_notifications',
      'theme_manager'
    ],
    apiClient: 'dio',
    flavors: ['dev', 'staging', 'prod'],
    tests: 'unit,widget,golden,e2e',
    e2e: 'patrol',
    routing: 'go_router',
    expectFiles: [
      'lib/core/routes/app_router.dart',
      'test/core/routes/app_router_test.dart',
      'test/architecture/architecture_test.dart',
      'test/features/authentication/authentication_repository_test.dart',
      'test/features/authentication/authentication_page_test.dart',
      'lib/features/authentication/presentation/bloc/authentication_bloc.dart',
      'lib/features/authentication/presentation/bloc/authentication_event.dart',
      'lib/features/authentication/presentation/bloc/authentication_state.dart',
      'test/features/authentication/authentication_bloc_test.dart',
      'test/goldens/authentication_page_golden_test.dart',
      'test/goldens/ci/authentication_page.png',
      'test/core/config/app_config_test.dart',
      'patrol_test/app_test.dart',
      'TESTING.md',
      'lib/features/authentication/domain',
      'lib/core/network/api_client.dart',
      'lib/core/network/network_module.dart',
      'lib/infrastructure/injector/injector.dart',
      'lib/core/config/app_config.dart',
      '.env.dev',
      '.env.staging',
      '.env.prod',
      'ios/Runner.xcodeproj/xcshareddata/xcschemes/staging.xcscheme',
      '.vscode/launch.json',
      'test/core/network/api_result_test.dart',
    ],
  ),
  Scenario(
    'mvvm_riverpod_retrofit',
    architecture: 'mvvm',
    stateManagement: 'riverpod',
    modules: ['network_layer', 'theme_manager'],
    apiClient: 'retrofit',
    routing: 'auto_route',
    expectFiles: [
      'lib/core/routes/app_router.gr.dart',
      'lib/core/network/services/post_api.dart',
      'lib/core/network/services/post_api.g.dart',
      'lib/features/authentication/viewmodels/authentication_viewmodel.g.dart',
      'test/features/authentication/authentication_viewmodel_test.dart',
      'test/features/authentication/authentication_view_test.dart',
    ],
    expectMissing: [
      'lib/core/config/app_config.dart',
      '.env.dev',
      'test/goldens',
      'integration_test',
    ],
  ),
  Scenario(
    'mvc_provider_graphql',
    architecture: 'mvc',
    stateManagement: 'provider',
    modules: ['network_layer', 'localization'],
    apiClient: 'graphql',
    flavors: ['dev', 'prod'],
    tests: 'golden,e2e',
    e2e: 'integration_test',
    routing: 'navigator',
    expectOutput: ['MVC is deprecated'],
    expectFiles: [
      'lib/app/feature_menu.dart',
      'test/goldens/ci/authentication_view.png',
      'integration_test/app_test.dart',
      'lib/core/network/graphql_factory.dart',
      'lib/core/config/app_config.dart',
    ],
  ),
  Scenario(
    'feature_riverpod_http',
    architecture: 'feature_first',
    stateManagement: 'riverpod',
    modules: ['network_layer', 'theme_manager'],
    apiClient: 'http',
    routing: 'go_router',
    expectFiles: [
      'lib/core/di/injector.dart',
      'lib/core/network/network_providers.g.dart',
      'lib/features/authentication/domain/models/authentication_model.dart',
      'lib/features/authentication/data/authentication_repository.dart',
      'lib/features/authentication/presentation/pages/authentication_page.dart',
      'lib/features/authentication/presentation/providers/authentication_provider.g.dart',
      'test/features/authentication/authentication_model_test.dart',
    ],
    expectMissing: [
      'lib/infrastructure',
      'lib/features/authentication/domain/usecases',
    ],
  ),
  Scenario(
    'clean_riverpod_chopper',
    architecture: 'clean_architecture',
    stateManagement: 'riverpod',
    modules: ['network_layer', 'push_notifications'],
    apiClient: 'chopper',
    expectFiles: [
      'lib/core/network/services/post_api.chopper.dart',
    ],
  ),
  Scenario(
    'mvc_getx_no_network',
    architecture: 'mvc',
    stateManagement: 'getx',
    modules: ['theme_manager'],
    tests: 'none',
    expectFiles: ['test/architecture/architecture_test.dart'],
    expectMissing: ['lib/core/network', 'test/features', 'test/helpers'],
  ),
];

void main() {
  late Directory tempDir;
  late bool hasFlutter;

  setUpAll(() async {
    hasFlutter = await isFlutterInstalled();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('flutter_bunny_e2e_');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  String read(String projectDir, String path) =>
      File(p.join(projectDir, path)).readAsStringSync();

  bool exists(String projectDir, String path) =>
      FileSystemEntity.typeSync(p.join(projectDir, path)) !=
      FileSystemEntityType.notFound;

  /// Creates the app, then checks it like CI would.
  Future<String> createAndVerify(
    List<String> args,
    String name, {
    List<String> expectOutput = const [],
  }) async {
    final result = await runCommand(args);
    for (final text in expectOutput) {
      expect(
        '${result.stdout}\n${result.stderr}',
        contains(text),
        reason: 'expected the CLI to print "$text"',
      );
    }
    expect(
      result.exitCode,
      0,
      reason: 'create failed\n${result.stdout}\n${result.stderr}',
    );
    expect(
      result.stdout,
      isNot(contains('✗')),
      reason: 'a create step failed\n${result.stdout}',
    );

    final projectDir = p.join(tempDir.path, name);
    expect(exists(projectDir, 'pubspec.yaml'), isTrue);
    expect(exists(projectDir, 'android/app/build.gradle.kts'), isTrue);
    expect(exists(projectDir, 'ios/Runner.xcodeproj/project.pbxproj'), isTrue);

    expect(
      await analyzerErrors(projectDir),
      isEmpty,
      reason: 'flutter analyze found errors',
    );
    if (exists(projectDir, 'test')) {
      final test = await runFlutter(projectDir, ['test']);
      expect(test.exitCode, 0, reason: 'flutter test failed\n${test.stdout}');
    }
    return projectDir;
  }

  group('CLI', () {
    test('--version', () async {
      final result = await runCommand(['--version']);
      expect(result.exitCode, 0);
      expect(result.stdout, contains(FlutterBunny.version));
    });

    test('--help lists the commands', () async {
      final result = await runCommand(['--help']);
      expect(result.exitCode, 0);
      for (final command in ['create', 'build', 'generate', 'flutter']) {
        expect(result.stdout, contains(command));
      }
    });

    test('flutter list shows every supported release', () async {
      final result = await runCommand(['flutter', 'list']);
      expect(result.exitCode, 0);
      for (final release in FlutterRelease.supported) {
        expect(result.stdout, contains(release.version));
      }
    });

    test('create --help documents the new options', () async {
      final result = await runCommand(['create', 'app', '--help']);
      for (final option in [
        '--flutter-version',
        '--flavors',
        '--api-client',
        '--tests',
        '--e2e',
        '--routing',
        '--yes',
      ]) {
        expect(result.stdout, contains(option));
      }
    });
  });

  group('create rejects bad input before generating', () {
    for (final (label, extra, message) in [
      ('reserved flavor', ['--flavors', 'dev,test'], 'reserved'),
      ('single flavor', ['--flavors', 'dev'], 'at least two'),
      ('invalid flavor', ['--flavors', 'dev,my-env'], 'Invalid flavor'),
      ('unknown test type', ['--tests', 'unit,smoke'], 'Unknown test type'),
      (
        'GetX routing without GetX',
        ['--state-management', 'bloc', '--routing', 'getx'],
        'not available with Bloc',
      ),
      ('unsupported Flutter', ['--flutter-version', '3.10'], 'not supported'),
    ]) {
      test(label, () async {
        final result = await runCommand([
          'create',
          'app',
          '--name',
          'bad_app',
          '--output-directory',
          tempDir.path,
          '--no-interactive',
          ...extra,
        ]);
        expect(result.exitCode, isNot(0));
        expect('${result.stdout}${result.stderr}', contains(message));
        expect(
            Directory(p.join(tempDir.path, 'bad_app')).existsSync(), isFalse);
      });
    }
  });

  group('create', () {
    for (final scenario in _scenarios) {
      test(scenario.name, () async {
        if (!hasFlutter) return markTestSkipped('Flutter not installed');
        final projectDir = await createAndVerify(
          scenario.args(tempDir.path),
          scenario.name,
          expectOutput: scenario.expectOutput,
        );

        for (final path in scenario.expectFiles) {
          expect(exists(projectDir, path), isTrue, reason: '$path missing');
        }
        for (final path in scenario.expectMissing) {
          expect(exists(projectDir, path), isFalse, reason: '$path generated');
        }

        final gradle = read(projectDir, 'android/app/build.gradle.kts');
        final pubspec = read(projectDir, 'pubspec.yaml');
        if (scenario.flavors.isEmpty) {
          expect(gradle, isNot(contains('productFlavors')));
          expect(pubspec, isNot(contains('default-flavor')));
        } else {
          for (final flavor in scenario.flavors) {
            expect(gradle, contains('create("$flavor")'));
          }
          expect(
              pubspec, contains('default-flavor: ${scenario.flavors.first}'));
          final launch = jsonDecode(read(projectDir, '.vscode/launch.json'));
          expect((launch as Map)['configurations'],
              hasLength(scenario.flavors.length));
        }

        if (scenario.apiClient != null) {
          final dependency = {
            'dio': 'dio:',
            'http': 'http:',
            'retrofit': 'retrofit:',
            'chopper': 'chopper:',
            'graphql': 'graphql:',
          }[scenario.apiClient]!;
          expect(pubspec, contains('  $dependency'));
        }
      });
    }
  });

  group('Flutter versions with FVM', () {
    String? olderVersion;

    setUpAll(() async {
      if (!hasFlutter) return;
      final pathVersion = (await Process.run(
        'flutter',
        ['--version', '--machine'],
        runInShell: true,
      ))
          .stdout
          .toString();
      final installed = (await fvmVersions())
          .where((v) => FlutterRelease.find(v) != null)
          .where((v) => !pathVersion.contains('"$v"'))
          .toList()
        ..sort(compareVersions);
      olderVersion = installed.firstOrNull;
    });

    test('create pins the chosen version and its Dart constraint', () async {
      if (olderVersion == null) {
        return markTestSkipped('no other supported Flutter installed with FVM');
      }
      final release = FlutterRelease.find(olderVersion)!;
      final projectDir = await createAndVerify(
        [
          'create',
          'app',
          '--name',
          'fvm_app',
          '--output-directory',
          tempDir.path,
          '--architecture',
          'clean_architecture',
          '--state-management',
          'bloc',
          '--modules',
          'network_layer',
          '--api-client',
          'dio',
          '--flavors',
          'dev,prod',
          '--flutter-version',
          release.version,
          '--no-interactive',
        ],
        'fvm_app',
      );

      final fvmrc = jsonDecode(read(projectDir, '.fvmrc')) as Map;
      expect(fvmrc['flutter'], release.version);
      expect(
        read(projectDir, 'pubspec.yaml'),
        contains('sdk: ${release.dartConstraint}'),
      );
      expect(
        exists(projectDir, 'ios/Podfile'),
        release.minorLine.compareTo('3.44') < 0 ? isTrue : isFalse,
      );
    });

    test('flutter use switches an existing project', () async {
      if (olderVersion == null) {
        return markTestSkipped('no other supported Flutter installed with FVM');
      }
      final release = FlutterRelease.find(olderVersion)!;
      final projectDir = p.join(tempDir.path, 'switch_app');
      Directory(projectDir).createSync();
      File(p.join(projectDir, 'pubspec.yaml')).writeAsStringSync(
        'name: switch_app\n\nenvironment:\n  sdk: ^3.14.0\n\n'
        'dependencies:\n  flutter:\n    sdk: flutter\n',
      );

      final result = await runCommand(
        ['flutter', 'use', release.minorLine, '-C', projectDir],
      );
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(
        FlutterRelease.find(
          (jsonDecode(read(projectDir, '.fvmrc')) as Map)['flutter'] as String,
        )?.minorLine,
        release.minorLine,
      );
      expect(
        read(projectDir, 'pubspec.yaml'),
        contains('sdk: ${release.dartConstraint}'),
      );
      expect(exists(projectDir, 'pubspec.lock'), isTrue);
    });
  });

  group('generate and build in a created app', () {
    late Directory appRoot;
    late String projectDir;

    setUpAll(() async {
      if (!hasFlutter) return;
      appRoot = await Directory.systemTemp.createTemp('flutter_bunny_gen_');
      projectDir = p.join(appRoot.path, 'gen_app');
      final result = await runCommand([
        'create',
        'app',
        '--name',
        'gen_app',
        '--output-directory',
        appRoot.path,
        '--architecture',
        'mvc',
        '--state-management',
        'provider',
        '--modules',
        'theme_manager',
        '--flavors',
        'none',
        '--no-interactive',
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    });

    tearDownAll(() async {
      if (hasFlutter && await appRoot.exists()) {
        await appRoot.delete(recursive: true);
      }
    });

    test('generate screen', () async {
      if (!hasFlutter) return markTestSkipped('Flutter not installed');
      final result = await runCommand(
        [
          'generate',
          'screen',
          '--name',
          'HomeScreen',
          '--output',
          'screens',
          '--no-with-test',
        ],
        workingDirectory: projectDir,
      );
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(
        read(projectDir, 'lib/screens/home_screen.dart'),
        contains('class HomeScreen'),
      );
    });

    test('generate model from JSON, then build generates its code', () async {
      if (!hasFlutter) return markTestSkipped('Flutter not installed');
      final generate = await runCommand(
        [
          'generate',
          'model',
          '--name',
          'Product',
          '--json',
          '{"id": 1, "name": "Tea", "price": 2.5}',
          '--no-interactive',
        ],
        workingDirectory: projectDir,
      );
      expect(
        generate.exitCode,
        0,
        reason: '${generate.stdout}${generate.stderr}',
      );
      final model = read(projectDir, 'lib/models/product.dart');
      expect(model, contains('@JsonSerializable()'));
      expect(model, contains('final int id;'));
      expect(model, contains('final double price;'));

      final build = await runCommand(['build'], workingDirectory: projectDir);
      expect(build.exitCode, 0, reason: '${build.stdout}${build.stderr}');
      expect(
        read(projectDir, 'lib/models/product.g.dart'),
        contains(r'_$ProductFromJson'),
      );
      expect(await analyzerErrors(projectDir), isEmpty);
    });
  });
}
