import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/ui/update_tile.dart';
import 'package:metronome_app/update/updater.dart';

import 'controller_test.dart' show testLibrary;

String release(String tag, {List<String> assets = const ['metronomex.apk', 'metronomex-windows.zip'], String body = ''}) =>
    jsonEncode({
      'tag_name': tag,
      'body': body,
      'assets': [
        for (final a in assets)
          {'name': a, 'size': 1234, 'browser_download_url': 'https://example.test/dl/$tag/$a'},
      ],
    });

class FakeSource implements UpdateSource {
  FakeSource(this.result);
  Object? result; // UpdateInfo, null, or an Exception to throw
  int calls = 0;
  @override
  Future<UpdateInfo?> latest() async {
    calls++;
    final r = result;
    if (r is Exception) throw r;
    return r as UpdateInfo?;
  }
}

class FakeInstaller implements UpdateInstaller {
  FakeInstaller({this.error});
  Object? error;
  UpdateInfo? installed;
  @override
  Future<void> install(UpdateInfo info, void Function(double? fraction) onProgress) async {
    onProgress(0.5);
    if (error != null) throw error!;
    installed = info;
  }
}

UpdateInfo info(int build) => UpdateInfo(build: build, tag: 'build-$build', url: Uri.parse('https://example.test/x'));

void main() {
  group('release parsing', () {
    test('reads the build number from the tag and picks this platform\'s file', () {
      final i = parseRelease(release('build-42', body: ' Wide layouts '), 'metronomex.apk')!;
      expect(i.build, 42);
      expect(i.tag, 'build-42');
      expect(i.url.toString(), 'https://example.test/dl/build-42/metronomex.apk');
      expect(i.size, 1234);
      expect(i.notes, 'Wide layouts');
      final w = parseRelease(release('build-42'), 'metronomex-windows.zip')!;
      expect(w.url.path, endsWith('metronomex-windows.zip'));
    });

    test('ignores releases that are not ours or lack the file', () {
      expect(parseRelease(release('v1.0.0'), 'metronomex.apk'), isNull);
      expect(parseRelease(release('build-x'), 'metronomex.apk'), isNull);
      expect(parseRelease(release('build-7', assets: ['other.zip']), 'metronomex.apk'), isNull);
      expect(parseRelease('not json', 'metronomex.apk'), isNull);
      expect(parseRelease('[]', 'metronomex.apk'), isNull);
      expect(parseRelease('{}', 'metronomex.apk'), isNull);
    });

    test('empty notes become null; builds compare as numbers, not text', () {
      expect(parseRelease(release('build-9', body: '  '), 'metronomex.apk')!.notes, isNull);
      expect(buildFromTag('build-100')! > buildFromTag('build-99')!, isTrue);
    });

    test('GitHubReleases asks the releases/latest address of the repository', () async {
      Uri? asked;
      final src = GitHubReleases(
        repo: 'a/b',
        assetName: 'metronomex.apk',
        fetch: (u) async {
          asked = u;
          return release('build-5');
        },
      );
      expect((await src.latest())!.build, 5);
      expect(asked.toString(), 'https://api.github.com/repos/a/b/releases/latest');
    });
  });

  group('UpdateController', () {
    test('a newer build becomes available; the same or older one does not', () async {
      final src = FakeSource(info(10));
      final c = UpdateController(source: src, installer: FakeInstaller(), currentBuild: 9);
      await c.check();
      expect(c.state, UpdateState.available);
      expect(c.info!.build, 10);

      final same = UpdateController(source: FakeSource(info(9)), installer: FakeInstaller(), currentBuild: 9);
      await same.check();
      expect(same.state, UpdateState.upToDate);
      expect(same.info, isNull);

      final none = UpdateController(source: FakeSource(null), installer: FakeInstaller(), currentBuild: 9);
      await none.check();
      expect(none.state, UpdateState.upToDate);
    });

    test('a quiet check says nothing unless there is news, and never shows an error', () async {
      final c = UpdateController(source: FakeSource(info(3)), installer: FakeInstaller(), currentBuild: 3);
      var notified = 0;
      c.addListener(() => notified++);
      await c.check(quiet: true);
      expect(c.state, UpdateState.idle);
      expect(notified, 0);

      final offline = UpdateController(source: FakeSource(const SocketException('down')), installer: FakeInstaller());
      await offline.check(quiet: true);
      expect(offline.state, UpdateState.idle);

      final news = UpdateController(source: FakeSource(info(4)), installer: FakeInstaller(), currentBuild: 3);
      await news.check(quiet: true);
      expect(news.state, UpdateState.available);
    });

    test('a failed manual check shows a message and can be retried', () async {
      final src = FakeSource(const SocketException('down'));
      final c = UpdateController(source: src, installer: FakeInstaller(), currentBuild: 1);
      await c.check();
      expect(c.state, UpdateState.error);
      expect(c.message, contains('GitHub'));
      src.result = info(2);
      await c.check();
      expect(c.state, UpdateState.available);
    });

    test('install hands the release to the installer and reports progress', () async {
      final inst = FakeInstaller();
      final c = UpdateController(source: FakeSource(info(5)), installer: inst, currentBuild: 1);
      await c.check();
      final seen = <UpdateState>[];
      c.addListener(() => seen.add(c.state));
      await c.install();
      expect(inst.installed!.build, 5);
      expect(seen, contains(UpdateState.downloading));
      expect(c.state, UpdateState.available);
      expect(c.message, isNotNull);
    });

    test('install failures and missing permission are reported, not thrown', () async {
      final c = UpdateController(
          source: FakeSource(info(5)), installer: FakeInstaller(error: const HttpException('boom')), currentBuild: 1);
      await c.check();
      await c.install();
      expect(c.state, UpdateState.error);
      expect(c.message, contains('boom'));

      final p = UpdateController(
          source: FakeSource(info(5)),
          installer: FakeInstaller(error: const UpdateNeedsPermission('Allow it first')),
          currentBuild: 1);
      await p.check();
      await p.install();
      expect(p.state, UpdateState.available);
      expect(p.message, 'Allow it first');
    });

    test('install without a found update does nothing', () async {
      final inst = FakeInstaller();
      final c = UpdateController(source: FakeSource(null), installer: inst, currentBuild: 1);
      await c.install();
      expect(inst.installed, isNull);
    });
  });

  group('Android installer', () {
    test('downloads the APK into the cache, then asks the activity to install it', () async {
      final tmp = await Directory.systemTemp.createTemp('upd-android');
      addTearDown(() => tmp.delete(recursive: true));
      final calls = <MethodCall>[];
      const channel = MethodChannel('test/updates');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return 'started';
      });
      addTearDown(() =>
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      Uri? got;
      final inst = AndroidUpdateInstaller(
        channel: channel,
        cacheDir: () async => tmp,
        download: (url, dest, progress) async {
          got = url;
          await dest.parent.create(recursive: true);
          await dest.writeAsBytes([1, 2, 3]);
          progress(1);
        },
      );
      await inst.install(info(8), (_) {});
      expect(got.toString(), 'https://example.test/x');
      expect(calls.single.method, 'installApk');
      final path = (calls.single.arguments as Map)['path'] as String;
      expect(path, endsWith('metronomex.apk'));
      expect(File(path).existsSync(), isTrue);
    });

    test('tells the user when Android still has to allow installs from the app', () async {
      final tmp = await Directory.systemTemp.createTemp('upd-android2');
      addTearDown(() => tmp.delete(recursive: true));
      const channel = MethodChannel('test/updates2');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => 'needsPermission');
      addTearDown(() =>
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      final inst = AndroidUpdateInstaller(
        channel: channel,
        cacheDir: () async => tmp,
        download: (u, d, p) async {
          await d.parent.create(recursive: true);
          await d.writeAsBytes([1]);
        },
      );
      expect(() => inst.install(info(8), (_) {}), throwsA(isA<UpdateNeedsPermission>()));
    });
  });

  group('Windows installer', () {
    test('the script waits for the app, swaps the files, restores on failure, restarts and logs', () {
      final s = buildWindowsUpdateScript(
        appDir: r'C:\Apps\MetronomeX 100%',
        newDir: r'C:\Temp\new',
        backupDir: r'C:\Temp\backup',
        exeName: 'MetronomeX.exe',
        logPath: r'C:\Temp\update.log',
      );
      expect(s, startsWith('@echo off'));
      expect(s, contains(r'set "APP=C:\Apps\MetronomeX 100%%"')); // percent signs doubled
      expect(s, contains(r'set "EXE=MetronomeX.exe"'));
      expect(s, contains('ping -n')); // a pause so the app can close first
      expect(s, contains('/R:30')); // files still held are retried
      expect(s.indexOf(r'robocopy "%APP%" "%BACKUP%"'), lessThan(s.indexOf(r'robocopy "%NEW%" "%APP%"')));
      expect(s, contains('if errorlevel 8'));
      expect(s, contains(r'robocopy "%BACKUP%" "%APP%"'));
      expect(s, contains(r'start "" /D "%APP%" "%APP%\%EXE%"'));
      expect(s, contains('>> "%LOG%"'));
      expect(s, isNot(contains(r'$quiet')));
      expect(s, contains('\r\n')); // batch files want Windows line endings
      expect(s.contains('powershell'), isFalse);
    });

    test('downloads, unpacks, checks the exe is there, writes the script, launches it and quits', () async {
      final root = await Directory.systemTemp.createTemp('upd-win');
      addTearDown(() => root.delete(recursive: true));
      final app = Directory('${root.path}/app')..createSync();
      File('${app.path}/metronome_app.exe').writeAsStringSync('old');
      final work = Directory('${root.path}/work');
      String? launched;
      var quit = false;
      final inst = WindowsUpdateInstaller(
        appDir: app.path,
        exeName: 'metronome_app.exe',
        workDir: work,
        download: (url, dest, progress) async {
          final a = Archive()
            ..addFile(ArchiveFile('metronome_app.exe', 3, utf8.encode('new')))
            ..addFile(ArchiveFile('data/readme.txt', 2, utf8.encode('hi')));
          await dest.parent.create(recursive: true);
          await dest.writeAsBytes(ZipEncoder().encode(a));
          progress(1);
        },
        launch: (script) async => launched = script,
        quit: () => quit = true,
      );
      await inst.install(info(11), (_) {});
      expect(quit, isTrue);
      expect(launched, endsWith('apply.bat'));
      final script = File(launched!).readAsStringSync();
      expect(script, contains(app.path));
      expect(File('${work.path}/new/metronome_app.exe').readAsStringSync(), 'new');
      expect(File('${work.path}/new/data/readme.txt').existsSync(), isTrue);
      // the app itself is untouched until the script runs after exit
      expect(File('${app.path}/metronome_app.exe').readAsStringSync(), 'old');
    });

    // Runs the real script with cmd.exe (only where that exists: CI's Windows machine).
    test('REAL SCRIPT: backs up, swaps the files, reaches the restart step and writes a log', () async {
      final root = await Directory.systemTemp.createTemp('upd-real');
      addTearDown(() async {
        // the restarted "app" may still be closing its window: a leftover temp folder is fine
        try {
          await root.delete(recursive: true);
        } on FileSystemException {
          // ignore
        }
      });
      final app = Directory('${root.path}\\My App')..createSync(); // a space in the path on purpose
      final next = Directory('${root.path}\\new')..createSync();
      File('${app.path}\\fake.cmd').writeAsStringSync('@echo off\r\necho old> "%~dp0marker.txt"\r\n');
      File('${app.path}\\keep.txt').writeAsStringSync('stays');
      File('${next.path}\\fake.cmd').writeAsStringSync('@echo off\r\necho new version of the app> "%~dp0marker.txt"\r\n');
      Directory('${next.path}\\data').createSync();
      File('${next.path}\\data\\app.so').writeAsStringSync('new data');
      final log = '${root.path}\\update.log';
      final bat = File('${root.path}\\apply.bat')
        ..writeAsStringSync(buildWindowsUpdateScript(
          appDir: app.path,
          newDir: next.path,
          backupDir: '${root.path}\\backup',
          exeName: 'fake.cmd',
          logPath: log,
        ));
      // started the way the app starts it: detached, nobody waits on its pipes
      await Process.start('cmd.exe', ['/c', bat.path], mode: ProcessStartMode.detached);
      // wait for the script to reach its last step (it then starts the app)
      final l = File(log);
      var text = '(no log)';
      for (var i = 0; i < 300; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (l.existsSync()) {
          try {
            text = l.readAsStringSync();
          } on FileSystemException {
            continue; // being written
          }
          if (text.contains('Starting the app')) break;
        }
      }
      expect(text, contains('Starting the app'), reason: 'log:\n$text');
      expect(text, isNot(contains('restoring')), reason: 'log:\n$text');
      expect(File('${app.path}\\fake.cmd').readAsStringSync(), contains("echo new version"));
      expect(File('${app.path}\\data\\app.so').readAsStringSync(), 'new data');
      expect(File('${app.path}\\keep.txt').readAsStringSync(), 'stays'); // other files untouched
      expect(File('${root.path}\\backup\\fake.cmd').readAsStringSync(), contains('echo old'));
    }, timeout: const Timeout(Duration(seconds: 90)), skip: !Platform.isWindows ? 'needs cmd.exe (runs in CI on Windows)' : false);

    test('refuses a download without the app inside and never launches the script', () async {
      final root = await Directory.systemTemp.createTemp('upd-win2');
      addTearDown(() => root.delete(recursive: true));
      final app = Directory('${root.path}/app')..createSync();
      var launched = false;
      final inst = WindowsUpdateInstaller(
        appDir: app.path,
        exeName: 'metronome_app.exe',
        workDir: Directory('${root.path}/work'),
        download: (url, dest, progress) async {
          final a = Archive()..addFile(ArchiveFile('other.txt', 1, [1]));
          await dest.parent.create(recursive: true);
          await dest.writeAsBytes(ZipEncoder().encode(a));
        },
        launch: (s) async => launched = true,
        quit: () => fail('must not quit'),
      );
      await expectLater(inst.install(info(11), (_) {}), throwsA(isA<FormatException>()));
      expect(launched, isFalse);
    });

    test('a folder that cannot be written to gives a clear message before any download', () async {
      var downloaded = false;
      final inst = WindowsUpdateInstaller(
        appDir: '/definitely/not/a/real/folder',
        exeName: 'x.exe',
        workDir: Directory.systemTemp,
        download: (u, d, p) async => downloaded = true,
        launch: (s) async {},
        quit: () {},
      );
      await expectLater(inst.install(info(1), (_) {}), throwsA(isA<UpdateNeedsPermission>()));
      expect(downloaded, isFalse);
    });
  });

  group('Update tile', () {
    Future<void> show(WidgetTester tester, UpdateController c) => tester.pumpWidget(MaterialApp(
          home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: UpdateTile(controller: c))),
        ));

    testWidgets('Check → up to date; a newer build shows an Update button that installs', (tester) async {
      final src = FakeSource(info(2));
      final inst = FakeInstaller();
      final c = UpdateController(source: src, installer: inst, currentBuild: 2);
      await show(tester, c);
      expect(find.text('Installed: build 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('update-check')));
      await tester.pumpAndSettle();
      expect(find.text('You are up to date'), findsOneWidget);

      src.result = info(3);
      await tester.tap(find.byKey(const Key('update-check')));
      await tester.pumpAndSettle();
      expect(find.text('Update available'), findsOneWidget);
      expect(find.textContaining('Build 3 is ready'), findsOneWidget);
      await tester.tap(find.byKey(const Key('update-install')));
      await tester.pumpAndSettle();
      expect(inst.installed!.build, 3);
    });

    testWidgets('an offline check shows the problem and a Retry button', (tester) async {
      final c = UpdateController(source: FakeSource(const SocketException('x')), installer: FakeInstaller(), currentBuild: 1);
      await show(tester, c);
      await tester.tap(find.byKey(const Key('update-check')));
      await tester.pumpAndSettle();
      expect(find.text('Update problem'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('a development build says so', (tester) async {
      final c = UpdateController(source: FakeSource(null), installer: FakeInstaller(), currentBuild: 0);
      await show(tester, c);
      expect(find.text('Installed: development build'), findsOneWidget);
    });
  });

  group('in the app', () {
    Future<void> launch(WidgetTester tester, UpdateController? u) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const SizedBox()); // a fresh app each time
      await tester.pumpWidget(MetronomeApp(engine: FakeEngine(), library: testLibrary, updates: u));
      await tester.pumpAndSettle();
    }

    testWidgets('a newer build is announced at launch with an Update action', (tester) async {
      final inst = FakeInstaller();
      final u = UpdateController(source: FakeSource(info(7)), installer: inst, currentBuild: 3);
      await launch(tester, u);
      expect(find.byKey(const Key('update-snack')), findsOneWidget);
      expect(find.text('Update available: build 7'), findsOneWidget);
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(inst.installed!.build, 7);
    });

    testWidgets('nothing is announced when up to date or offline', (tester) async {
      await launch(tester, UpdateController(source: FakeSource(info(3)), installer: FakeInstaller(), currentBuild: 3));
      expect(find.byKey(const Key('update-snack')), findsNothing);
      await launch(tester, UpdateController(source: FakeSource(const SocketException('x')), installer: FakeInstaller()));
      expect(find.byKey(const Key('update-snack')), findsNothing);
    });

    testWidgets('the Sounds tab has the Updates row only when an updater exists', (tester) async {
      await launch(tester, null);
      await tester.tap(find.descendant(of: find.byKey(const Key('nav-bar')), matching: find.text('Settings')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update-tile')), findsNothing);

      final u = UpdateController(source: FakeSource(null), installer: FakeInstaller(), currentBuild: 3);
      await launch(tester, u);
      await tester.tap(find.descendant(of: find.byKey(const Key('nav-bar')), matching: find.text('Settings')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const Key('update-tile')), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Installed: build 3'), findsOneWidget);
      await tester.tap(find.byKey(const Key('update-check')));
      await tester.pumpAndSettle();
      expect(find.text('You are up to date'), findsOneWidget);
    });
  });
}
