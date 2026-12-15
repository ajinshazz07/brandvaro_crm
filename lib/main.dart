import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/api.dart';
import 'core/app_version/version_gate.dart';
import 'core/config/supabase_config.dart';
import 'core/deep_links.dart';
import 'core/i18n/app_language.dart';
import 'core/storage/secure_session_storage.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'core/utils/api_log_client.dart';
import 'features/auth/login_page.dart';
import 'features/auth/session_cubit.dart';
import 'features/home/home_shell.dart';
import 'repositories/auth_repository.dart';
import 'repositories/dashboard_repository.dart';
import 'repositories/notification_repository.dart';
import 'repositories/lead_repository.dart';
import 'repositories/settings_repository.dart';
import 'repositories/recordings_repository.dart';
import 'features/recordings/upload/attach_recording_sheet.dart';
import 'features/recordings/upload/phone_audio.dart';
import 'features/recordings/upload/upload_availability.dart';
import 'features/recordings/upload/upload_queue.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final problem = await _startSupabase();
  if (problem != null) {
    runApp(StartupErrorApp(message: problem));
    return;
  }

  await AppLanguage.loadDevice();
  // Catch the link that opened the app before anything else runs.
  final links = DeepLinks();
  await links.start();
  runApp(buildApp(AuthRepository(), await ThemeController.load(), links: links));
}

/// Everything the app needs, in one tree. Tests start the app through this.
Widget buildApp(AuthRepository auth, ThemeController theme, {DeepLinks? links, VersionCheck? versionCheck}) =>
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(
            value: versionCheck ?? VersionCheck(baseUrl: SupabaseConfig.url, apiKey: SupabaseConfig.publishableKey)),
        RepositoryProvider.value(value: links ?? DeepLinks.none()),
        RepositoryProvider.value(value: auth),
        RepositoryProvider(create: (_) => LeadRepository(auth)),
        RepositoryProvider(create: (_) => DashboardRepository()),
        RepositoryProvider(create: (_) => NotificationRepository()),
        RepositoryProvider(create: (_) => SettingsRepository(auth)),
        RepositoryProvider(create: (_) => RecordingsRepository()),
        RepositoryProvider(create: (_) => _phoneUploads()),
        RepositoryProvider.value(value: theme),
      ],
      child: BlocProvider(
        create: (_) => SessionCubit(auth)..start(),
        child: const App(),
      ),
    );

PhoneUploads _phoneUploads() {
  final availability = UploadAvailability(baseUrl: SupabaseConfig.url, apiKey: SupabaseConfig.publishableKey);
  return PhoneUploads(
    queue: RecordingUploadQueue(
      HttpRecordingUploader(baseUrl: SupabaseConfig.url, apiKey: SupabaseConfig.publishableKey),
      userId: () => db.auth.currentUser?.id,
      token: () => db.auth.currentSession?.accessToken,
    ),
    finder: RecordingFinder(),
    available: availability.available,
  );
}

/// Initialises Supabase once. Returns a message when the app cannot start.
Future<String?> _startSupabase() async {
  final problem = SupabaseConfig.problem();
  if (problem != null) return problem;
  try {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
      authOptions: FlutterAuthClientOptions(
        localStorage: SecureSessionStorage.forProject(SupabaseConfig.url),
        pkceAsyncStorage: const SecurePkceStorage(),
      ),
      // Console logging of every API call, in debug builds only.
      httpClient: kDebugMode ? ApiLogClient() : null,
    );
    return null;
  } catch (e) {
    debugPrint('Supabase failed to start: ${e.runtimeType}');
    return 'The app could not start. Please close and open it again.';
  }
}

class StartupErrorApp extends StatelessWidget {
  final String message;
  const StartupErrorApp({super.key, required this.message});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: Padding(padding: const EdgeInsets.all(24), child: Text(message, textAlign: TextAlign.center)),
          ),
        ),
      );
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: AppLanguage.code,
      builder: (context, lang, _) => ValueListenableBuilder(
      valueListenable: context.read<ThemeController>().mode,
      builder: (context, mode, _) => MaterialApp(
        themeMode: mode,
        // Arabic turns the layout right-to-left; Flutter's own buttons and
        // date pickers follow the chosen language.
        locale: Locale(lang),
        supportedLocales: [for (final o in AppLanguage.options) Locale(o.code)],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        title: 'Brandvaro',
        debugShowCheckedModeBanner: false,
        // Above everything (sign-in too): an app older than the CRM's minimum is blocked.
        builder: (context, child) => VersionGate(
          check: context.read<VersionCheck>().check,
          open: (url) => launchUrl(url, mode: LaunchMode.externalApplication),
          child: child ?? const SizedBox.shrink(),
        ),
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: BlocBuilder<SessionCubit, SessionState>(
          builder: (context, state) => switch (state) {
            SessionChecking() => const Scaffold(body: Center(child: CircularProgressIndicator())),
            SignedOut() => const LoginPage(),
            SignedIn(:final user) => UploadPump(
                queue: context.read<PhoneUploads>().queue,
                child: HomeShell(user: user, links: context.read<DeepLinks>()),
              ),
            NoRole() => const _Message(
                text: 'Your account has no role yet.\nAsk your manager or Brandvaro support to set it up.',
              ),
            SessionError(:final message) => _Message(text: message, showRetry: true),
          },
        ),
      ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  final bool showRetry;
  const _Message({required this.text, this.showRetry = false});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SessionCubit>();
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (showRetry) FilledButton(onPressed: cubit.retry, child: const Text('Retry')),
            TextButton(onPressed: cubit.signOut, child: const Text('Sign out')),
          ]),
        ),
      ),
    );
  }
}
