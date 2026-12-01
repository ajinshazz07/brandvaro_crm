import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/config/supabase_config.dart';
import '../../models/app_user.dart';
import '../auth/session_cubit.dart';

class SettingsPage extends StatelessWidget {
  final AppUser user;
  const SettingsPage({super.key, required this.user});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: ListView(children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text(user.name.isEmpty ? user.email : user.name),
            subtitle: Text('${user.email}\n${user.topRole.label}'),
            isThreeLine: true,
          ),
          const Divider(),
          const ListTile(
            leading: Icon(Icons.notifications_outlined),
            title: Text('Notifications'),
            subtitle: Text('Coming in the next release'),
          ),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('App version'),
            subtitle: Text(SupabaseConfig.appVersion),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: () => context.read<SessionCubit>().signOut(),
          ),
        ]),
      );
}
