import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The build number baked in by CI (`--dart-define=BUILD_NUMBER=<run number>`); 0 for a
/// local build, which therefore always sees the newest release as an update.
const int currentBuildNumber = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);

/// One published release of the app, for this platform.
class UpdateInfo {
  const UpdateInfo({required this.build, required this.tag, required this.url, this.size, this.notes});
  final int build;
  final String tag;
  final Uri url;
  final int? size;
  final String? notes;
}

/// Reads the build number out of a release tag such as `build-42`.
int? buildFromTag(String tag) {
  final m = RegExp(r'^build-(\d+)$').firstMatch(tag.trim());
  return m == null ? null : int.parse(m.group(1)!);
}

/// Picks this platform's file out of a GitHub "latest release" response; null if the
/// release is not one of ours or has no [assetName].
UpdateInfo? parseRelease(String body, String assetName) {
  final Object? json;
  try {
    json = jsonDecode(body);
  } on FormatException {
    return null;
  }
  if (json is! Map) return null;
  final tag = json['tag_name'];
  if (tag is! String) return null;
  final build = buildFromTag(tag);
  if (build == null) return null;
  final assets = json['assets'];
  if (assets is! List) return null;
  for (final a in assets) {
    if (a is Map && a['name'] == assetName && a['browser_download_url'] is String) {
      final size = a['size'];
      final notes = json['body'];
      return UpdateInfo(
        build: build,
        tag: tag,
        url: Uri.parse(a['browser_download_url'] as String),
        size: size is int ? size : null,
        notes: notes is String && notes.trim().isNotEmpty ? notes.trim() : null,
      );
    }
  }
  return null;
}

/// Where the newest release comes from.
abstract class UpdateSource {
  /// The newest release for this platform, or null if there is none.
  Future<UpdateInfo?> latest();
}

typedef Fetch = Future<String> Function(Uri url);

Future<String> _httpGet(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await client.getUrl(url);
    req.headers.set('Accept', 'application/vnd.github+json');
    req.headers.set('User-Agent', 'MetronomeX-updater');
    final res = await req.close().timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw HttpException('GitHub answered ${res.statusCode}', uri: url);
    }
    return await res.transform(utf8.decoder).join();
  } finally {
    client.close(force: true);
  }
}

/// The releases of the public GitHub repository, which CI publishes after every build.
class GitHubReleases implements UpdateSource {
  GitHubReleases({this.repo = 'jtdrums101-sudo/metronome', required this.assetName, Fetch? fetch})
      : _fetch = fetch ?? _httpGet;
  final String repo;
  final String assetName;
  final Fetch _fetch;

  @override
  Future<UpdateInfo?> latest() async =>
      parseRelease(await _fetch(Uri.parse('https://api.github.com/repos/$repo/releases/latest')), assetName);
}

typedef Downloader = Future<void> Function(Uri url, File dest, void Function(double? fraction) onProgress);

/// Downloads [url] to [dest], reporting the fraction done (null when the size is unknown).
Future<void> downloadFile(Uri url, File dest, void Function(double? fraction) onProgress) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.getUrl(url); // follows GitHub's redirect to the file host
    req.headers.set('User-Agent', 'MetronomeX-updater');
    final res = await req.close();
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw HttpException('Download failed (${res.statusCode})', uri: url);
    }
    await dest.parent.create(recursive: true);
    final sink = dest.openWrite();
    var got = 0;
    final total = res.contentLength;
    try {
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        onProgress(total > 0 ? got / total : null);
      }
    } finally {
      await sink.close();
    }
    if (total > 0 && got != total) {
      throw HttpException('Download incomplete ($got of $total bytes)', uri: url);
    }
  } finally {
    client.close(force: true);
  }
}

/// Raised when the user must first allow something (Android: installing from this app).
class UpdateNeedsPermission implements Exception {
  const UpdateNeedsPermission(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Downloads a release and gets it installed.
abstract class UpdateInstaller {
  Future<void> install(UpdateInfo info, void Function(double? fraction) onProgress);
}

/// Android: download the APK, then hand it to the system installer (the user taps Install;
/// the new build is signed with the same key, so it replaces this one and keeps its data).
class AndroidUpdateInstaller implements UpdateInstaller {
  AndroidUpdateInstaller({MethodChannel? channel, Downloader? download, Future<Directory> Function()? cacheDir})
      : _channel = channel ?? const MethodChannel('metronome/playback'),
        _download = download ?? downloadFile,
        _cacheDir = cacheDir ?? (() async => Directory.systemTemp);
  final MethodChannel _channel;
  final Downloader _download;
  final Future<Directory> Function() _cacheDir;

  @override
  Future<void> install(UpdateInfo info, void Function(double? fraction) onProgress) async {
    final dir = Directory('${(await _cacheDir()).path}${Platform.pathSeparator}update');
    final file = File('${dir.path}${Platform.pathSeparator}metronomex.apk');
    if (await dir.exists()) await dir.delete(recursive: true);
    await _download(info.url, file, onProgress);
    final result = await _channel.invokeMethod<String>('installApk', {'path': file.path});
    if (result == 'needsPermission') {
      throw const UpdateNeedsPermission(
          'Allow installing from MetronomeX in the screen that just opened, then press Update again.');
    }
  }
}

/// The batch script that swaps the new files in once the app has closed, puts the old
/// version back if the copy fails, starts the app again and logs each step to [logPath].
/// (A plain .bat run by cmd.exe: no hidden PowerShell or policy bypass, which security
/// software tends to block.)
String buildWindowsUpdateScript({
  required String appDir,
  required String newDir,
  required String backupDir,
  required String exeName,
  required String logPath,
}) {
  // inside set "X=..." only the percent sign needs care
  String v(String s) => s.replaceAll('%', '%%');
  const quiet = '/E /R:10 /W:1 /NFL /NDL /NJH /NJS /NP';
  return [
    '@echo off',
    'set "APP=${v(appDir)}"',
    'set "NEW=${v(newDir)}"',
    'set "BACKUP=${v(backupDir)}"',
    'set "EXE=${v(exeName)}"',
    'set "LOG=${v(logPath)}"',
    'echo Updating: waiting for the app to close> "%LOG%"',
    'set /a tries=0',
    ':wait',
    // opening the running exe for writing fails while it is still running
    '( >>"%APP%\\%EXE%" (call;) ) 2>nul && goto swap',
    'set /a tries+=1',
    'if %tries% geq 60 goto swap',
    'ping -n 2 127.0.0.1 >nul',
    'goto wait',
    ':swap',
    'echo Backing up the current version>> "%LOG%"',
    'robocopy "%APP%" "%BACKUP%" $quiet >> "%LOG%" 2>&1',
    'echo Copying the new version>> "%LOG%"',
    'robocopy "%NEW%" "%APP%" $quiet >> "%LOG%" 2>&1',
    'if errorlevel 8 (',
    '  echo The copy failed, restoring the old version>> "%LOG%"',
    '  robocopy "%BACKUP%" "%APP%" $quiet >> "%LOG%" 2>&1',
    ')',
    'echo Starting the app>> "%LOG%"',
    'start "" /D "%APP%" "%APP%\\%EXE%"',
    '',
  ].join('\r\n').replaceAll(r'$quiet', quiet);
}

/// Windows: download the zip, unpack it, then let a small batch script replace the files after
/// this process has exited, and start the new version.
class WindowsUpdateInstaller implements UpdateInstaller {
  WindowsUpdateInstaller({
    Downloader? download,
    String? appDir,
    String? exeName,
    Directory? workDir,
    Future<void> Function(String script)? launch,
    void Function()? quit,
  })  : _download = download ?? downloadFile,
        _appDir = appDir ?? File(Platform.resolvedExecutable).parent.path,
        _exeName = exeName ?? Platform.resolvedExecutable.split(RegExp(r'[\\/]')).last,
        _work = workDir ?? Directory('${Directory.systemTemp.path}${Platform.pathSeparator}metronomex-update'),
        _launch = launch ?? _launchScript,
        _quit = quit ?? (() => exit(0));
  final Downloader _download;
  final String _appDir;
  final String _exeName;
  final Directory _work;
  final Future<void> Function(String script) _launch;
  final void Function() _quit;

  static Future<void> _launchScript(String scriptPath) =>
      Process.start('cmd.exe', ['/c', scriptPath], mode: ProcessStartMode.detached).then((_) {});

  @override
  Future<void> install(UpdateInfo info, void Function(double? fraction) onProgress) async {
    // The files must be replaceable (not C:\Program Files, say): check before downloading.
    final probe = File('$_appDir${Platform.pathSeparator}.update-probe');
    try {
      await probe.writeAsString('x');
      await probe.delete();
    } on FileSystemException {
      throw const UpdateNeedsPermission(
          'The app folder is read-only. Move the MetronomeX folder somewhere you can write to '
          '(Desktop, Documents, C:\\MetronomeX) and try again.');
    }
    final sep = Platform.pathSeparator;
    if (await _work.exists()) await _work.delete(recursive: true);
    await _work.create(recursive: true);
    final zip = File('${_work.path}${sep}update.zip');
    await _download(info.url, zip, onProgress);
    final newDir = Directory('${_work.path}${sep}new');
    await extractFileToDisk(zip.path, newDir.path);
    if (!await File('${newDir.path}$sep$_exeName').exists()) {
      throw const FormatException('The downloaded update does not contain the app.');
    }
    await zip.delete();
    final script = File('${_work.path}${sep}apply.bat');
    await script.writeAsString(buildWindowsUpdateScript(
      appDir: _appDir,
      newDir: newDir.path,
      backupDir: '${_work.path}${sep}backup',
      exeName: _exeName,
      logPath: '${_work.path}${sep}update.log',
    ));
    await _launch(script.path);
    _quit();
  }
}

/// What the update screen is doing.
enum UpdateState { idle, checking, upToDate, available, downloading, error }

/// Checks for a newer release and installs it. Listen to it to show the state.
class UpdateController extends ChangeNotifier {
  UpdateController({required this.source, required this.installer, this.currentBuild = currentBuildNumber});
  final UpdateSource source;
  final UpdateInstaller installer;
  final int currentBuild;

  UpdateState _state = UpdateState.idle;
  UpdateInfo? _info;
  double? _progress;
  String? _message;

  UpdateState get state => _state;

  /// The newer release, once one is found.
  UpdateInfo? get info => _info;

  /// Download progress 0..1, null while unknown.
  double? get progress => _progress;

  /// A short explanation after a failure or when the user must do something.
  String? get message => _message;

  void _set(UpdateState s, {String? message}) {
    _state = s;
    _message = message;
    notifyListeners();
  }

  /// Looks for a newer release. With [quiet], a failure or "already newest" leaves no trace
  /// (used at launch, where nothing should pop up unless there is news).
  Future<void> check({bool quiet = false}) async {
    if (_state == UpdateState.checking || _state == UpdateState.downloading) return;
    final before = _state;
    if (!quiet) _set(UpdateState.checking);
    try {
      final latest = await source.latest();
      if (latest != null && latest.build > currentBuild) {
        _info = latest;
        _set(UpdateState.available);
      } else {
        _info = null;
        if (!quiet) {
          _set(UpdateState.upToDate);
        } else if (before != _state) {
          _set(before);
        }
      }
    } catch (e) {
      debugPrint('Update check failed: $e');
      if (!quiet) {
        _set(UpdateState.error, message: 'Could not reach GitHub. Check the connection and try again.');
      }
    }
  }

  /// Downloads and installs [info]. On Windows the app restarts itself; on Android the
  /// system installer opens and the user confirms.
  Future<void> install() async {
    final info = _info;
    if (info == null || _state == UpdateState.downloading) return;
    _progress = 0;
    _set(UpdateState.downloading);
    try {
      await installer.install(info, (f) {
        _progress = f;
        notifyListeners();
      });
      _set(UpdateState.available, message: 'The installer is open: confirm there to finish.');
    } on UpdateNeedsPermission catch (e) {
      _set(UpdateState.available, message: e.message);
    } catch (e) {
      debugPrint('Update install failed: $e');
      _set(UpdateState.error, message: 'The update failed: ${e is HttpException ? e.message : e}');
    }
  }
}
