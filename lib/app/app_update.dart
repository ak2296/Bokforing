import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The build number CI gave this build (minutes since 1970). 0 when the app
/// was not built by CI (tests, local runs): then no update is offered.
const kBuildNumber = int.fromEnvironment('BUILD_NUMBER');

/// What the owner sees; the same as `version:` in pubspec.yaml.
const kVersion = '1.1.3';

/// Off in a Google Play build (`--dart-define=SELF_UPDATE=false`): Play updates
/// the app itself and does not allow an app to install other APK files.
const kSelfUpdate = bool.fromEnvironment('SELF_UPDATE', defaultValue: true);

/// A release in the download repository that the app can install.
class UpdateInfo {
  final int build;
  final String name;
  final String apkUrl;
  final int size;
  const UpdateInfo(this.build, this.name, this.apkUrl, this.size);

  bool isNewerThan(int installed) => installed > 0 && build > installed;
}

/// What a look at the download repository found: [reached] is false when
/// GitHub could not be read at all (no network, rate limit); [info] is null
/// when the latest release carries no build number, as releases made before
/// the update feature do, so there is nothing to compare with.
class UpdateCheck {
  final bool reached;
  final UpdateInfo? info;
  const UpdateCheck(this.reached, this.info);
}

/// Looks for a newer release of the app and installs it over the old one.
/// Installing an APK signed with the same key keeps all data; the update
/// never touches the database.
class AppUpdater {
  const AppUpdater._();

  static const releasesUrl = 'https://api.github.com/repos/ak2296/quee/releases/latest';
  static const apkName = 'Quee.apk';

  /// The release JSON from GitHub. The release text carries the build number on
  /// a line "build: 29712345"; the app file is the asset named `Quee.apk`.
  /// Null when either is missing, so a release made without them is ignored.
  static UpdateInfo? parse(Object? json) {
    if (json is! Map) return null;
    final body = '${json['body'] ?? ''}';
    final build = int.tryParse(RegExp(r'build:\s*(\d+)', caseSensitive: false).firstMatch(body)?.group(1) ?? '');
    final assets = json['assets'];
    if (build == null || assets is! List) return null;
    for (final a in assets) {
      if (a is Map && a['name'] == apkName && a['browser_download_url'] is String) {
        return UpdateInfo(
          build,
          '${json['name'] ?? json['tag_name'] ?? ''}',
          a['browser_download_url'] as String,
          (a['size'] as num?)?.toInt() ?? 0,
        );
      }
    }
    return null;
  }

  /// Looks at the latest release.
  static Future<UpdateCheck> check({http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final r = await c
          .get(Uri.parse(releasesUrl), headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Quee'})
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return const UpdateCheck(false, null);
      return UpdateCheck(true, parse(jsonDecode(r.body)));
    } catch (_) {
      return const UpdateCheck(false, null);
    } finally {
      if (client == null) c.close();
    }
  }

  /// Downloads the APK with Android's background worker, so it carries on when the
  /// owner leaves the app, with a progress notification. Tapping the finished
  /// notification opens the installer. A whole file from an earlier try is reused;
  /// older update files are removed.
  static Future<File> download(UpdateInfo u, void Function(double progress) onProgress) async {
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, 'Quee-${u.build}.apk'));
    for (final f in dir.listSync()) {
      final name = p.basename(f.path);
      if (f is File && name.startsWith('Quee-') && name.endsWith('.apk') && name != p.basename(file.path)) f.deleteSync();
    }
    if (u.size > 0 && file.existsSync() && file.lengthSync() == u.size) return file;
    final downloader = FileDownloader();
    // Without this Android may hold the download back as soon as Quee is left: run it as
    // a foreground service, and on Android 14+ as a download the user asked for.
    await downloader.configure(androidConfig: [(Config.runInForeground, Config.always)]);
    downloader.configureNotification(
        running: const TaskNotification('Quee', 'Hämtar uppdateringen'),
        complete: const TaskNotification('Quee', 'Uppdateringen är hämtad. Tryck för att installera.'),
        error: const TaskNotification('Quee', 'Uppdateringen kunde inte hämtas.'),
        progressBar: true,
        tapOpensFile: true,
    );
    final result = await downloader.download(
      DownloadTask(
        url: u.apkUrl,
        filename: p.basename(file.path),
        baseDirectory: BaseDirectory.temporary,
        headers: const {'User-Agent': 'Quee'},
        updates: Updates.statusAndProgress,
        allowPause: true,
        priority: 0,
        retries: 5,
      ),
      onProgress: (v) {
        if (v >= 0) onProgress(v);
      },
    );
    if (result.status != TaskStatus.complete || (u.size > 0 && file.lengthSync() != u.size)) {
      if (file.existsSync()) file.deleteSync();
      throw HttpException(result.exception?.description ?? 'Hämtningen avbröts');
    }
    return file;
  }

  /// Why a download failed, in plain Swedish with the technical name last, so the
  /// owner can say what went wrong.
  static String failureReason(Object e) {
    final what = switch (e) {
      TimeoutException() => 'Anslutningen svarade inte',
      SocketException() => 'Ingen kontakt med nedladdningen',
      FileSystemException() => 'Filen kunde inte sparas, kanske är telefonens minne fullt',
      HttpException(:final message) => message,
      _ => 'Okänt fel: ${e.toString().replaceAll(RegExp(r'\s+'), ' ')}',
    };
    return '$what (${e.runtimeType})';
  }

  /// Hands the APK to Android's installer. The first time, Android asks the
  /// user to allow Quee to install apps.
  static Future<OpenResult> install(File apk) => OpenFilex.open(apk.path, type: 'application/vnd.android.package-archive');
}
