import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/load_state.dart';
import '../../core/widgets.dart';
import '../../models/app_user.dart';
import '../../repositories/lead_repository.dart';
import '../leads/lead_list_page.dart';
import '../settings/availability_widgets.dart';
import 'workboard_cubit.dart';
import '../../core/i18n/app_language.dart';

/// A tile = a metric name on the server + a label.
/// Tapping a tile opens the list for the SAME metric, so numbers always match.
class Tile {
  final String metric;
  final String label;
  final IconData icon;
  const Tile(this.metric, this.label, this.icon);
}

List<Tile> tilesFor(AppUser u) {
  if (u.isTelecaller) {
    return const [
      Tile('new_today', 'New today', Icons.fiber_new),
      Tile('my_pending', 'Pending', Icons.hourglass_bottom),
      Tile('my_today_followups', "Today's follow-ups", Icons.event),
      Tile('my_overdue', 'Overdue follow-ups', Icons.warning_amber),
      Tile('my_open', 'My active leads', Icons.person),
      Tile('my_sales_month', 'My sales this month', Icons.emoji_events),
    ];
  }
  if (u.isHeadTelecaller) {
    return const [
      Tile('queue', 'Shared queue', Icons.inbox),
      Tile('htc_to_assign', 'Waiting to assign', Icons.person_add),
      Tile('my_open', 'Claimed by me', Icons.person),
      Tile('my_today_followups', "Today's follow-ups", Icons.event),
      Tile('my_overdue', 'Overdue follow-ups', Icons.warning_amber),
      Tile('hot_pending', 'Hot pending', Icons.local_fire_department),
      Tile('sales_month', 'Sales this month', Icons.emoji_events),
    ];
  }
  return const [
    Tile('new_today', 'New today', Icons.fiber_new),
    Tile('uncontacted', 'Not contacted', Icons.phone_missed),
    Tile('hot', 'Hot leads', Icons.local_fire_department),
    Tile('overdue', 'Overdue follow-ups', Icons.warning_amber),
    Tile('unassigned', 'Unassigned', Icons.person_off),
    Tile('needs_routing', 'Needs routing', Icons.alt_route),
    Tile('bookings_month', 'Bookings this month', Icons.bookmark),
    Tile('sales_month', 'Sales this month', Icons.emoji_events),
  ];
}

class WorkboardPage extends StatelessWidget {
  final AppUser user;
  const WorkboardPage({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final tiles = tilesFor(user);
    // The big "Pick" button counts the pool (telecaller) or queue (head TC).
    final pickMetric = user.isTelecaller ? 'pool' : (user.isHeadTelecaller ? 'queue' : null);
    final metrics = [...tiles.map((t) => t.metric), if (pickMetric != null) pickMetric];

    return BlocProvider(
      create: (_) => WorkboardCubit(() => context.read<LeadRepository>().counts(metrics))..refresh(),
      child: _PollWhileVisible(child: Builder(builder: (context) {
        final cubit = context.read<WorkboardCubit>();

        Future<void> open(String metric, String title) async {
          await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => LeadListPage(metric: metric, title: title, user: user, standalone: true),
          ));
          cubit.refresh(silent: true);
        }

        return Scaffold(
          appBar: AppBar(
            title: Text('Hi, ${user.name.split(' ').first}'),
            actions: [if (user.canSetAvailability) const AvailabilityChip(), const SizedBox(width: 8)],
          ),
          body: BlocBuilder<WorkboardCubit, LoadState<Map<String, int>>>(
            builder: (context, state) => AsyncBody(
              state: state,
              onRetry: cubit.refresh,
              builder: (counts) => RefreshIndicator(
                onRefresh: () => cubit.refresh(silent: true),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (pickMetric != null) ...[
                      FilledButton.icon(
                        style: FilledButton.styleFrom(padding: const EdgeInsets.all(20)),
                        icon: const Icon(Icons.touch_app),
                        label: Text(
                          user.isTelecaller
                              ? 'Pick Leads Now (${counts[pickMetric] ?? 0})'
                              : 'Open Shared Queue (${counts[pickMetric] ?? 0})',
                          style: const TextStyle(fontSize: 18),
                        ),
                        onPressed: () => open(pickMetric, user.isTelecaller ? 'Pick a lead' : 'Shared queue'),
                      ),
                      const SizedBox(height: 16),
                    ],
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 1.5,
                      children: [
                        for (final t in tiles)
                          _TileCard(tile: t, count: counts[t.metric] ?? 0, onTap: () => open(t.metric, tr(t.label))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Monthly tiles count by the event date. Others show what is open right now.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      })),
    );
  }
}

class _TileCard extends StatelessWidget {
  final Tile tile;
  final int count;
  final VoidCallback onTap;
  const _TileCard({required this.tile, required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(tile.icon, color: Theme.of(context).colorScheme.primary),
                Text('$count', style: Theme.of(context).textTheme.headlineMedium),
                Text(tr(tile.label), maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ),
      );
}

/// Refreshes only while this tab is shown and the app is in the foreground.
class _PollWhileVisible extends StatefulWidget {
  final Widget child;
  const _PollWhileVisible({required this.child});

  @override
  State<_PollWhileVisible> createState() => _PollWhileVisibleState();
}

class _PollWhileVisibleState extends State<_PollWhileVisible> with WidgetsBindingObserver {
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _update();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  // HomeShell turns tickers off for hidden tabs.
  void _update() => context.read<WorkboardCubit>().setActive(_foreground && TickerMode.valuesOf(context).enabled);

  @override
  Widget build(BuildContext context) => widget.child;
}
