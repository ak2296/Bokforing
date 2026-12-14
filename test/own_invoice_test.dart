import 'package:bokforing/domain/own_invoice.dart';
import 'package:flutter_test/flutter_test.dart';

/// Made-up company and customers.
void main() {
  const org = '556000-0167', names = ['Exempel Städ AB'];
  bool own(String text) => looksOwnInvoice(text, orgNumber: org, ownNames: names);

  test('the owner as sender is income, with the number also inside the momsreg.nr', () {
    expect(own('FAKTURA\nKund\nBokhandeln Norr AB\nAtt betala 5 000,00\nMomsreg.nr SE556000016701'), isTrue);
    expect(own('Exempel Städ AB\nFaktureras till: Anna Svensson\nOrg.nr 556000-0167'), isTrue);
  });

  test('the owner as buyer, or without the number on the paper, is not', () {
    expect(own('Grossisten AB\nKund\nExempel Städ AB\nOrg.nr 556000-0167\nOrg.nr 556999-0001'), isFalse);
    expect(own('Grossisten AB\nFaktureras till: Exempel Städ AB\nVårt org.nr 556999-0001'), isFalse);
    expect(own('Exempel Städ AB\nFaktura\nKund: Anna'), isFalse);
    expect(looksOwnInvoice('556000-0167', orgNumber: '', ownNames: names), isFalse);
  });

  test('the customer is read after the label, not from a customer number', () {
    expect(customerOn('Kund nr 44\nFaktureras till: Anna Svensson\nLillgatan 9', ownNames: names), 'Anna Svensson');
    expect(customerOn('Kund\nBokhandeln Norr AB', ownNames: names), 'Bokhandeln Norr AB');
    expect(customerOn('Faktura 1001', ownNames: names), isNull);
  });

  test('a paper from a supplier booked before is theirs, unless that name is the buyer', () {
    bool known(String text) => namesKnownSupplier(text, suppliers: const ['Exempelbryggeriet AB'], ownNames: const ['Testkrogen']);
    expect(known('KREDITNOTA\nOrg.nr 556000-0175\nExempelbryggeriet AB, Box 1'), isTrue);
    expect(known('FAKTURA\nKund: Exempelbryggeriet AB'), isFalse);
    expect(known('FAKTURA\nExempelbryggeriet lager 24 st'), isFalse);
  });
}
