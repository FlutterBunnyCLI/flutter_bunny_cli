import 'package:mason_logger/mason_logger.dart';
import 'package:universal_io/io.dart';

import '../cli/cli_runner.dart';
import '../flutter/flutter_sdk.dart';

/// Runs `flutter pub get` in the [outputDir].
///
/// Completes with `true` if the execution was successful, `false` otherwise.
Future<bool> installFlutterPackages(
  Logger logger,
  Directory outputDir, {
  bool recursive = false,
}) async {
  try {
    final isFlutterInstalled = await PackageRunner.isFlutterInstalled(
      logger: logger,
      cliRunner: CliRunner(),
    );

    if (!isFlutterInstalled) {
      logger.err('Flutter installation check failed');
      return false;
    }

    final success = await PackageRunner.installDependencies(
      cwd: outputDir.path,
      cliRunner: CliRunner(),
      recursive: recursive,
      logger: logger,
    );

    final successBuilder = await PackageRunner.runBuildRunner(
      cwd: outputDir.path,
      cliRunner: CliRunner(),
      logger: logger,
    );

    if (!success) {
      logger.err('Package installation failed');
      return false;
    }

    if (!successBuilder) {
      logger.err('Unable to run package runner for the project');
      logger.info('flutter_bunny build');
      return false;
    }

    return true;
  } catch (e, stackTrace) {
    logger.err('Unexpected error during package installation');
    logger.detail('$e\n$stackTrace');
    return false;
  }
}

/// Fixes applied to a new project. Deliberately not every fix:
/// `deprecated_member_use` would move only some files from
/// `package:flutter/material.dart` to `package:material_ui` on Flutter
/// 3.47+, leaving two incompatible copies of the Material types.
const newProjectFixCodes = [
  'always_declare_return_types',
  'directives_ordering',
  'prefer_const_constructors',
  'prefer_const_declarations',
  'prefer_const_literals_to_create_immutables',
  'prefer_final_fields',
  'prefer_final_in_for_each',
  'prefer_final_locals',
  'prefer_single_quotes',
  'require_trailing_commas',
  'sort_child_properties_last',
  'unnecessary_await_in_return',
  'unnecessary_const',
  'unnecessary_lambdas',
  'unnecessary_new',
  'unnecessary_parenthesis',
  'unnecessary_this',
  'unnecessary_to_list_in_spreads',
  'unused_import',
  'use_super_parameters',
];

/// Runs `dart fix --apply` in the [outputDir] for [newProjectFixCodes].
Future<void> applyDartFixes(
  Logger logger,
  Directory outputDir, {
  bool recursive = false,
}) async {
  try {
    final isFlutterInstalled = await PackageRunner.isFlutterInstalled(
      logger: logger,
      cliRunner: CliRunner(),
    );

    if (!isFlutterInstalled) {
      logger.err('Flutter installation check failed - skipping Dart fixes');
      return;
    }

    final fixProgress = logger.progress('Applying Dart fixes...');

    try {
      await PackageRunner.applyFixes(
        cwd: outputDir.path,
        cliRunner: CliRunner(),
        recursive: recursive,
        logger: logger,
        codes: newProjectFixCodes,
      );
      fixProgress.complete('Dart fixes applied successfully');
    } catch (e) {
      fixProgress.fail('Failed to apply Dart fixes');
      logger.detail('Error: $e');
    }
  } catch (e, stackTrace) {
    logger.err('Unexpected error while applying Dart fixes');
    logger.detail('$e\n$stackTrace');
  }
}

/// Utility function to run pub get specifically for a sub-directory
Future<bool> runPubGetInDir(
  Logger logger,
  String directory,
  CliRunner cliRunner,
) async {
  try {
    final (flutter, prefix) = await FlutterSdk.flutterInvocation(directory);
    final result = await cliRunner.runCommand(
      flutter,
      [...prefix, 'pub', 'get'],
      log: logger,
      shouldThrowOnError: false,
      dir: directory,
    );

    if (result.exitCode != 0) {
      logger.err('Failed to run pub get in $directory');
      return false;
    }

    return true;
  } catch (e) {
    logger.err('Error running pub get in $directory: $e');
    return false;
  }
}

/// Utility function to verify Flutter tooling existence and versions
Future<bool> verifyFlutterTooling(Logger logger) async {
  final progress = logger.progress('Verifying Flutter tooling...');

  try {
    final cliRunner = CliRunner();

    // Check Flutter version
    final flutterVersion = await cliRunner.runCommand(
      'flutter',
      ['--version'],
      log: logger,
      shouldThrowOnError: false,
    );

    if (flutterVersion.exitCode != 0) {
      progress.fail('Flutter not found or not properly installed');
      return false;
    }

    // Check Dart version
    final dartVersion = await cliRunner.runCommand(
      'dart',
      ['--version'],
      log: logger,
      shouldThrowOnError: false,
    );

    if (dartVersion.exitCode != 0) {
      progress.fail('Dart not found or not properly installed');
      return false;
    }

    progress.complete('Flutter tooling verified successfully');
    return true;
  } catch (e) {
    progress.fail('Error verifying Flutter tooling');
    logger.detail('Error: $e');
    return false;
  }
}
