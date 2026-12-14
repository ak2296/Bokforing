import 'package:bokforing/domain/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sums are exact, × and ÷ first, and percent works as on a phone', () {
    expect(calculate('0,1+0,2'), '0,3');
    expect(calculate('2+3×4'), '14');
    expect(calculate('200+25%'), '250');
    expect(calculate('200−25%'), '150');
    expect(calculate('200×25%'), '50');
    expect(calculate('200÷25%'), '800');
    expect(calculate('100+50+10%'), '165');
    expect(calculate('1÷3'), '0,33');
    expect(calculate('2÷3'), '0,67');
    expect(calculate('−5−2,50'), '−7,5');
    expect(calculate('1250,50+'), '1250,5');
    expect(calculate('5÷0'), isNull);
    expect(calculate(''), isNull);
  });
}
