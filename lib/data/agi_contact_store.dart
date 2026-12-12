import 'dart:convert';

import '../domain/agi.dart';
import 'repository.dart';

const _contactKey = 'agi_contact';
const ocrKey = 'skattekonto_ocr';

/// The contact person the arbetsgivardeklaration file asks for. Kept on the phone.
Future<AgiContact> loadAgiContact(Repository repo) async {
  final raw = await repo.setting(_contactKey);
  if (raw == null || raw.isEmpty) return const AgiContact();
  try {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return AgiContact(name: '${j['name'] ?? ''}', phone: '${j['phone'] ?? ''}', email: '${j['email'] ?? ''}');
  } on FormatException {
    return const AgiContact();
  }
}

Future<void> saveAgiContact(Repository repo, AgiContact c) =>
    repo.setSetting(_contactKey, jsonEncode({'name': c.name, 'phone': c.phone, 'email': c.email}));
