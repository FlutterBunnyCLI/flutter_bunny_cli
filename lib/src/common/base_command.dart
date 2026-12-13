import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:mason/mason.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as path;
import 'package:universal_io/io.dart';

import '../flutter/flutter_releases.dart';
import '../flutter/flutter_sdk.dart';
import '../templates/template.dart';
import '../templates/template_manager.dart';
import 'config_flags.dart';
import 'config_manager.dart';

/// Type definition for creating a Mason generator from a bundle.
typedef MasonGeneratorFromBundle = Future<MasonGenerator> Function(MasonBundle);

/// Type definition for creating a Mason generator from a brick.
typedef MasonGeneratorFromBrick = Future<MasonGenerator> Function(Brick);

/// Base class for all Flutter Bunny commands.
///
/// Provides shared functionality for project creation, template management,
/// and user interaction.
abstract class BaseCommand extends Command<int> with ArgParserConfiguration {
  /// Creates a new base command.
  ///
  /// [logger] is used for console output.
  /// [generatorFromBundle] and [generatorFromBrick] are used for testing.
  BaseCommand({
    required this.logger,
    @visibleForTesting MasonGeneratorFromBundle? generatorFromBundle,
    @visibleForTesting MasonGeneratorFromBrick? generatorFromBrick,
    ConfigManager? configManager,
  })  : _generatorFromBundle = generatorFromBundle ?? MasonGenerator.fromBundle,
        _generatorFromBrick = generatorFromBrick ?? MasonGenerator.fromBrick,
        _templateManager = TemplateManager(
          logger: logger,
          configManager: configManager ?? ConfigManager(logger: logger),
        ) {
    configureArgParser(argParser);

    // Add template selection option
    argParser.addOption(
      'template',
      abbr: 't',
      help: 'Template to use for generation',
    );
  }

  /// Logger for console output.
  final Logger logger;

  /// Template manager for handling templates.
  final TemplateManager _templateManager;

  final MasonGeneratorFromBundle _generatorFromBundle;
  final MasonGeneratorFromBrick _generatorFromBrick;

  /// API clients the Network Layer module can generate, as brick values.
  static const apiClients = ['Dio', 'HTTP', 'Retrofit', 'Chopper', 'GraphQL'];

  /// The API client chosen for the Network Layer module, if selected.
  String? _apiClient;

  /// Build flavors, first is the default. Empty means no flavors.
  List<String> _flavors = const [];

  /// The Flutter release the project is created with.
  FlutterRelease? _flutterRelease;

  /// How the template runs Flutter: `flutter` or `fvm spawn <version>`.
  String _flutterCommand = 'flutter';

  /// Whether to pin the release in the new project's `.fvmrc`.
  bool _pinWithFvm = false;

  late final FlutterSdk _sdk = FlutterSdk(logger: logger);

  /// Allows overriding arg results for testing.
  @visibleForTesting
  ArgResults? argResultOverrides;

  @override
  ArgResults get argResults => argResultOverrides ?? super.argResults!;

  /// Gets the output directory for the command.
  Directory get outputDirectory {
    final directory = argResults['output-directory'] as String? ?? '.';
    return Directory(directory);
  }

  /// The template to use for generation.
  MasonTemplate get template;

  @override
  String get invocation => 'flutter_bunny create $name';

  /// Whether to prompt for values not given as flags.
  bool get _interactive =>
      !argResults.options.contains('interactive') ||
      argResults['interactive'] as bool;

  /// Whether the user passed [option] on the command line.
  bool _given(String option) =>
      argResults.options.contains(option) && argResults.wasParsed(option);

  @override
  Future<int> run() async {
    // Each value comes from its flag when given, otherwise from a prompt
    // (or the flag's default with --no-interactive).
    final projectName = await _promptProjectName();
    final flutterOk = await _resolveFlutter();
    if (!flutterOk) return ExitCode.unavailable.code;
    final architecture = await _promptArchitecture();
    final stateManagement = await _promptStateManagement();
    final features = await _promptFeatures();
    final modules = await _promptModules();
    _apiClient =
        modules.contains('Network Layer') ? await _promptApiClient() : null;
    _flavors = await _promptFlavors();

    // Display summary and confirm
    _displaySummary(
      projectName: projectName,
      architecture: architecture,
      stateManagement: stateManagement,
      features: features,
      modules: modules,
    );

    final skipConfirm = !_interactive ||
        (argResults.options.contains('yes') && argResults['yes'] as bool);
    if (!skipConfirm && !await _confirmSetup()) {
      logger.info('Setup cancelled. Please try again.');
      return ExitCode.success.code;
    }

    // Generate the project
    final template = this.template;
    final generator = await _getGeneratorForTemplate();

    return await runCreate(
      generator,
      template,
      projectName: projectName,
      architecture: architecture,
      stateManagement: stateManagement,
      features: features,
      modules: modules,
    );
  }

  /// Executes the project creation with the specified parameters.
  ///
  /// [generator] is the Mason generator to use.
  /// [template] is the template to generate.
  /// [projectName] is the name of the project.
  /// [architecture] is the architecture to use.
  /// [stateManagement] is the state management solution to use.
  /// [features] are the features to include.
  /// [modules] are the modules to include.
  Future<int> runCreate(
    MasonGenerator generator,
    MasonTemplate template, {
    required String projectName,
    required String architecture,
    required String stateManagement,
    required List<String> features,
    required List<String> modules,
  }) async {
    final release = _flutterRelease;
    if (_pinWithFvm && release != null) {
      final installed = await _sdk.fvmInstalledVersions();
      if (!installed.contains(release.version) &&
          !await _sdk.fvmInstall(release.version)) {
        logger.err('Flutter ${release.version} could not be installed.');
        return ExitCode.unavailable.code;
      }
    }

    final generateProgress = logger.progress('Creating $projectName...');

    var vars = await getMasonTemplateVars(
      projectName: projectName,
      architecture: architecture,
      stateManagement: stateManagement,
      features: features,
      modules: modules,
    );

    final target = DirectoryGeneratorTarget(outputDirectory);

    // Run pre-generation hooks in the output directory: they write the
    // project to `<projectName>/` relative to their working directory.
    target.dir.createSync(recursive: true);
    await generator.hooks.preGen(
      vars: vars,
      onVarsChanged: (v) => vars = v,
      workingDirectory: target.dir.path,
    );

    // Generate the files
    // Brick files replace the README, .gitignore etc. from `flutter create`.
    final files = await generator.generate(
      target,
      vars: vars,
      logger: logger,
      fileConflictResolution: FileConflictResolution.overwrite,
    );

    final projectDir = Directory(path.join(target.dir.path, projectName));
    if (_pinWithFvm && release != null) {
      final pinned = await _sdk.fvmUse(release.version, projectDir);
      if (pinned) {
        logger.info('Pinned Flutter ${release.version} in .fvmrc');
      } else {
        logger.warn('Could not pin Flutter ${release.version} with FVM.');
      }
    }

    generateProgress.complete('Project created successfully! 🎉');
    generateProgress.complete('Generated ${files.length} file(s)');

    // Display next steps
    displayNextSteps(
      projectName,
      path.basename(target.dir.path),
      template,
    );

    // Run post-generation hooks
    await template.onGenerateComplete(
      logger,
      Directory(path.join(target.dir.path, projectName)),
    );

    return ExitCode.success.code;
  }

  /// Gets the variables for the Mason template.
  @mustCallSuper
  Future<Map<String, dynamic>> getMasonTemplateVars({
    required String projectName,
    required String architecture,
    required String stateManagement,
    required List<String> features,
    required List<String> modules,
  }) async {
    return {
      'project_name': projectName,
      'description': 'A New Flutter Project Generated with Flutter Bunny CLI',
      'architecture': architecture,
      'state_management': stateManagement,
      'features': features,
      'modules': modules,
      'api_client': _apiClient ?? apiClients.first,
      'flutter_version': _flutterRelease?.version ?? '',
      'flutter_command': _flutterCommand,
      'flavors': _flavors.join(','),
    };
  }

  /// Prompts the user for a project name.
  Future<String> _promptProjectName() async {
    if (_given('name') || !_interactive) {
      final name = argResults['name'] as String;
      if (!_isValidProjectName(name)) {
        throw UsageException('Invalid project name "$name". Use snake_case.', usage);
      }
      return name;
    }
    final name = logger.prompt(
      'What is your project name?',
      defaultValue: 'my_flutter_app',
    );

    if (!_isValidProjectName(name)) {
      logger.err('Invalid project name. Please use snake_case.');
      return _promptProjectName();
    }

    return name;
  }

  /// Prompts the user for an architecture.
  Future<String> _promptArchitecture() async {
    if (_given('architecture') || !_interactive) {
      return _architectureFlags[argResults['architecture'] as String]!;
    }
    final architectures = [
      'Clean Architecture',
      'MVVM',
      'MVC',
    ];

    return logger.chooseOne(
      'Select your preferred architecture:',
      choices: architectures,
      defaultValue: architectures.first,
    );
  }

  /// Prompts the user for a state management solution.
  Future<String> _promptStateManagement() async {
    if (_given('state-management') || !_interactive) {
      return _stateManagementFlags[argResults['state-management'] as String]!;
    }
    final stateManagements = [
      'Provider',
      'Riverpod',
      'Bloc',
      'GetX',
      'MobX',
      'Redux',
    ];

    return logger.chooseOne(
      'Select your preferred state management solution:',
      choices: stateManagements,
      defaultValue: stateManagements.first,
    );
  }

  /// Prompts the user for features to include.
  Future<List<String>> _promptFeatures() async {
    if (_given('features') || !_interactive) {
      return (argResults['features'] as List<String>)
          .map((flag) => _featureFlags[flag]!)
          .toList();
    }
    // Save cursor position
    stdout.write('\x1B[s');

    final features = [
      'Authentication',
      'User Profile',
      'Settings',
      'Dashboard',
    ];

    // Run your prompt
    final selectedFeatures = logger.chooseAny(
      'Select features to include (Space to select, Enter to confirm):',
      choices: features,
    );

    // Restore cursor position and clear below
    stdout.write('\x1B[u\x1B[J');

    if (selectedFeatures.isEmpty) {
      logger.warn('No features selected. Please select at least one feature.');
      return _promptFeatures();
    }

    return selectedFeatures;
  }

  /// Prompts the user for modules to include.
  Future<List<String>> _promptModules() async {
    if (_given('modules') || !_interactive) {
      return (argResults['modules'] as List<String>)
          .map((flag) => _moduleFlags[flag]!)
          .toList();
    }
    final modules = [
      'Network Layer',
      'Localization',
      'Push Notification',
      'Theme Manager',
    ];

    final selectedModules = logger.chooseAny(
      'Select additional modules to include:',
      choices: modules,
    );

    if (selectedModules.isEmpty) {
      logger.warn('No modules selected. Please select at least one module.');
      return _promptModules();
    }

    return selectedModules;
  }

  /// Prompts for the network layer's API client, unless `--api-client` was
  /// passed.
  Future<String> _promptApiClient() async {
    final fromFlag = argResults.options.contains('api-client')
        ? argResults['api-client'] as String?
        : null;
    if (fromFlag != null) {
      return apiClients.firstWhere(
        (client) => client.toLowerCase() == fromFlag.toLowerCase(),
      );
    }
    if (!_interactive) return apiClients.first;

    const descriptions = {
      'Dio': 'Dio - ApiClient wrapper with interceptors',
      'HTTP': 'HTTP - package:http with an authenticated BaseClient',
      'Retrofit': 'Retrofit - Dio + generated @RestApi services',
      'Chopper': 'Chopper - generated @ChopperApi services',
      'GraphQL': 'GraphQL - package:graphql client, queries and mutations',
    };

    final choice = logger.chooseOne(
      'Select the API client for the network layer:',
      choices: apiClients.map((client) => descriptions[client]!).toList(),
      defaultValue: descriptions[apiClients.first],
    );
    return apiClients.firstWhere((client) => descriptions[client] == choice);
  }

  static const _architectureFlags = {
    'clean_architecture': 'Clean Architecture',
    'mvvm': 'MVVM',
    'mvc': 'MVC',
  };

  static const _stateManagementFlags = {
    'provider': 'Provider',
    'riverpod': 'Riverpod',
    'bloc': 'Bloc',
    'getx': 'GetX',
    'mobx': 'MobX',
    'redux': 'Redux',
  };

  static const _featureFlags = {
    'authentication': 'Authentication',
    'user_profile': 'User Profile',
    'settings': 'Settings',
    'dashboard': 'Dashboard',
  };

  static const _moduleFlags = {
    'network_layer': 'Network Layer',
    'localization': 'Localization',
    'push_notifications': 'Push Notification',
    'theme_manager': 'Theme Manager',
  };

  /// Chooses the Flutter release and how to run it. Returns false when the
  /// requested release can't be used on this machine.
  Future<bool> _resolveFlutter() async {
    final pathVersion = await _sdk.pathFlutterVersion();
    final hasFvm = await _sdk.hasFvm;
    final pathRelease =
        pathVersion == null ? null : FlutterRelease.find(pathVersion);

    String? requested;
    if (_given('flutter-version')) {
      requested = argResults['flutter-version'] as String;
    } else if (!_interactive) {
      requested = pathRelease?.version ?? FlutterRelease.latest.version;
    }

    final FlutterRelease release;
    if (requested != null) {
      final found = FlutterRelease.find(requested);
      if (found == null) {
        logger.err(
          'Flutter $requested is not supported. Choose one of: '
          '${FlutterRelease.supported.map((r) => r.minorLine).join(', ')}.',
        );
        return false;
      }
      release = found;
    } else {
      release = await _promptFlutterVersion(pathRelease, hasFvm);
    }

    final usesPathSdk = pathRelease != null &&
        (pathRelease.version == release.version ||
            (!hasFvm && pathRelease.minorLine == release.minorLine));
    if (usesPathSdk) {
      _flutterRelease = pathRelease;
      _flutterCommand = 'flutter';
      _pinWithFvm = false;
      await _warnAboutToolchain(pathRelease);
      return true;
    }

    if (!hasFvm) {
      logger.err(
        'Flutter ${release.version} needs FVM to install it, and FVM was '
        'not found. Install FVM with `dart pub global activate fvm`, or '
        'choose the Flutter on your PATH (${pathVersion ?? 'not found'}).',
      );
      return false;
    }

    _flutterRelease = release;
    _flutterCommand = await _sdk.commandFor(release.version);
    _pinWithFvm = true;
    await _warnAboutToolchain(release);
    return true;
  }

  Future<void> _warnAboutToolchain(FlutterRelease release) async {
    for (final warning in await _sdk.toolchainWarnings(release)) {
      logger.warn(warning);
    }
  }

  Future<FlutterRelease> _promptFlutterVersion(
    FlutterRelease? pathRelease,
    bool hasFvm,
  ) async {
    final installed = hasFvm ? await _sdk.fvmInstalledVersions() : <String>{};
    final choices = <String, FlutterRelease>{};

    if (pathRelease != null) {
      choices['${pathRelease.version}  · Flutter on your PATH'] = pathRelease;
    }
    if (hasFvm) {
      for (final release in FlutterRelease.supported) {
        if (release.version == pathRelease?.version) continue;
        final state = installed.contains(release.version)
            ? 'installed with FVM'
            : 'downloads with FVM';
        choices['${release.version}  · ${release.released} · $state'] =
            release;
      }
    } else {
      logger.info(
        'Tip: install FVM (`dart pub global activate fvm`) to create '
        'projects on other Flutter versions '
        '(${FlutterRelease.oldest.minorLine}–${FlutterRelease.latest.minorLine}).',
      );
    }

    if (choices.isEmpty) return FlutterRelease.latest;
    if (choices.length == 1) return choices.values.first;

    final choice = logger.chooseOne(
      'Which Flutter version should the project use?',
      choices: choices.keys.toList(),
      defaultValue: choices.keys.first,
    );
    return choices[choice]!;
  }

  static const _flavorPresets = {
    'No flavors': <String>[],
    'dev, staging, prod': ['dev', 'staging', 'prod'],
    'dev, prod': ['dev', 'prod'],
    'dev, qa, staging, prod': ['dev', 'qa', 'staging', 'prod'],
  };

  static const _reservedFlavorNames = {
    'main', 'test', 'androidtest', 'debug', 'release', 'profile', 'runner',
  };

  /// Asks whether to add build flavors and which ones, unless `--flavors`
  /// was passed (`--flavors none` for no flavors).
  Future<List<String>> _promptFlavors() async {
    if (_given('flavors')) {
      final value = argResults['flavors'] as String;
      final flavors = value.trim().toLowerCase() == 'none'
          ? <String>[]
          : _parseFlavorNames(value);
      final error = _flavorError(flavors);
      if (error != null) throw UsageException(error, usage);
      return flavors;
    }
    if (!_interactive) return const [];

    const custom = 'Custom names...';
    final choice = logger.chooseOne(
      'Add build flavors? (separate app ID, name and .env per environment)',
      choices: [..._flavorPresets.keys, custom],
      defaultValue: _flavorPresets.keys.first,
    );
    if (choice != custom) return _flavorPresets[choice]!;

    while (true) {
      final input = logger.prompt(
        'Flavor names, comma-separated (first is the default):',
        defaultValue: 'dev,prod',
      );
      final flavors = _parseFlavorNames(input);
      final error = _flavorError(flavors);
      if (error == null) return flavors;
      logger.err(error);
    }
  }

  List<String> _parseFlavorNames(String value) => value
      .split(',')
      .map((name) => name.trim().toLowerCase())
      .where((name) => name.isNotEmpty)
      .toSet()
      .toList();

  String? _flavorError(List<String> flavors) {
    for (final name in flavors) {
      if (!RegExp(r'^[a-z][a-z0-9]*$').hasMatch(name)) {
        return 'Invalid flavor "$name": use lowercase letters and digits, starting with a letter.';
      }
      if (_reservedFlavorNames.contains(name)) {
        return 'Flavor "$name" is reserved by Android or Xcode; pick another name.';
      }
    }
    if (flavors.length == 1) {
      return 'Give at least two flavors, or none.';
    }
    return null;
  }

  /// Displays a summary of the project configuration.
  void _displaySummary({
    required String projectName,
    required String architecture,
    required String stateManagement,
    required List<String> features,
    required List<String> modules,
  }) {
    logger.info('\n📋 Project Summary:');
    logger.info('   Project Name: $projectName');
    final release = _flutterRelease;
    if (release != null) {
      logger.info(
        '   Flutter: ${release.version} (Dart ${release.dartVersion})'
        '${_pinWithFvm ? ', pinned with FVM' : ''}',
      );
    }
    logger.info('   Architecture: $architecture');
    logger.info('   State Management: $stateManagement');
    logger.info('   Features: ${features.join(", ")}');
    logger.info('   Additional Modules: ${modules.join(", ")}');
    if (_apiClient != null) logger.info('   API Client: $_apiClient');
    logger.info(
      '   Flavors: ${_flavors.isEmpty ? 'none' : '${_flavors.join(', ')} (default: ${_flavors.first})'}',
    );
    logger.info('');
  }

  /// Confirms the setup with the user.
  Future<bool> _confirmSetup() async {
    return logger.confirm('Would you like to proceed with this setup?');
  }

  /// Validates a project name.
  bool _isValidProjectName(String name) {
    if (name.isEmpty) return false;

    // Check against identifier regular expression
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(name)) return false;

    // Check for Dart keywords
    final keywords = {
      'do',
      'if',
      'in',
      'for',
      'new',
      'try',
      'var',
      'case',
      'else',
      'enum',
      'null',
      'this',
      'true',
      'void',
      'with',
      'break',
      'catch',
      'class',
      'false',
      'final',
      'super',
      'while',
      'async',
      'await',
      'const',
      'throw',
      'yield',
      'assert',
      'double',
      'import',
      'native',
      'return',
      'switch',
      'typedef',
      'default',
      'dynamic',
      'extends',
      'factory',
      'library',
      'operator',
      'rethrow',
      'static',
      'export',
      'external',
      'abstract',
      'continue',
      'deferred',
      'implements',
      'interface',
      'covariant',
    };

    if (keywords.contains(name)) return false;

    // Additional validation rules
    if (name.startsWith('_')) return false;
    if (name.contains('__')) return false;
    if (name.endsWith('_')) return false;

    return true;
  }

  /// Displays next steps after project creation.
  @mustCallSuper
  void displayNextSteps(
    String projectName,
    String projectPath,
    MasonTemplate template,
  ) {
    logger.info('''
    
🎯 Next steps:
  1. cd $projectName
  2. Review the generated project structure
  3. Run "flutter run" to start the application

📁 Your ${template.name} has been created at: $projectPath

💡 Tips:
  • Check the README.md for project documentation
  • Review pubspec.yaml for installed dependencies
  • Start coding in lib/main.dart
    ''');
  }

  /// Gets a Mason generator for the specified template.
  Future<MasonGenerator> _getGeneratorForTemplate() async {
    final templateName = argResults['template'] as String? ?? template.name;

    try {
      // Try to get the template from the template manager
      final selectedTemplate = await _templateManager.getTemplate(templateName);

      // Check if it's a custom brick template
      if (selectedTemplate is CustomBrickTemplate) {
        return await selectedTemplate.getGenerator();
      }

      // Otherwise, use the regular method
      try {
        final brick = Brick.version(
          name: selectedTemplate.bundle.name,
          version: '^${selectedTemplate.bundle.version}',
        );
        logger.detail(
          'Building generator from brick: ${brick.name} ${brick.location.version}',
        );
        return await _generatorFromBrick(brick);
      } catch (e) {
        logger.detail('Building generator from brick failed: $e');
      }
      logger.detail(
        'Building generator from bundle ${selectedTemplate.bundle.name} ${selectedTemplate.bundle.version}',
      );
      return _generatorFromBundle(selectedTemplate.bundle);
    } catch (e) {
      // If we couldn't get the template, fall back to the default one
      logger.detail('Using default template: ${template.name}');

      try {
        final brick = Brick.version(
          name: template.bundle.name,
          version: '^${template.bundle.version}',
        );
        logger.detail(
          'Building generator from brick: ${brick.name} ${brick.location.version}',
        );
        return await _generatorFromBrick(brick);
      } catch (e) {
        logger.detail('Building generator from brick failed: $e');
      }
      logger.detail(
        'Building generator from bundle ${template.bundle.name} ${template.bundle.version}',
      );
      return _generatorFromBundle(template.bundle);
    }
  }
}
