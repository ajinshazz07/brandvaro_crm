import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/widgets.dart';
import '../../models/app_user.dart';
import '../../models/lead.dart';
import '../../repositories/lead_repository.dart';
import '../add_lead/add_lead_page.dart';
import '../lead_detail/lead_detail_page.dart';
import 'lead_list_cubit.dart';

class LeadListPage extends StatelessWidget {
  final String metric;
  final String? branchId;
  final String title;
  final AppUser user;
  final bool showAddButton;
  final bool standalone; // opened from a tile (has a back button)

  const LeadListPage({
    super.key,
    required this.metric,
    this.branchId,
    required this.title,
    required this.user,
    this.showAddButton = false,
    this.standalone = false,
  });

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (_) => LeadListCubit(context.read<LeadRepository>(), metric, branchId: branchId)..load(),
        child: _LeadListView(title: title, user: user, showAddButton: showAddButton),
      );
}

class _LeadListView extends StatefulWidget {
  final String title;
  final AppUser user;
  final bool showAddButton;
  const _LeadListView({required this.title, required this.user, required this.showAddButton});

  @override
  State<_LeadListView> createState() => _LeadListViewState();
}

class _LeadListViewState extends State<_LeadListView> {
  final _scroll = ScrollController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) {
        context.read<LeadListCubit>().loadMore();
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => context.read<LeadListCubit>().load(search: text));
  }

  Future<void> _open(Lead lead) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => LeadDetailPage(leadId: lead.id, user: widget.user),
    ));
    if (mounted) context.read<LeadListCubit>().load(silent: true);
  }

  Future<void> _add() async {
    final createdId = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const AddLeadPage()),
    );
    if (!mounted) return;
    context.read<LeadListCubit>().load(silent: true);
    if (createdId != null) {
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => LeadDetailPage(leadId: createdId, user: widget.user),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<LeadListCubit>();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: TextField(
              onChanged: _onSearch,
              decoration: const InputDecoration(
                hintText: 'Search name, phone or model',
                prefixIcon: Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
        ),
      ),
      floatingActionButton: widget.showAddButton
          ? FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add lead'))
          : null,
      body: BlocBuilder<LeadListCubit, LeadListState>(
        builder: (context, s) {
          if (s.loading) return const Center(child: CircularProgressIndicator());
          if (s.error != null) return ErrorView(message: s.error!, onRetry: () => cubit.load());
          if (s.items.isEmpty) return const EmptyView('No leads here right now.');
          return RefreshIndicator(
            onRefresh: () => cubit.load(silent: true),
            child: ListView.separated(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: s.items.length + 1,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                if (i == s.items.length) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                      child: s.loadingMore
                          ? const CircularProgressIndicator()
                          : Text('${s.items.length}${s.hasMore ? '+' : ''} leads',
                              style: const TextStyle(color: Colors.grey)),
                    ),
                  );
                }
                return LeadTile(lead: s.items[i], onTap: () => _open(s.items[i]));
              },
            ),
          );
        },
      ),
    );
  }
}

class LeadTile extends StatelessWidget {
  final Lead lead;
  final VoidCallback onTap;
  const LeadTile({super.key, required this.lead, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      if (lead.model != null) lead.model!,
      if (lead.branchName != null) lead.branchName!,
      if (lead.assigneeName != null) '→ ${lead.assigneeName}',
    ].join(' · ');

    return ListTile(
      onTap: onTap,
      title: Text(lead.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(subtitle.isEmpty ? lead.source : subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (lead.nextFollowup != null)
            Text(
              'Follow-up: ${fmtDateTime(lead.nextFollowup)}',
              style: TextStyle(color: lead.isOverdue ? Theme.of(context).colorScheme.error : null),
            ),
        ],
      ),
      trailing: StatusChip(status: lead.status, temperature: lead.temperature),
    );
  }
}

class StatusChip extends StatelessWidget {
  final String status;
  final String? temperature;
  const StatusChip({super.key, required this.status, this.temperature});

  Color _color() => switch (status) {
        'New' => Colors.blue,
        'Sale Closed' => Colors.green,
        'Booking' => Colors.teal,
        'Lost' || 'Not Interested' || 'Invalid' || 'Duplicate' || 'No Response' => Colors.grey,
        _ => Colors.orange,
      };

  @override
  Widget build(BuildContext context) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: _color().withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(status, style: TextStyle(color: _color(), fontSize: 12, fontWeight: FontWeight.w600)),
          ),
          if (temperature != null)
            Text(temperature!, style: const TextStyle(fontSize: 11, color: Colors.grey)),
        ],
      );
}
