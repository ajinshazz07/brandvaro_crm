import 'dart:convert';
import 'dart:io';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/core/theme/theme_controller.dart';
import 'package:auto_lead_pro/features/settings/availability_cubit.dart';
import 'package:auto_lead_pro/features/recordings/upload/attach_recording_sheet.dart';
import 'package:auto_lead_pro/features/recordings/upload/phone_audio.dart';
import 'package:auto_lead_pro/features/recordings/upload/upload_queue.dart';
import 'package:auto_lead_pro/features/settings/settings_page.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/settings.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

AppUser user(AppRole r) => AppUser(id: 'me', email: 'a@b.c', name: 'Sample Person', roles: [RoleRow(r, 'c', 'b')]);

class Auth extends AuthRepository {
  AppUser u = user(AppRole.telecaller);
  @override
  AppUser get me => u;
}

class Mem extends GotrueAsyncStorage {
  const Mem();
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> setItem({required String key, required String value}) async {}
  @override
  Future<void> removeItem({required String key}) async {}
}

final calls = <http.Request>[];
http.Response Function(http.Request) reply = (_) => http.Response('[]', 200);
http.Response j(Object? o, [int code = 200]) => http.Response(jsonEncode(o), code, headers: {'content-type': 'application/json'});

class FakeSettings extends SettingsRepository {
  FakeSettings() : super(Auth());
  Availability now = const Availability(status: 'online');
  NotificationPrefs prefs = const NotificationPrefs();
  bool fail = false;
  final saved = <Object>[];
  @override
  Future<Availability> myAvailability() async => fail ? throw const AppException('down') : now;
  @override
  Future<Availability> setAvailability({required bool online, String? reason, DateTime? until}) async {
    if (fail) throw const AppException('Back-at time must be in the future and within 14 days.');
    saved.add((online, reason, until));
    return now = Availability(status: online ? 'online' : 'offline', reason: reason, until: until);
  }
  @override
  Future<NotificationPrefs> loadPrefs() async => fail ? throw const AppException('down') : prefs;
  @override
  Future<void> savePrefs(NotificationPrefs p) async {
    if (fail) throw const AppException('Could not save');
    saved.add(p);
    prefs = p;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final auth = Auth();
  late SettingsRepository repo;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'https://x.supabase.co', publishableKey: 'k',
        httpClient: MockClient((r) async { calls.add(r); final x = reply(r); return http.Response(x.body, x.statusCode, headers: x.headers, request: r); }),
        authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), pkceAsyncStorage: Mem(), detectSessionInUri: false));
    repo = SettingsRepository(auth);
  });
  setUp(() { calls.clear(); auth.u = user(AppRole.telecaller); });

  group('availability rules', () {
    final now = DateTime.utc(2026, 12, 3, 6);
    test('expired Offline counts as Online', () {
      expect(const Availability(status: 'online').isOnline(now), isTrue);
      expect(const Availability(status: 'offline').isOnline(now), isFalse);
      expect(Availability(status: 'offline', until: now.add(const Duration(minutes: 1))).isOnline(now), isFalse);
      expect(Availability(status: 'offline', until: now.subtract(const Duration(minutes: 1))).isOnline(now), isTrue);
    });
    test('who has the switch', () {
      for (final r in AppRole.values) {
        expect(user(r).canSetAvailability, {AppRole.telecaller, AppRole.headTelecaller, AppRole.manager}.contains(r), reason: r.name);
      }
    });
    test('back-at must be future and within 14 days', () {
      expect(backAtProblem(null, now), isNull);
      expect(backAtProblem(now.add(const Duration(days: 14)), now), isNull);
      expect(backAtProblem(now.add(const Duration(days: 14, minutes: 1)), now), isNotNull);
      expect(backAtProblem(now, now), isNotNull);
    });
  });

  group('saving', () {
    test('Offline sends reason and time; Online sends neither', () async {
      reply = (r) => j({'ok': true});
      final until = DateTime.now().toUtc().add(const Duration(hours: 3));
      await repo.setAvailability(online: false, reason: 'late', until: until);
      await repo.setAvailability(online: true, reason: 'late', until: until);
      final b = [for (final c in calls) jsonDecode(c.body)];
      expect(calls.first.url.path, '/rest/v1/rpc/set_availability');
      expect(b[0], {'p_user_id': 'me', 'p_status': 'offline', 'p_reason': 'late', 'p_until': until.toIso8601String()});
      expect(b[1], {'p_user_id': 'me', 'p_status': 'online', 'p_reason': null, 'p_until': null});
    });
    test('refused before sending: bad time, bad reason, wrong role', () async {
      await expectLater(repo.setAvailability(online: false, until: DateTime.now().add(const Duration(days: 20))), throwsA(isA<AppException>()));
      await expectLater(repo.setAvailability(online: false, reason: 'holiday'), throwsA(isA<AppException>()));
      auth.u = user(AppRole.viewer);
      await expectLater(repo.setAvailability(online: true), throwsA(isA<AppException>()));
      expect(calls, isEmpty);
    });
    test('server codes become readable', () {
      expect(friendlyDbError('P0001', 'invalid_until'), contains('14 days'));
      expect(friendlyDbError('P0001', 'role_not_eligible'), contains('Online'));
    });
    test('alert switches are saved for this user only, all fields', () async {
      reply = (r) => http.Response('', 201);
      await repo.savePrefs(const NotificationPrefs(newLead: false, channel: 'both'));
      final c = calls.single;
      expect(c.url.path, '/rest/v1/notification_preferences');
      expect(c.url.queryParameters['on_conflict'], 'user_id');
      final b = jsonDecode(c.body) as Map;
      expect(b['user_id'], 'me');
      expect(b['new_lead_alerts'], false);
      expect(b['channel'], 'both');
      expect(b.keys, containsAll(['followup_alerts', 'missed_followup_alerts', 'reassignment_alerts', 'owner_summary_alerts', 'updated_at']));
    });
    test('no saved row means the web defaults', () async {
      reply = (r) => j(null);
      final p = await repo.loadPrefs();
      expect((p.newLead, p.followup, p.missed, p.reassign, p.ownerSummary, p.channel), (true, true, true, true, false, 'push'));
    });
  });

  group('state', () {
    test('availability: loads, goes offline, comes back, keeps old value on failure', () async {
      final r = FakeSettings();
      final c = AvailabilityCubit(r);
      await c.load();
      expect(c.state.data!.isOnline(DateTime.now()), isTrue);
      expect(await c.set(online: false, reason: 'leave'), isNull);
      expect(c.state.data!.status, 'offline');
      r.fail = true;
      expect(await c.set(online: true), contains('14 days'));
      expect(c.state.data!.status, 'offline');
      await c.close();
    });
    test('theme choice is remembered', () async {
      SharedPreferences.setMockInitialValues({});
      final t = await ThemeController.load();
      expect(t.value, ThemeMode.system);
      await t.set(ThemeMode.dark);
      expect((await ThemeController.load()).value, ThemeMode.dark);
    });
  });

  Widget page(AppUser u, FakeSettings r, {double scale = 1, bool dark = true, ThemeController? theme}) {
    final c = AvailabilityCubit(r)..load();
    return MultiRepositoryProvider(
      providers: [RepositoryProvider<SettingsRepository>.value(value: r), RepositoryProvider<AuthRepository>.value(value: auth)],
      child: BlocProvider.value(
        value: c,
        child: MaterialApp(
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          builder: (ctx, child) => MediaQuery(data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
          home: SettingsPage(user: u, theme: theme ?? ThemeController(ThemeMode.system), onSignOut: () {}),
        ),
      ),
    );
  }

  for (final w in [280.0, 360.0, 412.0, 840.0]) {
    for (final sc in [1.0, 1.4, 2.0]) {
      for (final role in [AppRole.telecaller, AppRole.owner, AppRole.viewer]) {
        for (final dark in [true, false]) {
          testWidgets('settings ${role.name} fits $w x$sc $dark', (t) async {
            t.view.physicalSize = Size(w, 800);
            t.view.devicePixelRatio = 1;
            addTearDown(t.view.reset);
            final r = FakeSettings()..now = Availability(status: 'offline', reason: 'late', until: DateTime.now().add(const Duration(hours: 2)));
            await t.pumpWidget(page(user(role), r, scale: sc, dark: dark));
            await t.pumpAndSettle();
            await t.drag(find.byType(ListView), const Offset(0, -4000));
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);
          });
        }
      }
    }
  }

  testWidgets('going offline asks for a reason, and back online in one tap', (t) async {
    t.view.physicalSize = const Size(412, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final r = FakeSettings();
    await t.pumpWidget(page(user(AppRole.telecaller), r));
    await t.pumpAndSettle();
    expect(find.textContaining('Online'), findsWidgets);
    await t.tap(find.byType(Switch).first);
    await t.pumpAndSettle();
    expect(find.text('Go Offline'), findsWidgets);
    await t.tap(find.text('Running late'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Go Offline'));
    await t.pumpAndSettle();
    expect(r.saved.single, (false, 'late', null));
    expect(find.textContaining('Running late'), findsOneWidget);
    await t.tap(find.byType(Switch).first);
    await t.pumpAndSettle();
    expect(r.saved.last, (true, null, null));
  });

  testWidgets('cancel changes nothing', (t) async {
    t.view.physicalSize = const Size(412, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final r = FakeSettings();
    await t.pumpWidget(page(user(AppRole.telecaller), r));
    await t.pumpAndSettle();
    await t.tap(find.byType(Switch).first);
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(r.saved, isEmpty);
  });

  testWidgets('viewers get no switch and read-only alerts are still theirs', (t) async {
    t.view.physicalSize = const Size(412, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(page(user(AppRole.viewer), FakeSettings()));
    await t.pumpAndSettle();
    expect(find.text('Online status'), findsNothing);
    expect(find.text('New lead assigned'), findsOneWidget);
  });

  testWidgets('alert switch saves; a failed save switches back', (t) async {
    t.view.physicalSize = const Size(412, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final r = FakeSettings();
    await t.pumpWidget(page(user(AppRole.owner), r));
    await t.pumpAndSettle();
    final sw = find.descendant(of: find.widgetWithText(SwitchListTile, 'Follow-up due'), matching: find.byType(Switch));
    await t.tap(sw);
    await t.pumpAndSettle();
    expect((r.saved.single as NotificationPrefs).followup, isFalse);
    r.fail = true;
    await t.tap(sw);
    await t.pumpAndSettle();
    expect(t.widget<Switch>(sw).value, isFalse);
    expect(find.text('Could not save'), findsOneWidget);
  });

  testWidgets('theme choice applies', (t) async {
    t.view.physicalSize = const Size(412, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController(ThemeMode.system);
    await t.pumpWidget(page(user(AppRole.owner), FakeSettings(), theme: theme));
    await t.pumpAndSettle();
    await t.tap(find.text('Light'));
    await t.pumpAndSettle();
    expect(theme.value, ThemeMode.light);
  });

  testWidgets('sign out asks first', (t) async {
    t.view.physicalSize = const Size(412, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var out = 0;
    final r = FakeSettings();
    await t.pumpWidget(MultiRepositoryProvider(
      providers: [RepositoryProvider<SettingsRepository>.value(value: r)],
      child: BlocProvider(
        create: (_) => AvailabilityCubit(r)..load(),
        child: MaterialApp(theme: AppTheme.dark(), home: SettingsPage(user: user(AppRole.owner), theme: ThemeController(ThemeMode.system), onSignOut: () => out++)),
      ),
    ));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Sign out'), 300);
    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    expect(out, 0);
    await t.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await t.pumpAndSettle();
    expect(out, 1);
  });

  testWidgets('sign out warns when call recordings have not uploaded yet', (t) async {
    t.view.physicalSize = const Size(412, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final queue = RecordingUploadQueue(_Offline(), userId: () => 'u', token: () => 't', autoTimer: false);
    await t.runAsync(() async {
      final f = File('${Directory.systemTemp.createTempSync('rec').path}/a.m4a')
        ..writeAsBytesSync([0, 0, 0, 0x18, ...'ftypM4A '.codeUnits, ...List.filled(32, 0)]);
      await queue.addUpload('att1', f.path);
      await queue.idle;
    });
    final r = FakeSettings();
    await t.pumpWidget(MultiRepositoryProvider(
      providers: [
        RepositoryProvider<SettingsRepository>.value(value: r),
        RepositoryProvider.value(
            value: PhoneUploads(queue: queue, finder: RecordingFinder(permission: () async => true), available: () async => true)),
      ],
      child: BlocProvider(
        create: (_) => AvailabilityCubit(r)..load(),
        child: MaterialApp(home: SettingsPage(user: user(AppRole.owner), theme: ThemeController(ThemeMode.system), onSignOut: () {})),
      ),
    ));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Sign out'), 300);
    await t.runAsync(() async {
      await t.tap(find.text('Sign out'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pumpAndSettle();
    expect(find.textContaining("1 call recording hasn't uploaded yet. Signing out deletes it."), findsOneWidget);
  });
}

class _Offline implements RecordingUploader {
  @override
  Future<UploadResult> send(UploadJob job, String accessToken) async => const UploadResult(0);
}
