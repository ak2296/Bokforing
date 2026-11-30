import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/domain/z_report_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _cats = [
  Category(id: 1, name: 'Mat', vat: VatRate.twelve),
  Category(id: 2, name: 'Tobak', vat: VatRate.twentyFive),
  Category(id: 4, name: 'Vin', vat: VatRate.twentyFive),
  Category(id: 5, name: 'Sprit', vat: VatRate.twentyFive),
  Category(id: 7, name: 'Konfektyr', vat: VatRate.twelve),
  Category(id: 8, name: 'Avhämtning', vat: VatRate.six),
];

bool _keep(String s) => ZReportParser.worthRemembering(s, _cats);

void main() {
  test('real row names the till prints are remembered', () {
    expect(_keep('Drycka'), isTrue);
    expect(_keep('Drycka avhämtning'), isTrue);
    expect(_keep('Mat avhämtning'), isTrue);
    expect(_keep('Folk öl'), isTrue);
  });

  test('names the phone misread are not kept as rules', () {
    // From the owner's list, made on thermal paper.
    for (final s in ['sprit mums ol c9', 'sprit non4 ,g0', 'tobak n yck d,', 'vir', 'Totak', 'mat avhämtning jy llak es']) {
      expect(_keep(s), isFalse, reason: s);
    }
  });

  group('learned rules are kept apart from the owner\'s own fields', () {
    setUpAll(sqfliteFfiInit);
    test('learned on a report: listed as learned; set up by the owner: listed as own', () async {
      final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath));
      await repo.saveCategories(const [Category(name: 'Konfektyr', vat: VatRate.twelve)]);
      final id = (await repo.categories()).single.id!;
      await repo.setZLabelRule('Pant', null);
      await repo.learnZLabelRule('Drycka', id);
      expect([for (final r in await repo.zLabelRules(learned: false)) r.label], ['pant']);
      expect([for (final r in await repo.zLabelRules(learned: true)) r.label], ['drycka']);
      expect((await repo.zLabelRules()).length, 2);
      // The owner sets the same name up by hand: it becomes theirs.
      await repo.setZLabelRule('Drycka', id);
      expect(await repo.zLabelRules(learned: true), isEmpty);
      await repo.deleteZLabelRule('Pant');
      expect([for (final r in await repo.zLabelRules()) r.label], ['drycka']);
    });
  });

  group('the one-time clean-up', () {
    setUpAll(sqfliteFfiInit);
    test('removes only learned names the phone misread, once', () async {
      final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath));
      await repo.saveCategories(const [Category(name: 'Sprit', vat: VatRate.twentyFive), Category(name: 'Vin', vat: VatRate.twentyFive)]);
      final cats = await repo.categories();
      final sprit = cats.firstWhere((c) => c.name == 'Sprit').id!, vin = cats.firstWhere((c) => c.name == 'Vin').id!;
      await repo.setZLabelRule('Sprit avhämtning', sprit); // the owner's own
      await repo.learnZLabelRule('Drycka', vin); // learned, a real name
      await repo.learnZLabelRule('sprit mums ol c9', sprit); // learned, misread
      await repo.learnZLabelRule('vir', vin); // learned, one letter off Vin
      expect(await repo.clearMisreadZLabelsOnce(), 2);
      expect([for (final r in await repo.zLabelRules()) r.label]..sort(), ['drycka', 'sprit avhämtning']);
      await repo.learnZLabelRule('vin muns g1vc', vin);
      expect(await repo.clearMisreadZLabelsOnce(), 0); // only once
    });
  });

  group('a name becomes a rule only when it comes back', () {
    setUpAll(sqfliteFfiInit);
    test('first sighting is only noted, the second keeps it', () async {
      final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath));
      expect(await repo.zLabelSeenBefore('Drycka'), isFalse);
      expect(await repo.zLabelSeenBefore('vin muns givc'), isFalse);
      expect(await repo.zLabelSeenBefore('drycka'), isTrue);
      // A misread name that never comes back stays out of the rules.
      expect(await repo.zLabelSeenBefore('vin munz givc'), isFalse);
    });
  });
}
