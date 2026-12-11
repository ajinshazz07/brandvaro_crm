import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../repositories/auth_repository.dart';
import 'forgot_password_cubit.dart';

/// Asks for the work email and sends a link to set a new password on the web
/// reset page. Opened from "Forgot password?" on the login screen.
class ForgotPasswordPage extends StatelessWidget {
  final String initialEmail;
  const ForgotPasswordPage({super.key, this.initialEmail = ''});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => ForgotPasswordCubit(context.read<AuthRepository>()),
      child: _ForgotPasswordView(initialEmail: initialEmail),
    );
  }
}

class _ForgotPasswordView extends StatefulWidget {
  final String initialEmail;
  const _ForgotPasswordView({required this.initialEmail});

  @override
  State<_ForgotPasswordView> createState() => _ForgotPasswordViewState();
}

class _ForgotPasswordViewState extends State<_ForgotPasswordView> {
  late final _email = TextEditingController(text: widget.initialEmail.trim());

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _send() {
    FocusScope.of(context).unfocus();
    context.read<ForgotPasswordCubit>().send(_email.text);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(leading: const BackButton(), title: const Text('Forgot password')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: BlocConsumer<ForgotPasswordCubit, ForgotPasswordState>(
                listenWhen: (a, b) => a.step != ResetStep.sent && b.step == ResetStep.sent,
                listener: (context, s) => SemanticsService.sendAnnouncement(
                    View.of(context), 'Check your email for the reset link.', Directionality.of(context)),
                builder: (context, s) => s.step == ResetStep.sent ? _sent(context, s, text) : _form(context, s, text),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _form(BuildContext context, ForgotPasswordState s, TextTheme text) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text('Reset your password', style: text.headlineSmall)),
        const SizedBox(height: 8),
        Text("Enter your work email and we'll send you a link to set a new password.", style: text.bodyMedium),
        const SizedBox(height: 24),
        TextField(
          controller: _email,
          enabled: !s.busy,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.send,
          decoration: InputDecoration(labelText: 'Email', border: const OutlineInputBorder(), errorText: s.error),
          onSubmitted: (_) => _send(),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: s.busy || s.resendIn > 0 ? null : _send,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: s.busy
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: 'Sending link'))
                : Text(s.resendIn > 0 ? 'Send link (${s.resendIn}s)' : 'Send link'),
          ),
        ),
        const SizedBox(height: 8),
        TextButton(onPressed: s.busy ? null : () => Navigator.of(context).pop(), child: const Text('Back to sign in')),
      ],
    );
  }

  Widget _sent(BuildContext context, ForgotPasswordState s, TextTheme text) {
    final cubit = context.read<ForgotPasswordCubit>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(Icons.mark_email_read_outlined, size: 56, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 16),
        Semantics(header: true, child: Text('Check your email', textAlign: TextAlign.center, style: text.headlineSmall)),
        const SizedBox(height: 12),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'If '),
            TextSpan(text: s.sentTo, style: const TextStyle(fontWeight: FontWeight.bold)),
            const TextSpan(
                text: " has a Brandvaro account, we've sent a link to reset your password. "
                    'Open it on this phone or a computer.'),
          ]),
          textAlign: TextAlign.center,
          style: text.bodyMedium,
        ),
        const SizedBox(height: 8),
        Text("Not there? Check spam. The link works once and expires after a while.",
            textAlign: TextAlign.center, style: text.bodySmall),
        if (s.error != null) ...[
          const SizedBox(height: 12),
          Text(s.error!, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Padding(padding: EdgeInsets.all(12), child: Text('Back to sign in')),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: s.busy || s.resendIn > 0 ? null : () => cubit.send(s.sentTo ?? _email.text),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(s.busy ? 'Sending…' : s.resendIn > 0 ? 'Resend link in ${s.resendIn}s' : 'Resend link'),
          ),
        ),
        TextButton(onPressed: s.busy ? null : cubit.changeEmail, child: const Text('Use a different email')),
      ],
    );
  }
}
