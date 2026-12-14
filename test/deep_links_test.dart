import 'dart:async';

import 'package:auto_lead_pro/core/deep_links.dart';
import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/core/theme/theme_controller.dart';
import 'package:auto_lead_pro/features/auth/session_cubit.dart';
import 'package:auto_lead_pro/features/calendar/calendar_page.dart';
import 'package:auto_lead_pro/features/home/home_shell.dart';
import 'package:auto_lead_pro/features/lead_detail/lead_detail_page.dart';
import 'package:auto_lead_pro/features/notifications/notifications_page.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/dashboard_repository.dart';
import 'package:auto_lead_pro/repositories/lead_repository.dart';
import 'package:auto_lead_pro/repositories/notification_repository.dart';
import 'package:auto_lead_pro/repositories/recordings_repository.dart';
import 'package:auto_lead_pro/repositories/settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const id = '0b6f3c2e-1a2b-4c3d-8e9f-001122334455';

AppUser u(AppRole r) => AppUser(id: 'me', email: 'a@b.c', name: 'Sample Person', roles: [RoleRow(r, 'c', 'b')]);

class Auth extends AuthRepository {
  AppUser me_ = u(AppRole.owner);
  @override
  AppUser get me => me_;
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

void main() {
  group('reading links', () {
    final cases = <String, LinkTarget?>{
      'brandvaro://leads/$id': const LeadLink(id),
      'brandvaro://lead/$id': const LeadLink(id),
      'brandvaro:///leads/$id': const LeadLink(id),
      'brandvaro://leads/${id.toUpperCase()}': const LeadLink(id), // ids are not case-sensitive
      'https://app.brandvaro.com/leads/$id': const LeadLink(id),
      'https://app.brandvaro.com/leads/$id?from=push': const LeadLink(id),
      'https://app.brandvaro.com/': const PageLink(LinkPage.dashboard),
      'https://app.brandvaro.com/notifications': const PageLink(LinkPage.notifications),
      'brandvaro://notifications': const PageLink(LinkPage.notifications),
      'brandvaro://leads': const PageLink(LinkPage.leads),
      'brandvaro://calendar': const PageLink(LinkPage.calendar),
      'brandvaro://settings': const PageLink(LinkPage.settings),
      // Not ours, or not safe to act on: ignored.
      'brandvaro://leads/not-a-lead': null,
      'brandvaro://leads/$id/delete': null,
      "brandvaro://leads/1' or '1'='1": null,
      'brandvaro://admin/system-health': null,
      'https://evil.example/leads/$id': null,
      'https://app.brandvaro.com.evil.example/leads/$id': null,
      'http://app.brandvaro.com/leads/$id': null,
      'https://app.brandvaro.com/reset-password#access_token=x': null,
      'com.brandvaro.app://login-callback?code=abc': null,
    };
    cases.forEach((link, want) {
      test(link, () => expect(parseLink(Uri.parse(link)), want));
    });
  });

  group('catching links', () {
    test('the link that opened the app waits until taken, once', () async {
      final links = DeepLinks(stream: const Stream.empty(), initial: () async => Uri.parse('brandvaro://leads/$id'));
      await links.start();
      expect(links.pending.value, const LeadLink(id));
      expect(links.take(), const LeadLink(id));
      expect(links.take(), isNull);
    });

    test('the same cold-start link from both sources opens once', () async {
      final s = StreamController<Uri>();
      final links = DeepLinks(stream: s.stream, initial: () async => Uri.parse('brandvaro://leads/$id'));
      await links.start();
      expect(links.take(), const LeadLink(id));
      s.add(Uri.parse('brandvaro://leads/$id'));
      await Future<void>.delayed(Duration.zero);
      expect(links.take(), isNull);
      s.add(Uri.parse('brandvaro://notifications'));
      await Future<void>.delayed(Duration.zero);
      expect(links.take(), const PageLink(LinkPage.notifications));
      await s.close();
    });

    test('links that are not ours change nothing; a failing plugin is harmless', () async {
      final links = DeepLinks(stream: Stream.value(Uri.parse('https://evil.example/x')), initial: () async => throw Exception('no plugin'));
      await links.start();
      await Future<void>.delayed(Duration.zero);
      expect(links.pending.value, isNull);
    });
  });

  group('opening links after sign-in', () {
    final auth = Auth();
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
          url: 'https://x.supabase.co',
          publishableKey: 'k',
          // Every read comes back empty: the lead is "not available".
          httpClient: MockClient((r) async => http.Response(r.url.path.contains('/rpc/') ? 'null' : '[]', 200,
              headers: {'content-type': 'application/json'}, request: r)),
          authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), pkceAsyncStorage: Mem(), detectSessionInUri: false));
    });

    Future<DeepLinks> show(WidgetTester t, AppRole role, {Uri? coldStart}) async {
      t.view.physicalSize = const Size(412, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      auth.me_ = u(role);
      final links = DeepLinks(stream: const Stream.empty(), initial: () async => coldStart);
      await links.start();
      await t.pumpWidget(MultiRepositoryProvider(
        providers: [
          RepositoryProvider<AuthRepository>.value(value: auth),
          RepositoryProvider(create: (_) => LeadRepository(auth)),
          RepositoryProvider(create: (_) => DashboardRepository()),
          RepositoryProvider(create: (_) => NotificationRepository()),
          RepositoryProvider(create: (_) => SettingsRepository(auth)),
          RepositoryProvider(create: (_) => RecordingsRepository()),
          RepositoryProvider.value(value: ThemeController(ThemeMode.dark)),
        ],
        child: BlocProvider(
          create: (_) => SessionCubit(auth),
          child: MaterialApp(theme: AppTheme.dark(), home: HomeShell(user: auth.me_, links: links)),
        ),
      ));
      await t.pumpAndSettle();
      return links;
    }

    testWidgets('a cold-start lead link opens that lead; the server decides access', (t) async {
      await show(t, AppRole.owner, coldStart: Uri.parse('https://app.brandvaro.com/leads/$id'));
      expect(find.byType(LeadDetailPage), findsOneWidget);
      expect((t.widget(find.byType(LeadDetailPage)) as LeadDetailPage).leadId, id);
      expect(find.textContaining('not available to you'), findsOneWidget);
      // An access answer, not a network one: no cloud icon, no Retry.
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off), findsNothing);
      expect(find.text('Retry'), findsNothing);
      expect(find.text('Go back'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.byType(LeadDetailPage), findsNothing, reason: 'Back returns to the app, not out of it');
    });

    testWidgets('a link while the app is open switches to that page', (t) async {
      final links = await show(t, AppRole.telecaller);
      links.pending.value = const PageLink(LinkPage.notifications);
      await t.pumpAndSettle();
      expect(find.byType(NotificationsPage), findsOneWidget);
      links.pending.value = const PageLink(LinkPage.calendar);
      await t.pumpAndSettle();
      expect(find.byType(CalendarPage), findsOneWidget);
    });

    testWidgets('a page the role does not have is not opened', (t) async {
      final links = await show(t, AppRole.viewer);
      links.pending.value = const PageLink(LinkPage.calendar);
      await t.pumpAndSettle();
      expect(find.byType(CalendarPage), findsNothing);
      expect(find.textContaining('your role does not have'), findsOneWidget);
    });
  });
}
