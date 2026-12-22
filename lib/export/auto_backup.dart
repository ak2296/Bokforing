import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saf_stream/saf_stream.dart';
import 'package:saf_util/saf_util.dart';
import 'package:share_plus/share_plus.dart';

import '../app/pin_lock.dart';
import '../data/activation_cloud.dart';
import '../data/repository.dart';
import '../domain/dates.dart';
import 'backup.dart';
import 'drive_backup.dart';
import 'recovery_code.dart';

/// Encrypted backups written by themselves to a folder the user picked once,
/// such as Dokument/Quee on the phone. One file per day (the day's file
/// is replaced as data changes); the [keep] newest are kept. The files stay
/// when the app's data is cleared or the app is removed.
class AutoBackup {
  static const folderKey = 'auto_backup_folder';
  static const folderNameKey = 'auto_backup_folder_name';
  static const lastKey = 'auto_backup_last';
  static const errorKey = 'auto_backup_error';

  /// Set when data changed and the backup has not been written yet.
  static const pendingKey = 'auto_backup_pending';
  static const _passwordKey = 'auto_backup_password';
  static const _codeKey = 'recovery_code';

  /// The code, e-mail and company last left with Quee.
  static const recoverySentKey = 'recovery_sent';
  static const driveKey = 'drive_backup';
  static const driveLastKey = 'drive_backup_last';
  static const driveErrorKey = 'drive_backup_error';
  static const drivePendingKey = 'drive_backup_pending';

  /// The Drive files this install wrote; restored with the data.
  static const driveFilesKey = 'drive_backup_files';

  Future<Set<String>> _driveFiles() async => ((await repo.setting(driveFilesKey)) ?? '').split(',').where((id) => id.isNotEmpty).toSet();

  /// Replaces the data with the backup's. The recovery code follows it.
  Future<void> restore(Map<String, dynamic> backup) async {
    final own = await _driveFiles();
    await Backup.restore(repo.db, backup);
    await repo.setSetting(driveFilesKey, {...own, ...await _driveFiles()}.join(','));
    final code = backup['recovery_code'] as String?;
    if (code != null) await setRecoveryCode(code);
  }
  static const keep = 3;
  static const _storage = FlutterSecureStorage();
  // Files from before the app was named Quee start with "bokforing_".
  static final _name = RegExp(r'^(quee|bokforing)_\d{4}-\d{2}-\d{2}\.bkp$');

  final Repository repo;
  final DriveBackup drive;
  AutoBackup(this.repo, {DriveBackup? drive, ActivationCloud? cloud})
      : drive = drive ?? DriveBackup(),
        _cloud = cloud;

  ActivationCloud? _cloud;

  Future<String?> recoveryCode() async {
    try {
      return await _storage.read(key: _codeKey);
    } catch (_) {
      return null;
    }
  }

  /// Makes the code once (it stays when backup is turned off and on again) or
  /// takes over the one from a restored backup.
  Future<void> setRecoveryCode([String? code]) async {
    if (code == null && await recoveryCode() != null) return;
    await _storage.write(key: _codeKey, value: code ?? RecoveryCode.generate());
    _key = null;
  }

  Future<String?> _recoveryMark() async {
    final code = await recoveryCode();
    final p = await repo.profile();
    if (code == null || p.email.trim().isEmpty) return null;
    // Hashed: the code itself stays in secure storage only.
    final hash = await Sha256().hash(utf8.encode('$code|${p.email.trim()}|${p.name.trim()}|${p.orgNumber.trim()}'));
    return base64Encode(hash.bytes);
  }

  /// True when Quee has the code with the company's present details.
  Future<bool> recoverySent() async {
    final mark = await _recoveryMark();
    return mark != null && await repo.setting(recoverySentKey) == mark;
  }

  /// Leaves the code with Quee if it is not there yet, so it can be sent to the
  /// company's e-mail later. Tried again after the next change or start.
  Future<void> syncRecovery() async {
    final mark = await _recoveryMark();
    if (mark == null || await repo.setting(recoverySentKey) == mark) return;
    final p = await repo.profile();
    final cloud = _cloud ??= ActivationCloud(SecureLockStore());
    if (await cloud.sendRecovery(name: p.name, org: p.orgNumber, email: p.email, code: (await recoveryCode())!)) {
      await repo.setSetting(recoverySentKey, mark);
    }
  }

  /// A new password for the copies to come.
  Future<void> setPassword(String password) async {
    await _storage.write(key: _passwordKey, value: password);
    _key = null;
  }

  final _saf = SafUtil();
  final _stream = SafStream();
  BackupKey? _key;
  Timer? _timer;
  Future<void>? _running;

  static String fileName(DateTime day) => 'quee_${SwedishDates.iso(day)}.bkp';

  Future<String?> folder() async {
    final f = await repo.setting(folderKey);
    return f == null || f.isEmpty ? null : f;
  }

  /// The app's own folder inside the picked one; none when the user picked a
  /// folder already called Quee.
  static List<String> subfolder(String picked) => picked.toLowerCase() == 'quee' ? const [] : const ['Quee'];

  /// Where the copies are, as shown to the user, e.g. Documents/Quee.
  Future<String> folderName() async {
    final picked = await repo.setting(folderNameKey) ?? '';
    return picked.isEmpty ? '' : [picked, ...subfolder(picked)].join('/');
  }
  Future<DateTime?> last() async => DateTime.tryParse(await repo.setting(lastKey) ?? '');
  Future<String?> lastError() async {
    final e = await repo.setting(errorKey);
    return e == null || e.isEmpty ? null : e;
  }

  /// True when a folder is chosen and the app may still write to it. After
  /// "Clear data" or a restore on a new phone the permission is gone.
  Future<bool> active() async {
    final f = await folder();
    if (f == null) return false;
    try {
      return await _saf.hasPersistedPermission(f, checkRead: true, checkWrite: true) &&
          await _storage.read(key: _passwordKey) != null;
    } catch (_) {
      return false;
    }
  }

  /// Lets the user pick the folder; null when cancelled.
  Future<({String uri, String name})?> pickFolder() async {
    final dir = await _saf.pickDirectory(writePermission: true, persistablePermission: true);
    return dir == null ? null : (uri: dir.uri, name: dir.name);
  }

  /// [password] is null when the saved one (shared with Drive) is kept.
  Future<void> turnOn(String uri, String name, String? password) async {
    if (password != null) {
      await _storage.write(key: _passwordKey, value: password);
      _key = null;
    }
    final old = await folder();
    if (old != null && old != uri) await _release(old);
    await repo.setSetting(folderKey, uri);
    await repo.setSetting(folderNameKey, name);
    await repo.setSetting(errorKey, '');
  }

  Future<void> turnOff() async {
    _timer?.cancel();
    final f = await folder();
    if (f != null) await _release(f);
    // The Drive copy uses the same password.
    if (await repo.setting(driveKey) != '1') await _storage.delete(key: _passwordKey);
    _key = null;
    await repo.setSetting(folderKey, '');
    await repo.setSetting(folderNameKey, '');
    await repo.setSetting(errorKey, '');
  }

  Future<void> _release(String uri) async {
    try {
      await _saf.releasePersistedPermission(uri, read: true, write: true);
    } catch (_) {
      // Already gone.
    }
  }

  /// Called after every saved change: the backup runs a little later, so a
  /// series of saves gives one write.
  void schedule() {
    repo.setSetting(pendingKey, '1');
    repo.setSetting(drivePendingKey, '1');
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 20), () => runQuietly());
  }

  /// Runs the copies that are on; a failure is remembered for the settings
  /// page instead of interrupting the user.
  Future<void> runQuietly({bool onlyIfPending = false}) async {
    Future<void> quietly(String pending, String error, Future<bool> Function() on, Future<Object?> Function() run) async {
      try {
        if (onlyIfPending && await repo.setting(pending) != '1') return;
        if (await on()) await run();
      } catch (e) {
        await repo.setSetting(error, '$e');
      }
    }

    await quietly(pendingKey, errorKey, active, runNow);
    await quietly(drivePendingKey, driveErrorKey, driveActive, runDrive);
    try {
      await syncRecovery();
    } catch (_) {
      // Tried again next time.
    }
  }

  Future<bool> driveActive() async {
    if (await repo.setting(driveKey) != '1') return false;
    try {
      return await _storage.read(key: _passwordKey) != null;
    } catch (_) {
      return false;
    }
  }

  Future<DateTime?> driveLast() async => DateTime.tryParse(await repo.setting(driveLastKey) ?? '');
  Future<String?> driveError() async {
    final e = await repo.setting(driveErrorKey);
    return e == null || e.isEmpty ? null : e;
  }

  Future<bool> hasPassword() async => await _storage.read(key: _passwordKey) != null;

  /// Connects Google Drive; [password] is null when one is already saved.
  /// False when the user backs out of Google's screens.
  Future<bool> turnOnDrive(String? password) async {
    if (!await drive.connect()) return false;
    if (password != null) {
      await _storage.write(key: _passwordKey, value: password);
      _key = null;
    }
    await repo.setSetting(driveKey, '1');
    await repo.setSetting(driveErrorKey, '');
    return true;
  }

  Future<void> turnOffDrive() async {
    await drive.disconnect();
    await repo.setSetting(driveKey, '');
    await repo.setSetting(driveErrorKey, '');
    if (await folder() == null) {
      await _storage.delete(key: _passwordKey);
      _key = null;
    }
  }

  Future<void>? _driving;

  /// Uploads today's copy.
  Future<void> runDrive() => _driving ??= _runDrive().whenComplete(() => _driving = null);

  Future<void> _runDrive() async {
    // Cleared first: a change made during the upload sets it again.
    await repo.setSetting(drivePendingKey, '');
    try {
      final bytes = await Backup.encryptWith(await Backup.collect(repo.db), await _derivedKey());
      final ids = await drive.save(fileName(DateTime.now()), bytes, keep: keep, ours: _name, mine: await _driveFiles());
      await repo.setSetting(driveFilesKey, ids.join(','));
    } catch (e) {
      await repo.setSetting(drivePendingKey, '1');
      await repo.setSetting(driveErrorKey, '$e');
      rethrow;
    }
    await repo.setSetting(driveLastKey, DateTime.now().toIso8601String());
    await repo.setSetting(driveErrorKey, '');
  }

  /// Writes today's backup and removes the oldest beyond [keep]. Returns the
  /// file name.
  Future<String> runNow() async {
    while (_running != null) {
      await _running;
    }
    final done = Completer<void>();
    _running = done.future;
    try {
      final f = await folder();
      if (f == null) throw const BackupException('Ingen mapp är vald.');
      final bytes = await Backup.encryptWith(await Backup.collect(repo.db), await _derivedKey());
      final name = fileName(DateTime.now());
      // The permission stays on the picked folder; the subfolder is made again if removed.
      final sub = subfolder(await repo.setting(folderNameKey) ?? '');
      final dir = sub.isEmpty ? f : (await _saf.mkdirp(f, sub)).uri;
      await _stream.writeFileBytes(dir, name, 'application/octet-stream', bytes, overwrite: true);
      await _prune(dir);
      await repo.setSetting(lastKey, DateTime.now().toIso8601String());
      await repo.setSetting(errorKey, '');
      await repo.setSetting(pendingKey, '');
      return name;
    } finally {
      _running = null;
      done.complete();
    }
  }

  Future<BackupKey> _derivedKey() async {
    final cached = _key;
    if (cached != null) return cached;
    final password = await _storage.read(key: _passwordKey);
    if (password == null) throw const BackupException('Lösenordet för automatisk säkerhetskopia saknas. Slå på den igen.');
    return _key = await BackupKey.derive(password, code: await recoveryCode());
  }

  /// Only the app's own backup files are ever deleted, never anything else
  /// in the folder.
  Future<void> _prune(String folder) async {
    final files = (await _saf.list(folder)).where((d) => !d.isDir && _name.hasMatch(d.name)).toList()
      ..sort((a, b) => b.name.compareTo(a.name));
    for (final old in files.skip(keep)) {
      try {
        await _saf.delete(old.uri, false);
      } catch (_) {
        // Try again next time.
      }
    }
  }

  /// A fresh backup offered to Google Drive, OneDrive, Box or any other app
  /// through Android's share menu. [password] is needed when automatic
  /// backup is off.
  Future<void> share({String? password}) async {
    final key = password != null ? await BackupKey.derive(password, code: await recoveryCode()) : await _derivedKey();
    final bytes = await Backup.encryptWith(await Backup.collect(repo.db), key);
    final tmp = File(p.join((await getTemporaryDirectory()).path, fileName(DateTime.now())));
    await tmp.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(tmp.path, mimeType: 'application/octet-stream')],
      subject: 'Säkerhetskopia Quee ${SwedishDates.iso(DateTime.now())}',
    ));
  }
}
