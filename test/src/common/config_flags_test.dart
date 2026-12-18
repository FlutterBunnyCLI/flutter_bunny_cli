import 'package:args/args.dart';
import 'package:flutter_bunny/src/common/config_flags.dart';
import 'package:test/test.dart';

class _Flags with ArgParserConfiguration {}

void main() {
  group('state-management default', () {
    for (final saved in ['BLoC', 'Bloc', 'bloc']) {
      test('accepts a saved default of "$saved"', () {
        final parser = ArgParser();
        _Flags().configureArgParser(parser, stateManagement: saved);
        expect(parser.parse([])['state-management'], 'bloc');
      });
    }
  });
}
