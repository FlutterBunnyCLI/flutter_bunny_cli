import 'package:flutter_bunny/src/common/flavors.dart';
import 'package:test/test.dart';

void main() {
  test('parseFlavorNames trims, lowercases and drops duplicates', () {
    expect(
      parseFlavorNames(' Dev, staging ,PROD,dev,'),
      ['dev', 'staging', 'prod'],
    );
    expect(parseFlavorNames(''), isEmpty);
  });

  group('flavorNamesError', () {
    test('accepts none or two or more valid names', () {
      expect(flavorNamesError([]), isNull);
      expect(flavorNamesError(['dev', 'prod']), isNull);
      expect(flavorNamesError(['dev', 'qa2', 'staging', 'prod']), isNull);
    });

    test('rejects a single flavor', () {
      expect(flavorNamesError(['dev']), contains('at least two'));
    });

    test('rejects reserved names', () {
      for (final name in reservedFlavorNames) {
        expect(
          flavorNamesError(['dev', name]),
          contains('reserved'),
          reason: name,
        );
      }
    });

    test('rejects names Gradle or Xcode cannot use', () {
      for (final name in ['my-env', 'my_env', '1dev', 'dév']) {
        expect(
          flavorNamesError(['dev', name]),
          contains('Invalid'),
          reason: name,
        );
      }
    });
  });
}
