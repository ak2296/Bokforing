import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import 'backup.dart';

/// The encrypted backup files in the folder "Quee" on the user's own Google
/// Drive. The app asks for drive.file only: it sees the files it made itself
/// and nothing else. Restoring goes through the phone's file picker.
class DriveBackup {
  static const scopes = ['https://www.googleapis.com/auth/drive.file'];

  /// The project's web client; a public identifier, not a secret.
  static const _clientId = '760459615986-gmka5560f88inbb09dpe6ubteen4i10j.apps.googleusercontent.com';
  static const _api = 'https://www.googleapis.com/drive/v3/files';
  static const _upload = 'https://www.googleapis.com/upload/drive/v3/files';
  static const _folderType = 'application/vnd.google-apps.folder';
  static const folderName = 'Quee';

  final http.Client _http;
  final Future<String?> Function() _token;

  DriveBackup({http.Client? client, Future<String?> Function()? token})
      : _http = client ?? http.Client(),
        _token = token ?? _silentToken;

  static Future<void>? _ready;
  static Future<void> _init() => _ready ??= GoogleSignIn.instance.initialize(serverClientId: _clientId);

  static Future<String?> _silentToken() async {
    await _init();
    return (await GoogleSignIn.instance.authorizationClient.authorizationForScopes(scopes))?.accessToken;
  }

  /// Shows Google's account and consent screens; false when the user backs out.
  Future<bool> connect() async {
    await _init();
    try {
      await GoogleSignIn.instance.authorizationClient.authorizeScopes(scopes);
      return true;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return false;
      rethrow;
    }
  }

  Future<void> disconnect() async {
    try {
      await _init();
      await GoogleSignIn.instance.disconnect();
    } catch (_) {
      // Access can also be removed on the Google account page.
    }
  }

  /// Writes [bytes] as [name] and removes backups beyond the [keep] newest.
  /// Only the files in [mine], the ids this install wrote, are replaced or
  /// removed: a new phone must never touch the old phone's copies before they
  /// are restored. Returns the ids to remember.
  Future<Set<String>> save(String name, Uint8List bytes, {required int keep, required RegExp ours, required Set<String> mine}) async {
    final token = await _token();
    if (token == null) throw const BackupException('Koppla Google Drive igen.');
    final auth = {'authorization': 'Bearer $token'};

    Future<Map<String, dynamic>> send(http.BaseRequest request) async {
      request.headers.addAll(auth);
      final res = await http.Response.fromStream(await _http.send(request).timeout(const Duration(seconds: 60)));
      if (res.statusCode == 401) {
        await _forget(token);
        throw const BackupException('Koppla Google Drive igen.');
      }
      if (res.statusCode >= 300) throw BackupException('Google Drive svarade med fel (${res.statusCode}).');
      return res.body.isEmpty ? const {} : jsonDecode(res.body) as Map<String, dynamic>;
    }

    Future<List<({String id, String name})>> find(String query) async {
      final j = await send(http.Request('GET', Uri.parse(_api).replace(queryParameters: {'q': query, 'fields': 'files(id,name)'})));
      return [for (final f in j['files'] as List? ?? const []) (id: f['id'] as String, name: f['name'] as String)];
    }

    final folders = await find("name='$folderName' and mimeType='$_folderType' and trashed=false");
    final folder = folders.isNotEmpty
        ? folders.first.id
        : (await send(http.Request('POST', Uri.parse(_api))
              ..headers['content-type'] = 'application/json'
              ..body = jsonEncode({'name': folderName, 'mimeType': _folderType})))['id'] as String;

    final files = await find("'$folder' in parents and trashed=false");
    final same = files.where((f) => f.name == name && mine.contains(f.id)).firstOrNull;
    var written = same?.id ?? '';
    if (same != null) {
      await send(http.Request('PATCH', Uri.parse('$_upload/${same.id}?uploadType=media'))
        ..headers['content-type'] = 'application/octet-stream'
        ..bodyBytes = bytes);
    } else {
      // One request with name and content, so no empty file is left behind.
      const mark = 'quee-backup-part';
      final head = '--$mark\r\ncontent-type: application/json; charset=utf-8\r\n\r\n'
          '${jsonEncode({'name': name, 'parents': [folder]})}\r\n'
          '--$mark\r\ncontent-type: application/octet-stream\r\n\r\n';
      written = (await send(http.Request('POST', Uri.parse('$_upload?uploadType=multipart'))
        ..headers['content-type'] = 'multipart/related; boundary=$mark'
        ..bodyBytes = [...utf8.encode(head), ...bytes, ...utf8.encode('\r\n--$mark--')]))['id'] as String;
    }

    final backups = [
      ...files.where((f) => f.id != written && mine.contains(f.id) && ours.hasMatch(f.name)),
      (id: written, name: name),
    ]..sort((a, b) => b.name.compareTo(a.name));
    for (final old in backups.skip(keep)) {
      if (old.id != written) await send(http.Request('DELETE', Uri.parse('$_api/${old.id}')));
    }
    return {for (final b in backups.take(keep)) b.id, written};
  }

  Future<void> _forget(String token) async {
    try {
      await _init();
      await GoogleSignIn.instance.authorizationClient.clearAuthorizationToken(accessToken: token);
    } catch (_) {
      // The next silent request simply fails again.
    }
  }
}
