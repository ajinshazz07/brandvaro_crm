import 'package:auto_lead_pro/core/theme/theme_controller.dart';
import 'package:auto_lead_pro/features/auth/login_page.dart';
import 'package:auto_lead_pro/main.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class Mem extends GotrueAsyncStorage {
  const Mem();
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> setItem({required String key, required String value}) async {}
  @override
  Future<void> removeItem({required String key}) async {}
}

/// Starts the real widget tree of main(): catches wiring errors that
/// screen-by-screen tests cannot see.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
  });
  setUpAll(() => Supabase.initialize(
      url: 'https://x.supabase.co', publishableKey: 'k',
      httpClient: MockClient((r) async => http.Response('[]', 200, request: r)),
      authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), pkceAsyncStorage: Mem(), detectSessionInUri: false)));

  for (final mode in ThemeMode.values) {
    testWidgets('signed out, ${mode.name} theme: the sign-in screen opens', (t) async {
      await t.pumpWidget(buildApp(AuthRepository(), ThemeController(mode)));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.byType(LoginPage), findsOneWidget);
    });
  }

  testWidgets('a theme change applies at once', (t) async {
    final theme = ThemeController(ThemeMode.light);
    await t.pumpWidget(buildApp(AuthRepository(), theme));
    await t.pumpAndSettle();
    expect(Theme.of(t.element(find.byType(LoginPage))).brightness, Brightness.light);
    await theme.set(ThemeMode.dark);
    await t.pumpAndSettle();
    expect(Theme.of(t.element(find.byType(LoginPage))).brightness, Brightness.dark);
  });
}
