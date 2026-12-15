import 'dart:convert';

import 'package:auto_lead_pro/core/app_version/version_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const updateUrl = 'https://play.google.com/store/apps/details?id=com.brandvaro.app';

Map<String, Object?> config({String min = '1.0.0', String latest = '1.0.0', String? url = updateUrl, String? message}) => {
      'android': {'min_version': min, 'latest_version': latest, 'update_url': url, if (message != null) 'message': message},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('AppVersion', () {
    test('reads 1.2.3, ignores the build number, pads missing parts', () {
      expect(AppVersion.parse('1.2.3+45').toString(), '1.2.3');
      expect(AppVersion.parse('2').toString(), '2.0.0');
      expect(AppVersion.parse('1.10'), AppVersion.parse('1.10.0'));
    });
    test('compares numerically, not as text', () {
      expect(AppVersion.parse('1.10.0')!.compareTo(AppVersion.parse('1.9.9')!), greaterThan(0));
      expect(AppVersion.parse('1.0.0')!.compareTo(AppVersion.parse('1.0.0')!), 0);
      expect(AppVersion.parse('2.0.0')!.compareTo(AppVersion.parse('1.9.9')!), greaterThan(0));
      expect(AppVersion.parse('1.0.0')!.compareTo(AppVersion.parse('2.0.0')!), lessThan(0));
    });
    test('nonsense is null', () {
      expect(AppVersion.parse(''), isNull);
      expect(AppVersion.parse('abc'), isNull);
      expect(AppVersion.parse('1.x.2'), isNull);
    });
  });

  group('decide', () {
    VersionPolicy p({String? min, String? latest}) => VersionPolicy(min: AppVersion.parse(min ?? ''), latest: AppVersion.parse(latest ?? ''));
    final v = AppVersion.parse('1.2.0')!;
    test('older than the minimum: required', () => expect(decide(v, p(min: '1.3.0', latest: '1.4.0')), UpdateNeed.required));
    test('at the minimum, older than the latest: optional', () => expect(decide(v, p(min: '1.2.0', latest: '1.4.0')), UpdateNeed.optional));
    test('up to date: none', () => expect(decide(v, p(min: '1.0.0', latest: '1.2.0')), UpdateNeed.none));
    test('newer than the server knows (a test build): none', () => expect(decide(v, p(min: '1.0.0', latest: '1.1.0')), UpdateNeed.none));
    test('no versions set: none', () => expect(decide(v, p()), UpdateNeed.none));
  });

  group('VersionCheck', () {
    late List<http.Request> requests;
    late http.Response Function() answer;
    VersionCheck make({String current = '1.0.0', TargetPlatform platform = TargetPlatform.android, bool offline = false}) => VersionCheck(
          baseUrl: 'https://crm.test',
          apiKey: 'anon',
          platform: platform,
          currentVersion: () async => current,
          client: MockClient((r) async {
            requests.add(r);
            if (offline) throw const SocketExceptionLike();
            return answer();
          }),
        );
    setUp(() {
      requests = [];
      answer = () => http.Response(jsonEncode(config(min: '1.1.0', latest: '1.2.0')), 200);
    });

    test("asks the CRM's app-config function with the app's public key", () async {
      final s = await make().check();
      expect(requests.single.method, 'GET');
      expect(requests.single.url.toString(), 'https://crm.test/functions/v1/app-config');
      expect(requests.single.headers['apikey'], 'anon');
      expect(s.need, UpdateNeed.required);
      expect((s.current.toString(), s.policy!.min.toString(), s.policy!.updateUrl), ('1.0.0', '1.1.0', updateUrl));
    });

    test('the function is not there yet (404): nothing happens', () async {
      answer = () => http.Response('not found', 404);
      expect((await make().check()).need, UpdateNeed.none);
    });

    test('a broken answer: nothing happens', () async {
      answer = () => http.Response('<html>', 200);
      expect((await make().check()).need, UpdateNeed.none);
    });

    test('no entry for this platform (iPhone): nothing happens', () async {
      expect((await make(platform: TargetPlatform.iOS).check()).need, UpdateNeed.none);
    });

    test('offline: the last answer still counts, so an old app stays blocked', () async {
      await make().check();
      expect((await make(offline: true).check()).need, UpdateNeed.required);
    });

    test('the function removed later (404): the old answer no longer blocks, even offline afterwards', () async {
      await make().check();
      answer = () => http.Response('not found', 404);
      expect((await make().check()).need, UpdateNeed.none);
      expect((await make(offline: true).check()).need, UpdateNeed.none);
    });

    test('offline with no earlier answer: nothing happens', () async {
      expect((await make(offline: true).check()).need, UpdateNeed.none);
    });
  });

  group('VersionGate', () {
    late List<Uri> opened;
    late VersionStatus status;
    late int checks;
    setUp(() {
      opened = [];
      checks = 0;
    });
    VersionStatus st(UpdateNeed need, {String? url = updateUrl, String? message}) => VersionStatus(
        need, AppVersion.parse('1.0.0')!,
        VersionPolicy(min: AppVersion.parse('1.1.0'), latest: AppVersion.parse('1.2.0'), updateUrl: url, message: message));

    Future<void> show(WidgetTester t) async {
      await t.pumpWidget(MaterialApp(
        builder: (context, child) => VersionGate(
          check: () async {
            checks++;
            return status;
          },
          open: (u) async => opened.add(u),
          child: child!,
        ),
        home: const Scaffold(body: Text('the app')),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('required: a full screen blocks the app; Update opens the store', (t) async {
      status = st(UpdateNeed.required);
      await show(t);
      expect(find.text('the app'), findsNothing);
      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('This version of Brandvaro is no longer supported. Please update to continue.'), findsOneWidget);
      expect(find.text('Your version: 1.0.0 · Needed: 1.1.0 or newer'), findsOneWidget);
      await t.tap(find.text('Update'));
      expect(opened.single.toString(), updateUrl);
    });

    testWidgets("required: the owner's own message replaces the default text", (t) async {
      status = st(UpdateNeed.required, message: 'Install the new version from the link your manager sent.');
      await show(t);
      expect(find.text('Install the new version from the link your manager sent.'), findsOneWidget);
    });

    testWidgets('required with no update link: says to ask a manager', (t) async {
      status = st(UpdateNeed.required, url: null);
      await show(t);
      expect(find.text('Update'), findsNothing);
      expect(find.text('Ask your manager for the new version.'), findsOneWidget);
    });

    testWidgets('required: Check again lets the app through once updated', (t) async {
      status = st(UpdateNeed.required);
      await show(t);
      status = st(UpdateNeed.none);
      await t.tap(find.text('Check again'));
      await t.pumpAndSettle();
      expect(find.text('the app'), findsOneWidget);
    });

    testWidgets('optional: a banner over the app; Later hides it for that version, also next time', (t) async {
      status = st(UpdateNeed.optional);
      await show(t);
      expect(find.text('the app'), findsOneWidget);
      expect(find.text('A new version of Brandvaro (1.2.0) is available.'), findsOneWidget);
      await t.tap(find.text('Later'));
      await t.pumpAndSettle();
      expect(find.textContaining('A new version'), findsNothing);
      await show(t);
      expect(find.textContaining('A new version'), findsNothing, reason: 'Later is remembered for 1.2.0');
    });

    testWidgets('optional: Update opens the store', (t) async {
      status = st(UpdateNeed.optional);
      await show(t);
      await t.tap(find.text('Update'));
      expect(opened.single.toString(), updateUrl);
    });

    testWidgets('up to date: just the app', (t) async {
      status = st(UpdateNeed.none);
      await show(t);
      expect(find.text('the app'), findsOneWidget);
      expect(find.text('Update required'), findsNothing);
    });

    testWidgets('checks again when the app comes back to the front', (t) async {
      status = st(UpdateNeed.none);
      await show(t);
      expect(checks, 1);
      status = st(UpdateNeed.required);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(checks, 2);
      expect(find.text('Update required'), findsOneWidget);
    });
  });
}

/// A network failure, as the http client throws it.
class SocketExceptionLike implements Exception {
  const SocketExceptionLike();
}
