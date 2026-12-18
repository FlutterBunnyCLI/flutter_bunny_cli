import 'package:args/args.dart';

import 'config_manager.dart';

/// Default description for new Flutter projects.
const _defaultDescription =
    'This is a new Flutter project generated with Flutter Bunny CLI';

/// Mixin for configuring argument parsers in a consistent way.
///
/// This mixin provides a standard set of arguments for Flutter Bunny commands,
/// ensuring consistency across the CLI interface.
mixin ArgParserConfiguration {
  /// Configures an argument parser with standard Flutter Bunny options.
  ///
  /// [argParser] is the parser to configure.
  /// [projectName], [architecture], [stateManagement], [features], and [modules]
  /// are optional default values for the respective options.
  void configureArgParser(
    ArgParser argParser, {
    String? projectName,
    String? architecture,
    String? stateManagement,
    List<String>? features,
    List<String>? modules,
    ConfigManager? configManager,
  }) {
    // If we have a config manager, use it to get default values
    final config = configManager;

    // Get defaults from config or use provided defaults
    final defaultArchitecture = config?.getValue<String>(
          'defaults.architecture',
          defaultValue: architecture ?? 'clean_architecture',
        ) ??
        architecture ??
        'clean_architecture';

    // Saved configs may use older spellings such as `BLoC`; flag values
    // are lowercase.
    final defaultStateManagement = (config?.getValue<String>(
              'defaults.state_management',
              defaultValue: stateManagement ?? 'provider',
            ) ??
            stateManagement ??
            'provider')
        .trim()
        .toLowerCase();

    final defaultFeatures = config
            ?.getValue<List<dynamic>>(
              'defaults.features',
              defaultValue: features?.cast<dynamic>() ?? ['authentication'],
            )
            ?.cast<String>() ??
        features ??
        ['authentication'];

    final defaultModules = config
            ?.getValue<List<dynamic>>(
              'defaults.modules',
              defaultValue: modules?.cast<dynamic>() ?? ['network_layer'],
            )
            ?.cast<String>() ??
        modules ??
        ['network_layer'];

    // Configure the argument parser with the resolved default values
    argParser
      // Project configuration options
      ..addOption(
        'output-directory',
        abbr: 'o',
        help: 'The desired output directory when creating a new project.',
      )
      ..addOption(
        'description',
        help: 'The description for this new project.',
        aliases: ['desc'],
        defaultsTo: _defaultDescription,
      )
      ..addOption(
        'name',
        help: 'The name of the Flutter project (in snake_case).',
        defaultsTo: projectName ?? 'my_flutter_app',
      )

      // Architecture and structure options
      ..addOption(
        'architecture',
        help: 'The architectural pattern to use for the project.',
        allowed: [
          'clean_architecture',
          'feature_first',
          'mvvm',
          'mvc',
        ],
        allowedHelp: {
          'clean_architecture':
              'Entities, use cases and repositories per feature',
          'feature_first':
              'Lean slices per feature: domain models, a data repository, '
                  'presentation',
          'mvvm': 'Models, views and view models',
          'mvc': 'Deprecated; removed in Flutter Bunny 3.0',
        },
        defaultsTo: defaultArchitecture,
      )
      ..addOption(
        'state-management',
        help: 'The state management solution to use.',
        allowed: [
          'provider',
          'riverpod',
          'bloc',
          'getx',
          'mobx',
          'redux',
        ],
        allowedHelp: {
          'mobx': 'Deprecated; removed in Flutter Bunny 3.0',
          'redux': 'Deprecated; removed in Flutter Bunny 3.0',
        },
        defaultsTo: defaultStateManagement,
      )

      // Feature and module options
      ..addMultiOption(
        'features',
        help: 'The features to include in the project.',
        allowed: [
          'authentication',
          'user_profile',
          'settings',
          'dashboard',
        ],
        defaultsTo: defaultFeatures,
      )
      ..addMultiOption(
        'modules',
        help: 'Additional modules to include in the project.',
        allowed: [
          'network_layer',
          'localization',
          'push_notifications',
          'theme_manager',
        ],
        defaultsTo: defaultModules,
      )

      ..addOption(
        'flutter-version',
        help: 'Flutter release to create the project with, e.g. 3.38 or '
            '3.38.10 (3.32 to 3.50). Other than the Flutter on PATH, '
            'versions are installed and pinned with FVM. Prompts when omitted.',
      )
      ..addOption(
        'flavors',
        help: 'Comma-separated build flavors, first is the default '
            '(e.g. dev,staging,prod), or "none". Prompts when omitted.',
      )
      ..addOption(
        'routing',
        help: 'How the app navigates between screens. Prompts when omitted; '
            'defaults to navigator (getx for GetX apps).',
        allowed: ['navigator', 'go_router', 'auto_route', 'getx'],
        allowedHelp: {
          'navigator': "Flutter's built-in named routes",
          'go_router': 'go_router (URL-based routes)',
          'auto_route': 'auto_route (generated, type-safe routes)',
          'getx': 'GetX routing (GetX apps only)',
        },
      )
      ..addOption(
        'tests',
        help: 'Comma-separated tests to generate: unit, widget, golden, e2e '
            '(or "none"). Static analysis and architecture tests are always '
            'added. Prompts when omitted; defaults to unit,widget.',
      )
      ..addOption(
        'e2e',
        help: 'End-to-end framework when e2e tests are chosen.',
        allowed: ['integration_test', 'patrol'],
        allowedHelp: {
          'integration_test': "Flutter's built-in integration_test",
          'patrol': 'Patrol (native dialogs, permissions), set up for Android and iOS',
        },
      )
      ..addFlag(
        'yes',
        abbr: 'y',
        negatable: false,
        help: 'Skip the confirmation prompt.',
      )
      ..addOption(
        'api-client',
        help: 'HTTP client for the network layer. Prompts when omitted.',
        allowed: ['dio', 'http', 'retrofit', 'chopper', 'graphql'],
        allowedHelp: {
          'dio': 'Dio ApiClient wrapper with interceptors',
          'http': 'package:http with an authenticated BaseClient',
          'retrofit': 'Dio + generated @RestApi services',
          'chopper': 'Generated @ChopperApi services',
          'graphql': 'package:graphql client, queries and mutations',
        },
      )

      // Mode options
      ..addFlag(
        'interactive',
        abbr: 'i',
        help: 'Run in interactive mode to configure the project.',
        defaultsTo: config?.getValue<bool>(
              'generation.interactive',
              defaultValue: true,
            ) ??
            true,
      )
      ..addFlag(
        'verbose',
        help: 'Show verbose output for debugging.',
        negatable: false,
      );
  }
}
