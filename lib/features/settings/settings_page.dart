import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api.dart';
import '../../core/config/supabase_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_controller.dart';
import '../../models/app_user.dart';
import '../../models/settings.dart';
import '../../repositories/settings_repository.dart';
import 'availability_cubit.dart';
import 'availability_widgets.dart';

class SettingsPage extends StatefulWidget {
  final AppUser user;
  final ThemeController theme;
  final VoidCallback onSignOut;
  final String title;

  /// Shown above the profile (the More tab puts its links here).
  final List<Widget> top;
  const SettingsPage({
    super.key,
    required this.user,
    required this.theme,
    required this.onSignOut,
    this.title = 'Settings',
    this.top = const [],
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  NotificationPrefs? _prefs;
  String? _prefsError;
  bool _saving = false;

  SettingsRepository get _repo => context.read<SettingsRepository>();

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    setState(() => _prefsError = null);
    try {
      final p = await _repo.loadPrefs();
      if (mounted) setState(() => _prefs = p);
    } on AppException catch (e) {
      if (mounted) setState(() => _prefsError = e.message);
    }
  }

  Future<void> _save(NotificationPrefs next) async {
    final before = _prefs;
    setState(() {
      _prefs = next;
      _saving = true;
    });
    try {
      await _repo.savePrefs(next);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _prefs = before); // switch back
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _signOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('You will need your email and password to sign in again on this phone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (ok == true) widget.onSignOut();
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final k = context.colors;
    Widget head(String s) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
        child: Semantics(
            header: true,
            child: Text(s.toUpperCase(), style: TextStyle(color: k.muted, fontSize: 12, letterSpacing: 1.6, fontWeight: FontWeight.w600))));
    final p = _prefs;
    Widget alert(String title, String sub, bool v, NotificationPrefs Function(bool) next) =>
        SwitchListTile(title: Text(title), subtitle: Text(sub), value: v, onChanged: p == null || _saving ? null : (x) => _save(next(x)));

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
            ...widget.top,
            ListTile(
              leading: CircleAvatar(backgroundColor: k.gold, child: const Icon(Icons.person, color: AppColors.onGold)),
              title: Text(u.name.isEmpty ? u.email : u.name),
              subtitle: Text('${u.email}\n${u.topRole.label}'),
              isThreeLine: true,
            ),
            if (u.canSetAvailability) ...[
              head('Availability'),
              BlocBuilder<AvailabilityCubit, AvailabilityState>(builder: (context, s) {
                final a = s.data;
                if (a == null) {
                  return ListTile(
                    title: const Text('Online status'),
                    subtitle: Text(s.error ?? 'Loading…'),
                    trailing: s.error == null ? null : TextButton(onPressed: context.read<AvailabilityCubit>().load, child: const Text('Retry')),
                  );
                }
                final on = a.isOnline(DateTime.now());
                return SwitchListTile(
                  title: const Text('Online status'),
                  subtitle: Text('${availabilityText(a, DateTime.now())}\n'
                      '${on ? 'You can receive new leads.' : 'No new leads are assigned to you. Follow-up reminders continue.'}'),
                  isThreeLine: true,
                  value: on,
                  onChanged: s.busy ? null : (v) => toggleAvailability(context, v),
                );
              }),
            ],
            head('Appearance'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ValueListenableBuilder(
                valueListenable: widget.theme.mode,
                builder: (_, mode, __) => Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final (m, label) in [(ThemeMode.system, 'Phone setting'), (ThemeMode.light, 'Light'), (ThemeMode.dark, 'Dark')])
                    ChoiceChip(label: Text(label), selected: mode == m, onSelected: (_) => widget.theme.set(m)),
                ]),
              ),
            ),
            head('Alerts'),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Shared with the web app. Phone notifications from this app come in a later release.'),
            ),
            if (p == null)
              ListTile(
                title: Text(_prefsError ?? 'Loading…'),
                trailing: _prefsError == null ? null : TextButton(onPressed: _loadPrefs, child: const Text('Retry')),
              )
            else ...[
              alert('New lead assigned', 'When a lead is assigned to you.', p.newLead, (v) => p.copy(newLead: v)),
              alert('Follow-up due', 'When a scheduled follow-up is due now.', p.followup, (v) => p.copy(followup: v)),
              alert('Missed follow-up', 'When a follow-up is overdue.', p.missed, (v) => p.copy(missed: v)),
              alert('Reassigned lead', 'When a lead is moved to you.', p.reassign, (v) => p.copy(reassign: v)),
              if (!u.isFieldStaff) alert('Owner summary', 'Daily summary for owners and managers.', p.ownerSummary, (v) => p.copy(ownerSummary: v)),
              ListTile(
                title: const Text('Delivery channel'),
                subtitle: const Text('WhatsApp needs an active integration.'),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final (c, label) in [('push', 'Push only'), ('whatsapp', 'WhatsApp only'), ('both', 'Push + WhatsApp')])
                    ChoiceChip(label: Text(label), selected: p.channel == c, onSelected: _saving ? null : (_) => _save(p.copy(channel: c))),
                ]),
              ),
            ],
            head('About'),
            const ListTile(title: Text('Language'), subtitle: Text('English. More languages come later.')),
            const ListTile(title: Text('App version'), subtitle: Text(SupabaseConfig.appVersion)),
            const Divider(),
            ListTile(
                leading: Icon(Icons.logout, color: k.dangerText), title: Text('Sign out', style: TextStyle(color: k.dangerText)), onTap: _signOut),
          ]),
        ),
      ),
    );
  }
}
