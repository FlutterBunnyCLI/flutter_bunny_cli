/// Flavor names Android or Xcode already use for source sets, build types or
/// targets.
const reservedFlavorNames = {
  'main',
  'test',
  'androidtest',
  'debug',
  'release',
  'profile',
  'runner',
};

/// Splits `dev, Staging,prod` into `[dev, staging, prod]`, dropping blanks
/// and duplicates.
List<String> parseFlavorNames(String value) => value
    .split(',')
    .map((name) => name.trim().toLowerCase())
    .where((name) => name.isNotEmpty)
    .toSet()
    .toList();

/// Why [flavors] can't be used, or `null` when they can. An empty list
/// (no flavors) is valid.
String? flavorNamesError(List<String> flavors) {
  for (final name in flavors) {
    if (!RegExp(r'^[a-z][a-z0-9]*$').hasMatch(name)) {
      return 'Invalid flavor "$name": use lowercase letters and digits, starting with a letter.';
    }
    if (reservedFlavorNames.contains(name)) {
      return 'Flavor "$name" is reserved by Android or Xcode; pick another name.';
    }
  }
  if (flavors.length == 1) {
    return 'Give at least two flavors, or none.';
  }
  return null;
}
