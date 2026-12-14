import 'package:flutter_bunny/src/flutter/flutter_releases.dart';
import 'package:test/test.dart';

void main() {
  group('compareVersions', () {
    test('compares numerically, not as text', () {
      expect(compareVersions('3.9', '3.38'), lessThan(0));
      expect(compareVersions('3.38.10', '3.38.9'), greaterThan(0));
      expect(compareVersions('3.44', '3.44.0'), 0);
    });

    test('ignores pre-release and build suffixes', () {
      expect(compareVersions('3.50.0-1.0.pre', '3.50.0'), 0);
    });
  });

  group('FlutterRelease.find', () {
    test('full version and minor line', () {
      expect(FlutterRelease.find('3.38.10')?.dartVersion, '3.10.9');
      expect(FlutterRelease.find('3.38')?.version, '3.38.10');
      expect(FlutterRelease.find(' 3.44 ')?.version, '3.44.9');
    });

    test('unlisted patch keeps the patch and the line\'s Dart version', () {
      final release = FlutterRelease.find('3.47.2')!;
      expect(release.version, '3.47.2');
      expect(release.dartVersion, '3.13.7');
      expect(release.minorLine, '3.47');
    });

    test('unsupported versions', () {
      expect(FlutterRelease.find('3.29.3'), isNull);
      expect(FlutterRelease.find('4.0'), isNull);
      expect(FlutterRelease.find('latest'), isNull);
      expect(FlutterRelease.find(null), isNull);
    });
  });

  test('isTooOld', () {
    expect(FlutterRelease.isTooOld('3.29.3'), isTrue);
    expect(FlutterRelease.isTooOld('3.32'), isFalse);
    expect(FlutterRelease.isTooOld('3.60'), isFalse);
  });

  test('dartConstraint', () {
    expect(FlutterRelease.oldest.dartConstraint, '^3.8.0');
    expect(FlutterRelease.latest.dartConstraint, '^3.14.0');
  });

  test('covers 3.32 to 3.50, newest first, one entry per line', () {
    final lines = FlutterRelease.supported.map((r) => r.minorLine).toList();
    expect(lines.first, '3.50');
    expect(lines.last, '3.32');
    expect(lines.toSet(), hasLength(lines.length));
    for (var i = 1; i < lines.length; i++) {
      expect(compareVersions(lines[i - 1], lines[i]), greaterThan(0));
    }
  });
}
