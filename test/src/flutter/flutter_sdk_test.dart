import 'dart:io';

import 'package:flutter_bunny/src/flutter/flutter_releases.dart';
import 'package:flutter_bunny/src/flutter/flutter_sdk.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('bunny_sdk_'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('pinnedVersion', () {
    test('reads .fvmrc', () {
      File(p.join(dir.path, '.fvmrc'))
          .writeAsStringSync('{\n  "flutter": "3.38.10"\n}');
      expect(FlutterSdk.pinnedVersion(dir.path), '3.38.10');
    });

    test('null without .fvmrc or with a broken one', () {
      expect(FlutterSdk.pinnedVersion(dir.path), isNull);
      File(p.join(dir.path, '.fvmrc')).writeAsStringSync('not json');
      expect(FlutterSdk.pinnedVersion(dir.path), isNull);
    });
  });

  test('flutterInvocation uses PATH flutter without .fvmrc', () async {
    final (command, prefix) = await FlutterSdk.flutterInvocation(dir.path);
    expect(command, 'flutter');
    expect(prefix, isEmpty);
  });

  group('toolchainWarningsFor', () {
    FlutterRelease release(String v) => FlutterRelease.find(v)!;

    test('Java 25 breaks Android before 3.44', () {
      for (final v in ['3.32', '3.38', '3.41']) {
        final warnings =
            FlutterSdk.toolchainWarningsFor(release(v), java: 25, xcode: null);
        expect(warnings.single, contains('JDK 21'), reason: v);
      }
    });

    test('Java 24 works from 3.38, not on 3.35', () {
      expect(
        FlutterSdk.toolchainWarningsFor(release('3.38'), java: 24, xcode: null),
        isEmpty,
      );
      expect(
        FlutterSdk.toolchainWarningsFor(release('3.35'), java: 24, xcode: null),
        hasLength(1),
      );
    });

    test('any Java works from 3.44', () {
      expect(
        FlutterSdk.toolchainWarningsFor(release('3.44'), java: 25, xcode: 27),
        isEmpty,
      );
    });

    test('Xcode 27 breaks iOS before 3.44', () {
      final warnings =
          FlutterSdk.toolchainWarningsFor(release('3.38'), java: 21, xcode: 27);
      expect(warnings.single, contains('Xcode 27'));
      expect(
        FlutterSdk.toolchainWarningsFor(release('3.38'), java: 21, xcode: 26),
        isEmpty,
      );
    });

    test('no warnings when the toolchain is unknown', () {
      expect(
        FlutterSdk.toolchainWarningsFor(release('3.32'),
            java: null, xcode: null),
        isEmpty,
      );
    });
  });
}
