import 'dart:math';

/// The code that opens a backup when the password is forgotten. The app makes
/// it and leaves it with the owner of Quee; the user never has to write it down.
class RecoveryCode {
  const RecoveryCode._();

  /// No I, L, O or U, so a code read aloud or retyped is not mistaken.
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// Twenty characters in four groups, 100 random bits.
  static String generate([Random? random]) {
    final r = random ?? Random.secure();
    final chars = List.generate(20, (_) => _alphabet[r.nextInt(32)]).join();
    return [for (var i = 0; i < 20; i += 5) chars.substring(i, i + 5)].join('-');
  }

  /// The code as made, when [typed] is one (any case, spaces or no dashes).
  static String? normalize(String typed) {
    final s = typed.toUpperCase().replaceAll(RegExp(r'[\s-]'), '').replaceAll('O', '0').replaceAll(RegExp('[IL]'), '1');
    if (s.length != 20 || s.split('').any((c) => !_alphabet.contains(c))) return null;
    return [for (var i = 0; i < 20; i += 5) s.substring(i, i + 5)].join('-');
  }
}
