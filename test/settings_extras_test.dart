import 'package:auto_lead_pro/core/i18n/app_language.dart';
import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/core/theme/theme_controller.dart';
import 'package:auto_lead_pro/features/settings/availability_cubit.dart';
import 'package:auto_lead_pro/features/settings/device_health.dart';
import 'package:auto_lead_pro/features/settings/settings_page.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/settings.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppUser user(AppRole r, {String id = 'me'}) => AppUser(id: id, email: 'a@b.c', name: 'Sample Person', roles: [RoleRow(r, 'c', 'b')]);

class Auth extends AuthRepository {
  @override
  AppUser get me => user(AppRole.owner);
}

class FakeSettings extends SettingsRepository {
  FakeSettings() : super(Auth());
  @override
  Future<NotificationPrefs> loadPrefs() async => const NotificationPrefs();
  @override
  Future<Availability> myAvailability() async => const Availability(status: 'online');
}

PackageInfo info() => PackageInfo(appName: 'Brandvaro', packageName: 'com.brandvaro.app', version: '1.0.0', buildNumber: '7');

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.set('en');
  });

  group('language', () {
    test('the same six languages as the web, English for unknown codes', () {
      expect(AppLanguage.options.map((o) => o.code), ['en', 'ml', 'ar', 'sw', 'hi', 'ta']);
      expect(AppLanguage.normalize('fr'), 'en');
      expect(AppLanguage.normalize(null), 'en');
    });

    test('uses the web translations and keeps English where there is none', () async {
      await AppLanguage.set('ar');
      expect(tr('Settings'), isNot('Settings'));
      expect(tr('Some text the web never translated'), 'Some text the web never translated');
      expect(AppLanguage.isRtl, isTrue);
      await AppLanguage.set('ml');
      expect(tr('Dashboard'), 'ഡാഷ്ബോർഡ്');
      expect(AppLanguage.isRtl, isFalse);
    });

    test('kept on the phone for each person, as the web keeps it in the browser', () async {
      await AppLanguage.set('ar', userId: 'a');
      await AppLanguage.set('ml', userId: 'b');
      await AppLanguage.loadFor('a');
      expect(AppLanguage.code.value, 'ar');
      await AppLanguage.loadFor('nobody-yet'); // no choice of their own: keep the current one
      expect(AppLanguage.code.value, 'ar');
      await AppLanguage.loadDevice();
      expect(AppLanguage.code.value, 'ml', reason: 'the last choice on this phone');
    });

    testWidgets('Arabic turns the layout right-to-left', (t) async {
      await t.runAsync(() => AppLanguage.set('ar'));
      late TextDirection dir;
      await t.pumpWidget(MaterialApp(
        locale: Locale(AppLanguage.code.value),
        supportedLocales: [for (final o in AppLanguage.options) Locale(o.code)],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(builder: (c) {
          dir = Directionality.of(c);
          return const SizedBox();
        }),
      ));
      expect(dir, TextDirection.rtl);
    });
  });

  group('device health', () {
    test('reports calls, WhatsApp and the installed version', () async {
      final h = await DeviceHealthChecker(probe: (u) async => u.scheme == 'tel', info: () async => info()).check();
      expect(h.calls, isTrue);
      expect(h.whatsApp, isFalse);
      expect(h.version, '1.0.0 (build 7)');
    });

    test('a failed check is "unknown", never "missing"', () async {
      final h = await DeviceHealthChecker(probe: (_) async => throw Exception('no plugin'), info: () async => throw Exception()).check();
      expect(h.calls, isNull);
      expect(h.whatsApp, isNull);
      expect(h.version, 'Unknown');
    });
  });

  testWidgets('settings shows the phone checks and changes the language', (t) async {
    t.view.physicalSize = const Size(412, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final r = FakeSettings();
    await t.pumpWidget(MultiRepositoryProvider(
      providers: [RepositoryProvider<SettingsRepository>.value(value: r)],
      child: BlocProvider(
        create: (_) => AvailabilityCubit(r)..load(),
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: SettingsPage(
            user: user(AppRole.owner),
            theme: ThemeController(ThemeMode.system),
            onSignOut: () {},
            device: DeviceHealthChecker(probe: (u) async => u.scheme == 'tel', info: () async => info()),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();

    expect(find.text('Ready. Call opens the phone app.'), findsOneWidget);
    expect(find.textContaining('Not installed'), findsOneWidget);
    expect(find.text('1.0.0 (build 7)'), findsOneWidget);
    expect(find.textContaining('Not used yet'), findsOneWidget);

    await t.tap(find.text('Language').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Malayalam / മലയാളം'));
    await t.pump(); // the dialog closes; the choice is saved
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(AppLanguage.code.value, 'ml');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('bv_app_language:me'), 'ml');
  });
}
