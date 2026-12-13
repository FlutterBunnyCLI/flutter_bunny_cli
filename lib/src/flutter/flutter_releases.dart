/// Flutter stable releases that `flutter_bunny create` supports, newest first.
///
/// Keep in sync with `hooks/lib/flutter_release.dart` in
/// flutter_bunny_templates, which holds the same table.
class FlutterRelease {
  const FlutterRelease(this.version, this.dartVersion, this.released);

  final String version;
  final String dartVersion;

  /// Release month, for the version picker.
  final String released;

  static const supported = [
    FlutterRelease('3.50.3', '3.14.3', 'Dec 2026'),
    FlutterRelease('3.47.9', '3.13.7', 'Oct 2026'),
    FlutterRelease('3.44.9', '3.12.2', 'Aug 2026'),
    FlutterRelease('3.41.9', '3.11.5', 'Apr 2026'),
    FlutterRelease('3.38.10', '3.10.9', 'Feb 2026'),
    FlutterRelease('3.35.7', '3.9.2', 'Oct 2025'),
    FlutterRelease('3.32.8', '3.8.1', 'Jul 2025'),
  ];

  static FlutterRelease get latest => supported.first;
  static FlutterRelease get oldest => supported.last;

  /// `3.38` for `3.38.10`.
  String get minorLine => version.split('.').take(2).join('.');

  /// `^3.10.0`: the `environment.sdk` constraint for this release.
  String get dartConstraint {
    final parts = dartVersion.split('.');
    return '^${parts[0]}.${parts[1]}.0';
  }

  /// Finds a release by full version (`3.38.10`) or minor line (`3.38`).
  /// A patch that is not in the table resolves to the table entry for its
  /// minor line, keeping the requested patch.
  static FlutterRelease? find(String? version) {
    if (version == null) return null;
    final trimmed = version.trim();
    for (final release in supported) {
      if (release.version == trimmed || release.minorLine == trimmed) {
        return release;
      }
    }
    final parts = trimmed.split('.');
    if (parts.length < 3) return null;
    final minor = '${parts[0]}.${parts[1]}';
    for (final release in supported) {
      if (release.minorLine == minor) {
        return FlutterRelease(trimmed, release.dartVersion, release.released);
      }
    }
    return null;
  }

  /// Whether [version] is older than the oldest supported release.
  static bool isTooOld(String version) =>
      compareVersions(version, oldest.minorLine) < 0 &&
      find(version) == null;

  @override
  String toString() => version;
}

/// Compares dotted versions numerically (`3.9` < `3.38`).
int compareVersions(String a, String b) {
  List<int> parse(String v) =>
      v.split(RegExp(r'[.+-]')).map((p) => int.tryParse(p) ?? 0).toList();
  final left = parse(a);
  final right = parse(b);
  for (var i = 0; i < 3; i++) {
    final l = i < left.length ? left[i] : 0;
    final r = i < right.length ? right[i] : 0;
    if (l != r) return l.compareTo(r);
  }
  return 0;
}
