import '../recordings/upload/recording_uploads_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_controller.dart';
import '../../models/app_user.dart';
import '../../models/settings.dart';
import '../../repositories/settings_repository.dart';
import 'availability_cubit.dart';
import 'availability_widgets.dart';
import 'device_health.dart';
import '../../core/i18n/app_language.dart';

class SettingsPage extends StatefulWidget {
  final AppUser user;
  final ThemeController theme;
  final VoidCallback onSignOut;
  final String title;

  /// Shown above the profile (the More tab puts its links here).
  final List<Widget> top;

  /// Checks what this phone can do; tests pass a fake.
  final DeviceHealthChecker? device;
  const SettingsPage({
    super.key,
    required this.user,
    required this.theme,
    required this.onSignOut,
    this.title = 'Settings',
    this.top = const [],
    this.device,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> with WidgetsBindingObserver {
  NotificationPrefs? _prefs;
  DeviceHealth? _health;
  late final _checker = widget.device ?? DeviceHealthChecker();
  String? _prefsError;
  bool _saving = false;

  SettingsRepository get _repo => context.read<SettingsRepository>();

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    _checkDevice();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Checked again on return, e.g. after installing WhatsApp.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkDevice();
  }

  Future<void> _checkDevice() async {
    final h = await _checker.check();
    if (mounted) setState(() => _health = h);
  }

  Future<void> _chooseLanguage() async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(tr('Language')),
        children: [
          for (final o in AppLanguage.options)
            ListTile(
              leading: Icon(o.code == AppLanguage.code.value ? Icons.radio_button_checked : Icons.radio_button_unchecked),
              title: Text(o.display),
              subtitle: o.beta ? const Text('Partly translated') : null,
              onTap: () => Navigator.pop(c, o.code),
            ),
        ],
      ),
    );
    if (chosen != null) await AppLanguage.set(chosen, userId: widget.user.id);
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
    final waiting = await waitingUploads(context);
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Sign out?'),
        content: Text([
          'You will need your email and password to sign in again on this phone.',
          if (waiting == 1) "1 call recording hasn't uploaded yet. Signing out deletes it.",
          if (waiting > 1) "$waiting call recordings haven't uploaded yet. Signing out deletes them.",
        ].join('\n\n')),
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
      appBar: AppBar(title: Text(tr(widget.title))),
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
            head('Language'),
            ListTile(
              leading: const Icon(Icons.translate),
              title: Text(tr('Language')),
              subtitle: Text('${AppLanguage.current.display}\n'
                  'Same languages as the web app. Text without a translation stays in English.'),
              isThreeLine: true,
              trailing: const Icon(Icons.chevron_right),
              onTap: _chooseLanguage,
            ),
            head('This phone'),
            ..._deviceRows(_health),
            const Divider(),
            ListTile(
                leading: Icon(Icons.logout, color: k.dangerText), title: Text('Sign out', style: TextStyle(color: k.dangerText)), onTap: _signOut),
          ]),
        ),
      ),
    );
  }

  List<Widget> _deviceRows(DeviceHealth? h) {
    final k = context.colors;
    Widget row(IconData icon, String title, bool? ok, String good, String bad) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(h == null ? 'Checking…' : (ok == null ? 'Could not check' : (ok ? good : bad))),
          trailing: h == null || ok == null
              ? null
              : Icon(ok ? Icons.check_circle : Icons.error_outline, color: ok ? k.success : k.warningText),
        );
    return [
      row(Icons.call, 'Phone calls', h?.calls, 'Ready. Call opens the phone app.',
          'No phone app found. Calls cannot be started from this device.'),
      row(Icons.chat, 'WhatsApp', h?.whatsApp, 'Installed.', 'Not installed. WhatsApp buttons open WhatsApp on the web instead.'),
      const ListTile(
        leading: Icon(Icons.notifications_off_outlined),
        title: Text('Phone notifications'),
        subtitle: Text('Not used yet. They come in a later update; until then, alerts follow your web app settings.'),
      ),
      ListTile(leading: const Icon(Icons.info_outline), title: const Text('App version'), subtitle: Text(h?.version ?? 'Checking…')),
    ];
  }
}
