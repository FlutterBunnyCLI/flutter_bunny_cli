// Writes the Homebrew formula for a release from its built archives.
//
//   dart run tool/homebrew_formula.dart --version 2.0.0 --dist dist \
//     --repo FlutterBunnyCLI/flutter_bunny_cli --out flutter_bunny.rb
//
// `dist` holds the archives the release workflow builds:
// flutter_bunny-v<version>-<macos-arm64|macos-x64|linux-x64>.tar.gz
// Each must contain the `flutter_bunny` executable at its root.
import 'dart:io';

import 'package:args/args.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

const _targets = {
  'macos-arm64': 'MACOS_ARM64',
  'macos-x64': 'MACOS_X64',
  'linux-x64': 'LINUX_X64',
};

void main(List<String> arguments) {
  final parser = ArgParser()
    ..addOption('version', mandatory: true, help: 'Version without the v.')
    ..addOption('dist', defaultsTo: 'dist', help: 'Folder with the archives.')
    ..addOption(
      'repo',
      defaultsTo: 'FlutterBunnyCLI/flutter_bunny_cli',
      help: 'GitHub repository the release is published in.',
    )
    ..addOption(
      'base-url',
      help: 'Download URL prefix (defaults to the GitHub release).',
    )
    ..addOption('out', defaultsTo: 'flutter_bunny.rb');
  final args = parser.parse(arguments);

  final version = (args['version'] as String).replaceFirst(RegExp('^v'), '');
  final repo = args['repo'] as String;
  final baseUrl = (args['base-url'] as String?) ??
      'https://github.com/$repo/releases/download/v$version';

  var formula = File(
    p.join(p.dirname(Platform.script.toFilePath()), 'flutter_bunny.template.rb'),
  ).readAsStringSync()
      .replaceAll('{{VERSION}}', version)
      .replaceAll('{{REPO}}', repo);

  for (final entry in _targets.entries) {
    final name = 'flutter_bunny-v$version-${entry.key}.tar.gz';
    final archive = File(p.join(args['dist'] as String, name));
    if (!archive.existsSync()) {
      stderr.writeln('Missing ${archive.path}');
      exit(1);
    }
    final hash = sha256.convert(archive.readAsBytesSync()).toString();
    formula = formula
        .replaceAll('{{${entry.value}_URL}}', '$baseUrl/$name')
        .replaceAll('{{${entry.value}_SHA256}}', hash);
    stdout.writeln('$name  $hash');
  }

  File(args['out'] as String).writeAsStringSync(formula);
  stdout.writeln('Wrote ${args['out']}');
}
