import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config.dart';
import 'features/auth/login_page.dart';
import 'features/auth/session_cubit.dart';
import 'features/home/home_shell.dart';
import 'repositories/auth_repository.dart';
import 'repositories/lead_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: Config.supabaseUrl, anonKey: Config.supabaseAnonKey);

  runApp(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider(create: (_) => AuthRepository()),
        RepositoryProvider(create: (_) => LeadRepository()),
      ],
      child: BlocProvider(
        create: (context) => SessionCubit(context.read<AuthRepository>())..start(),
        child: const App(),
      ),
    ),
  );
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Auto Lead Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF1E40AF), useMaterial3: true),
      home: BlocBuilder<SessionCubit, SessionState>(
        builder: (context, state) => switch (state) {
          SessionChecking() => const Scaffold(body: Center(child: CircularProgressIndicator())),
          SignedOut() => const LoginPage(),
          SignedIn(:final user) => HomeShell(user: user),
          NoRole() => const _Message(
              text: 'Your account has no role yet.\nAsk your manager or Brandvaro support to set it up.',
            ),
          SessionError(:final message) => _Message(text: message, showRetry: true),
        },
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
