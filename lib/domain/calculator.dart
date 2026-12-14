/// The sum typed into the calculator, worked out exactly (no floating point) and
/// written with a comma and at most [decimals] decimals. Null when there is nothing to
/// work out or a division by zero. An operator at the end is left out.
///
/// × and ÷ go before + and −. A percent after + or − is a share of what stands
/// before it (200 + 25 % = 250); elsewhere it is hundredths (200 × 25 % = 50).
String? calculate(String input, {int decimals = 2}) {
  final tokens = [for (final m in RegExp(r'\d+(?:,\d*)?|,\d+|[+−×÷%]').allMatches(input)) m[0]!];
  while (tokens.isNotEmpty && '+−×÷'.contains(tokens.last)) {
    tokens.removeLast();
  }
  final hundred = BigInt.from(100);
  var i = 0;
  _Ratio sum = (BigInt.zero, BigInt.one);
  var sign = BigInt.one;
  var first = true;
  if (tokens.isNotEmpty && tokens.first == '−') {
    sign = -BigInt.one;
    i++;
  }
  _Ratio? number() {
    if (i >= tokens.length || '+−×÷%'.contains(tokens[i])) return null;
    final parts = tokens[i++].split(',');
    final frac = parts.length > 1 ? parts[1] : '';
    return (BigInt.parse('${parts[0]}$frac'.padLeft(1, '0')), BigInt.from(10).pow(frac.length));
  }

  bool percent() {
    if (i < tokens.length && tokens[i] == '%') {
      i++;
      return true;
    }
    return false;
  }

  while (i < tokens.length) {
    var term = number();
    if (term == null) return null;
    final isPercent = percent();
    final alone = i >= tokens.length || tokens[i] == '+' || tokens[i] == '−';
    if (isPercent) {
      term = (term.$1, term.$2 * hundred);
      if (alone && !first) term = (term.$1 * sum.$1, term.$2 * sum.$2);
    }
    while (i < tokens.length && (tokens[i] == '×' || tokens[i] == '÷')) {
      final divide = tokens[i++] == '÷';
      var next = number();
      if (next == null) return null;
      if (percent()) next = (next.$1, next.$2 * hundred);
      if (divide && next.$1 == BigInt.zero) return null;
      term = divide ? (term!.$1 * next.$2, term.$2 * next.$1) : (term!.$1 * next.$1, term.$2 * next.$2);
    }
    sum = (sum.$1 * term!.$2 + sign * term.$1 * sum.$2, sum.$2 * term.$2);
    first = false;
    if (i >= tokens.length) break;
    final op = tokens[i++];
    if (op != '+' && op != '−') return null;
    sign = op == '−' ? -BigInt.one : BigInt.one;
  }
  if (first) return null;

  // Rounded half away from zero.
  final scale = BigInt.from(10).pow(decimals);
  final negative = sum.$1.isNegative != sum.$2.isNegative;
  final num = sum.$1.abs() * scale, den = sum.$2.abs();
  final rounded = (num * BigInt.two + den) ~/ (den * BigInt.two);
  final whole = rounded ~/ scale;
  final rest = (rounded % scale).toString().padLeft(decimals, '0').replaceFirst(RegExp(r'0+$'), '');
  return '${negative && rounded != BigInt.zero ? '−' : ''}$whole${rest.isEmpty ? '' : ',$rest'}';
}

typedef _Ratio = (BigInt, BigInt);
