import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../app/pin_lock.dart';
import '../domain/company_pair.dart';

class CloudException implements Exception {
  final String message;
  const CloudException(this.message);
  @override
  String toString() => message;
}

/// The owner's answer to an order, as the customer's phone sees it.
class OrderAnswer {
  /// 'ny', 'betald', 'skickad' or 'avslagen'.
  final String status;
  final String code;
  const OrderAnswer(this.status, this.code);
}

/// A message from the owner: on this phone's order, or to every customer.
typedef OwnerMessage = ({String doc, String updated, String text});

/// Sends an activation order to the owner and collects the code that comes
/// back. It talks to Firestore over its REST interface (no extra Android
/// libraries); the customer signs in anonymously. Only the company name, the
/// org number and a hash of the pair leave the phone.
class ActivationCloud {
  /// A public identifier, not a secret: what the customer may do is decided by
  /// the rules published in Firebase (firestore.rules).
  static const apiKey = 'AIzaSyCwc-pOVdt7QD_XK04_m8DjGyxOdzZvJ-g';
  static const _project = 'quee-aktivering';
  static const _root = 'projects/$_project/databases/(default)/documents';
  static const _docs = 'https://firestore.googleapis.com/v1/$_root';
  static const trialDays = 7;
  static const _broadcast = 'broadcast/all';
  static const keepDays = 30;
  static const _kRefresh = 'cloud_refresh';
  static const _kUid = 'cloud_uid';

  final http.Client _http;
  final LockStore _store;
  final DateTime Function() _now;
  String? _idToken;
  DateTime? _expires;

  ActivationCloud(this._store, {http.Client? client, DateTime Function()? now})
      : _http = client ?? http.Client(),
        _now = now ?? DateTime.now;

  Future<Map<String, dynamic>> _send(String method, String url, {Object? body, String? token}) async {
    final req = http.Request(method, Uri.parse(url))
      ..headers['content-type'] = 'application/json'
      ..headers['accept-charset'] = 'utf-8';
    if (token != null) req.headers['authorization'] = 'Bearer $token';
    if (body != null) req.body = jsonEncode(body);
    final http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(const Duration(seconds: 20)));
    } catch (_) {
      throw const CloudException('Ingen kontakt med servern. Kontrollera nätet och försök igen.');
    }
    final text = utf8.decode(res.bodyBytes);
    final json = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    if (res.statusCode >= 200 && res.statusCode < 300) return json is Map<String, dynamic> ? json : {'list': json};
    throw _CloudHttp(res.statusCode);
  }

  Future<void> _signIn() async {
    final refresh = await _store.read(_kRefresh);
    if (refresh != null) {
      try {
        final r = await _http
            .post(Uri.parse('https://securetoken.googleapis.com/v1/token?key=$apiKey'),
                headers: {'content-type': 'application/x-www-form-urlencoded'}, body: 'grant_type=refresh_token&refresh_token=$refresh')
            .timeout(const Duration(seconds: 20));
        if (r.statusCode == 200) {
          final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
          _remember(j['id_token'] as String, j['expires_in'] as String);
          await _store.write(_kRefresh, j['refresh_token'] as String);
          await _store.write(_kUid, j['user_id'] as String);
          return;
        }
      } catch (_) {
        throw const CloudException('Ingen kontakt med servern. Kontrollera nätet och försök igen.');
      }
    }
    try {
      final j = await _send('POST', 'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=$apiKey', body: {'returnSecureToken': true});
      _remember(j['idToken'] as String, j['expiresIn'] as String);
      await _store.write(_kRefresh, j['refreshToken'] as String);
      await _store.write(_kUid, j['localId'] as String);
    } on _CloudHttp {
      throw const CloudException('Servern tog inte emot inloggningen. Försök igen senare.');
    }
  }

  void _remember(String token, String expiresInSeconds) {
    _idToken = token;
    _expires = _now().add(Duration(seconds: (int.tryParse(expiresInSeconds) ?? 3600) - 60));
  }

  Future<String> _token() async {
    if (_idToken == null || _expires == null || !_expires!.isAfter(_now())) await _signIn();
    return _idToken!;
  }

  Future<String> _uid() async {
    await _token();
    return (await _store.read(_kUid))!;
  }

  static String _newId() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final r = Random.secure();
    return List.generate(20, (_) => chars[r.nextInt(chars.length)]).join();
  }

  static Map<String, dynamic> _s(String v) => {'stringValue': v};

  /// Sends the order. The trial starts at once when this company name and org
  /// number pair has not had one: [trialStart] is the server's time then.
  Future<({String id, DateTime? trialStart})> order(String name, String org, {String street = '', String zip = '', String city = '', String email = ''}) async {
    final pair = await CompanyPair.hash(name, org);
    final uid = await _uid();
    final id = _newId();
    final now = _now().toUtc();
    final token = await _token();
    Future<void> send({required bool withAddress}) => _send('POST', '$_docs:commit', token: token, body: {
          'writes': [
            {
              'update': {
                'name': '$_root/requests/$id',
                'fields': {
                  'uid': _s(uid),
                  'name': _s(name.trim()),
                  'org': _s(org.trim()),
                  // The address is only sent when it is filled in; the owner sees it on the order.
                  if (withAddress && street.trim().isNotEmpty) 'street': _s(street.trim()),
                  if (withAddress && zip.trim().isNotEmpty) 'zip': _s(zip.trim()),
                  if (withAddress && city.trim().isNotEmpty) 'city': _s(city.trim()),
                  if (withAddress && email.trim().isNotEmpty) 'email': _s(email.trim()),
                  'pair': _s(pair),
                  'deleteAt': {'timestampValue': now.add(const Duration(days: keepDays)).toIso8601String()},
                  'status': _s('ny'),
                },
              },
              'updateTransforms': [
                {'fieldPath': 'createdAt', 'setToServerValue': 'REQUEST_TIME'},
              ],
              'currentDocument': {'exists': false},
            },
          ],
        });
    final hasAddress = street.trim().isNotEmpty || zip.trim().isNotEmpty || city.trim().isNotEmpty || email.trim().isNotEmpty;
    try {
      try {
        await send(withAddress: hasAddress);
      } on _CloudHttp {
        // A server that does not take the address or e-mail yet refuses the order: send it
        // without them, so the customer is never stopped by them.
        if (!hasAddress) rethrow;
        await send(withAddress: false);
      }
    } on _CloudHttp {
      throw const CloudException('Beställningen kunde inte skickas. Försök igen senare.');
    }
    return (id: id, trialStart: await _startTrial(pair, uid));
  }

  /// A second try for the same pair is refused by the rules; the phone that got
  /// the trial can still read its own start time, so a retry keeps it.
  Future<DateTime?> _startTrial(String pair, String uid) async {
    try {
      final j = await _send('POST', '$_docs:commit', token: await _token(), body: {
        'writes': [
          {
            'update': {'name': '$_root/trials/$pair', 'fields': {'uid': _s(uid)}},
            'updateTransforms': [
              {'fieldPath': 'created', 'setToServerValue': 'REQUEST_TIME'},
            ],
            'currentDocument': {'exists': false},
          },
        ],
      });
      return DateTime.tryParse(j['commitTime'] as String? ?? '')?.toLocal();
    } on _CloudHttp {
      try {
        final d = await _send('GET', '$_docs/trials/$pair', token: await _token());
        return DateTime.tryParse(((d['fields'] as Map?)?['created'] as Map?)?['timestampValue'] as String? ?? '')?.toLocal();
      } on _CloudHttp {
        return null;
      }
    }
  }

  /// The newest code the owner has sent to this phone's orders, or null when there is
  /// none or the server cannot be read. The owner may send an order a new code with
  /// another last day; the phone finds it here after its order id is forgotten.
  Future<String?> newestCode() async {
    try {
      final rows = await _send('POST', '$_docs:runQuery', token: await _token(), body: {
        'structuredQuery': {
          'from': [
            {'collectionId': 'requests'}
          ],
          'where': {
            'fieldFilter': {'field': {'fieldPath': 'uid'}, 'op': 'EQUAL', 'value': _s(await _uid())}
          },
        }
      });
      String? best;
      DateTime? bestAt;
      for (final row in (rows['list'] as List? ?? const [])) {
        final doc = (row as Map)['document'] as Map?;
        final f = (doc?['fields'] as Map?) ?? const {};
        String v(String k) => ((f[k] as Map?)?['stringValue'] as String?) ?? '';
        if (v('status') != 'skickad' || v('code').isEmpty) continue;
        final at = DateTime.tryParse(((f['createdAt'] as Map?)?['timestampValue'] as String?) ?? '') ?? DateTime(2000);
        if (bestAt == null || at.isAfter(bestAt)) (best, bestAt) = (v('code'), at);
      }
      return best;
    } on _CloudHttp {
      return null;
    } on CloudException {
      return null;
    }
  }

  /// The owner's unread messages. A phone that never ordered asks nothing, so it
  /// gets no account just by starting.
  Future<List<OwnerMessage>> messages() async {
    try {
      if (await _store.read(_kRefresh) == null) return const [];
      final token = await _token();
      final rows = await _send('POST', '$_docs:runQuery', token: token, body: {
        'structuredQuery': {
          'from': [
            {'collectionId': 'requests'}
          ],
          'where': {
            'fieldFilter': {'field': {'fieldPath': 'uid'}, 'op': 'EQUAL', 'value': _s(await _uid())}
          },
        }
      });
      return [
        ...await _toAll(token),
        for (final row in (rows['list'] as List? ?? const []))
          if (((row as Map)['document'] as Map?) case final Map d)
            if ((((d['fields'] as Map?)?['message'] as Map?)?['stringValue'] as String?) case final String text when text.isNotEmpty)
              (doc: d['name'] as String, updated: d['updateTime'] as String? ?? '', text: text),
      ];
    } on _CloudHttp {
      return const [];
    } on CloudException {
      return const [];
    }
  }

  /// The owner's message to every customer, for 30 days from when it was written.
  Future<List<OwnerMessage>> _toAll(String token) async {
    try {
      final d = await _send('GET', '$_docs/$_broadcast', token: token);
      final text = ((d['fields'] as Map?)?['message'] as Map?)?['stringValue'] as String? ?? '';
      final updated = d['updateTime'] as String? ?? '';
      final at = DateTime.tryParse(updated);
      if (text.isEmpty || at == null || _now().difference(at) > const Duration(days: 30)) return const [];
      return [(doc: _broadcast, updated: updated, text: text)];
    } on _CloudHttp {
      return const []; // There is none.
    }
  }

  /// Empties a message that has been read. Refused when the order changed since it
  /// was read, so a newer message is never wiped. False when not done.
  Future<bool> clearMessage(OwnerMessage m) async {
    // Shared by everyone: each phone only remembers it.
    if (m.doc == _broadcast) return false;
    try {
      await _send('PATCH',
          'https://firestore.googleapis.com/v1/${m.doc}?updateMask.fieldPaths=message&currentDocument.updateTime=${Uri.encodeQueryComponent(m.updated)}',
          token: await _token(), body: {'fields': {'message': _s('')}});
      return true;
    } on _CloudHttp {
      return false;
    } on CloudException {
      return false;
    }
  }

  /// Writes the company's address into this phone's own orders (also activated ones) that
  /// do not have it yet, so the owner's customer card shows it. Only filled-in parts are
  /// written, so an empty field never erases what is there. False when it could not be
  /// done, so it is tried again.
  Future<bool> syncAddress({required String org, required String street, required String zip, required String city, String email = ''}) async {
    final wanted = {
      if (street.trim().isNotEmpty) 'street': street.trim(),
      if (zip.trim().isNotEmpty) 'zip': zip.trim(),
      if (city.trim().isNotEmpty) 'city': city.trim(),
      if (email.trim().isNotEmpty) 'email': email.trim(),
    };
    if (wanted.isEmpty) return true;
    String ten(String v) {
      final d = v.replaceAll(RegExp(r'\D'), '');
      return d.length > 10 ? d.substring(d.length - 10) : d;
    }

    try {
      final token = await _token();
      final rows = await _send('POST', '$_docs:runQuery', token: token, body: {
        'structuredQuery': {
          'from': [
            {'collectionId': 'requests'}
          ],
          'where': {
            'fieldFilter': {'field': {'fieldPath': 'uid'}, 'op': 'EQUAL', 'value': _s(await _uid())}
          },
        }
      });
      var all = true;
      for (final row in (rows['list'] as List? ?? const [])) {
        final doc = (row as Map)['document'] as Map?;
        if (doc == null) continue;
        final f = (doc['fields'] as Map?) ?? const {};
        String v(String k) => ((f[k] as Map?)?['stringValue'] as String?) ?? '';
        if (ten(v('org')) != ten(org) || wanted.entries.every((e) => v(e.key) == e.value)) continue;
        final mask = wanted.keys.map((k) => 'updateMask.fieldPaths=$k').join('&');
        try {
          await _send('PATCH', 'https://firestore.googleapis.com/v1/${doc['name']}?$mask&currentDocument.exists=true',
              token: token, body: {'fields': {for (final e in wanted.entries) e.key: _s(e.value)}});
        } on _CloudHttp {
          all = false;
        }
      }
      return all;
    } on _CloudHttp {
      return false;
    } on CloudException {
      return false;
    }
  }

  /// Leaves a backup recovery code with the owner, next to the company it belongs to.
  /// Written once and never read back by the app; false when it could not be sent.
  Future<bool> sendRecovery({required String name, required String org, required String email, required String code}) async {
    try {
      final uid = await _uid();
      await _send('POST', '$_docs:commit', token: await _token(), body: {
        'writes': [
          {
            'update': {
              'name': '$_root/recovery/${_newId()}',
              'fields': {'uid': _s(uid), 'name': _s(name.trim()), 'org': _s(org.trim()), 'email': _s(email.trim()), 'code': _s(code)},
            },
            'updateTransforms': [
              {'fieldPath': 'createdAt', 'setToServerValue': 'REQUEST_TIME'},
            ],
            'currentDocument': {'exists': false},
          },
        ],
      });
      return true;
    } on _CloudHttp {
      return false;
    } on CloudException {
      return false;
    }
  }

  /// What the owner has done with the order; null when it cannot be read.
  Future<OrderAnswer?> answer(String id) async {
    try {
      final d = await _send('GET', '$_docs/requests/$id', token: await _token());
      final f = (d['fields'] as Map?) ?? const {};
      String v(String k) => ((f[k] as Map?)?['stringValue'] as String?) ?? '';
      return OrderAnswer(v('status'), v('code'));
    } on _CloudHttp {
      return null;
    }
  }
}

class _CloudHttp implements Exception {
  final int status;
  const _CloudHttp(this.status);
}
