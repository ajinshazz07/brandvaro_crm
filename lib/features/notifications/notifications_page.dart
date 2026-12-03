import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../core/load_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets.dart';
import '../../models/app_notification.dart';
import '../../models/app_user.dart';
import '../../repositories/notification_repository.dart';
import '../lead_detail/lead_detail_page.dart';
import 'notifications_cubit.dart';

/// Bell with the unread number; opens the inbox.
class NotificationBell extends StatelessWidget {
  final AppUser user;
  const NotificationBell({super.key, required this.user});

  @override
  Widget build(BuildContext context) => BlocBuilder<UnreadCubit, int?>(
        builder: (context, n) {
          final label = n == null ? 'Notifications' : (n == 0 ? 'Notifications, none unread' : 'Notifications, $n unread');
          return IconButton(
            tooltip: label,
            onPressed: () async {
              final unread = context.read<UnreadCubit>();
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => NotificationsPage(user: user)));
              unread.retry();
            },
            icon: Badge(
              isLabelVisible: (n ?? 0) > 0,
              label: Text(n != null && n > 99 ? '99+' : '$n'),
              backgroundColor: context.colors.danger,
              child: Icon(n != null && n > 0 ? Icons.notifications_active_outlined : Icons.notifications_none),
            ),
          );
        },
      );
}

class NotificationsPage extends StatelessWidget {
  final AppUser user;
  final VoidCallback? onRead;
  const NotificationsPage({super.key, required this.user, this.onRead});

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (_) => NotificationsCubit(context.read<NotificationRepository>(), user, onRead: onRead)..load(),
        child: NotificationsView(user: user),
      );
}

class NotificationsView extends StatelessWidget {
  final AppUser user;
  const NotificationsView({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<NotificationsCubit>();
    return BlocBuilder<NotificationsCubit, NotificationsState>(
      builder: (context, s) => Scaffold(
        appBar: AppBar(title: const Text('Notifications'), actions: [
          Builder(builder: (context) {
            final onTap = s.unreadIds.isEmpty || s.busy
                ? null
                : () async {
                    final error = await cubit.markAllRead();
                    if (error != null && context.mounted) showSnack(context, error);
                  };
            // Narrow phone or large text: icon only, the label becomes its tooltip.
            final roomy = MediaQuery.sizeOf(context).width >= 360 && MediaQuery.textScalerOf(context).scale(14) <= 18;
            return roomy
                ? TextButton.icon(onPressed: onTap, icon: const Icon(Icons.done_all, size: 20), label: const Text('Mark all read'))
                : IconButton(tooltip: 'Mark all read', onPressed: onTap, icon: const Icon(Icons.done_all));
          }),
          const SizedBox(width: 4),
        ]),
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _filters(context, s),
          Expanded(
            child: AsyncBody<List<AppNotification>>(
              state: s.items,
              onRetry: cubit.load,
              builder: (_) {
                final rows = s.shown;
                return RefreshIndicator(
                  onRefresh: () => cubit.load(silent: true),
                  child: rows.isEmpty
                      ? ListView(children: [
                          const SizedBox(height: 120),
                          EmptyView(s.group == null
                              ? 'No notifications in the last ${_range(s.days)}.'
                              : 'No ${s.group!.label.toLowerCase()} in the last ${_range(s.days)}.'),
                        ])
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          itemCount: rows.length,
                          separatorBuilder: (context, index) => const SizedBox(height: 8),
                          itemBuilder: (context, i) => Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 720),
                              child: NotificationTile(rows[i], onTap: () => _open(context, rows[i])),
                            ),
                          ),
                        ),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }

  static String _range(int days) => days == 1 ? '24 hours' : '$days days';

  Widget _filters(BuildContext context, NotificationsState s) {
    final cubit = context.read<NotificationsCubit>();
    final loaded = s.items is Loaded;
    Widget chip(NotificationGroup? g) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            label: Text('${g?.label ?? 'All'}${loaded ? ' (${s.countOf(g)})' : ''}'),
            selected: s.group == g,
            onSelected: (_) => cubit.setGroup(g),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 1, label: Text('24 hours')),
            ButtonSegment(value: 7, label: Text('7 days')),
            ButtonSegment(value: 30, label: Text('30 days')),
          ],
          selected: {s.days},
          onSelectionChanged: (v) => cubit.setDays(v.first),
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [chip(null), for (final g in NotificationGroup.values) chip(g)]),
      ),
      const SizedBox(height: 4),
    ]);
  }

  Future<void> _open(BuildContext context, AppNotification n) async {
    context.read<NotificationsCubit>().open(n);
    if (n.leadId == null) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => LeadDetailPage(leadId: n.leadId!, user: user)));
  }
}

class NotificationTile extends StatelessWidget {
  final AppNotification n;
  final VoidCallback onTap;
  const NotificationTile(this.n, {super.key, required this.onTap});

  static (IconData, Color, Color) look(BuildContext context, NotificationGroup g) {
    final k = context.colors;
    return switch (g) {
      NotificationGroup.newLead => (Icons.inbox_outlined, k.gold, k.goldText),
      NotificationGroup.followupDue => (Icons.checklist, k.success, k.successText),
      NotificationGroup.missed => (Icons.warning_amber_rounded, k.danger, k.dangerText),
      NotificationGroup.branch => (Icons.apartment, k.warning, k.warningText),
      NotificationGroup.system => (Icons.shield_outlined, k.muted, k.muted),
    };
  }

  @override
  Widget build(BuildContext context) {
    final k = context.colors;
    final (icon, tint, ink) = look(context, n.group);
    final when = DateFormat('d MMM, h:mm a').format(n.createdAt.toLocal());
    final t = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: '${n.unread ? 'Unread. ' : ''}${n.group.label}. ${n.title}. ${n.body}. $when',
      excludeSemantics: true,
      child: Material(
        color: k.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: n.unread ? k.gold.withValues(alpha: 0.5) : k.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: tint.withValues(alpha: 0.35)),
                ),
                child: Icon(icon, size: 20, color: ink),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Text(n.title.isEmpty ? n.group.label : n.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.titleSmall?.copyWith(fontWeight: n.unread ? FontWeight.w700 : FontWeight.w500)),
                    ),
                    if (n.unread)
                      Padding(
                        padding: const EdgeInsets.only(left: 8, top: 6),
                        child: Container(width: 8, height: 8, decoration: BoxDecoration(color: k.gold, shape: BoxShape.circle)),
                      ),
                  ]),
                  if (n.body.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(n.body, maxLines: 3, overflow: TextOverflow.ellipsis, style: t.bodyMedium?.copyWith(color: k.muted)),
                  ],
                  const SizedBox(height: 8),
                  Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (n.branchName != null)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.apartment, size: 14, color: k.muted),
                        const SizedBox(width: 4),
                        Flexible(child: Text(n.branchName!, style: t.bodySmall?.copyWith(color: k.muted))),
                      ]),
                    Text(when, style: t.bodySmall?.copyWith(color: k.muted)),
                    if (n.leadId != null) Text('Open lead ›', style: t.bodySmall?.copyWith(color: k.goldText, fontWeight: FontWeight.w600)),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
