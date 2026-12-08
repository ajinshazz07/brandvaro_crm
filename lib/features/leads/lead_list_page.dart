import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/widgets.dart';
import '../../models/app_user.dart';
import '../../models/lead.dart';
import '../../models/lead_filter.dart';
import '../../repositories/lead_repository.dart';
import '../add_lead/add_lead_page.dart';
import '../lead_detail/lead_detail_page.dart';
import 'filter_sheet.dart';
import 'lead_list_cubit.dart';
import '../../core/i18n/app_language.dart';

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
      appBar: AppBar(title: Text(tr(widget.title))),
      floatingActionButton: widget.showAddButton
          ? FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add lead'))
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
          child: Row(children: [
            Expanded(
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
            BlocBuilder<LeadListCubit, LeadListState>(
              builder: (_, __) => IconButton(
                tooltip: cubit.filter.isEmpty ? 'Filter' : 'Filter, ${cubit.filter.count} active',
                onPressed: _openFilter,
                icon: Badge(
                    isLabelVisible: !cubit.filter.isEmpty, label: Text('${cubit.filter.count}'), child: const Icon(Icons.filter_list)),
              ),
            ),
          ]),
        ),
        BlocBuilder<LeadListCubit, LeadListState>(
          builder: (_, __) => FilterChipsBar(filter: cubit.filter, onChanged: (f) => cubit.load(filter: f)),
        ),
        Expanded(
          child: BlocBuilder<LeadListCubit, LeadListState>(
        builder: (context, s) {
          if (s.loading) return const Center(child: CircularProgressIndicator());
          if (s.error != null) return ErrorView(message: s.error!, onRetry: () => cubit.load());
          if (s.items.isEmpty) return _empty(cubit);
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
                          : Text('${s.items.length}${s.hasMore ? '+' : ''} ${s.items.length == 1 && !s.hasMore ? 'lead' : 'leads'}',
                              style: const TextStyle(color: Colors.grey)),
                    ),
                  );
                }
                return LeadTile(lead: s.items[i], onTap: () => _open(s.items[i]));
              },
            ),
          );
        },),
        ),
      ]),
    );
  }

  Widget _empty(LeadListCubit cubit) => cubit.filter.isEmpty
      ? EmptyView(cubit.searching ? 'No leads match your search.' : 'No leads here right now.')
      : Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('No leads match these filters.', textAlign: TextAlign.center),
            TextButton(onPressed: () => cubit.load(filter: const LeadFilter()), child: const Text('Clear all filters')),
          ]),
        );

  Future<void> _openFilter() async {
    final cubit = context.read<LeadListCubit>();
    final repo = context.read<LeadRepository>();
    final u = widget.user;
    final f = await showModalBottomSheet<LeadFilter>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => FilterSheet(initial: cubit.filter, loadStaff: u.isFieldStaff || u.isViewer ? null : repo.staffOptions),
    );
    if (f != null && mounted) cubit.load(filter: f);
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

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // The status moves below the name when there is no room beside it.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(lead.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
              StatusChip(status: lead.status, temperature: lead.temperature),
            ],
          ),
          const SizedBox(height: 2),
          Text(subtitle.isEmpty ? lead.source : subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (lead.nextFollowup != null)
            Text(
              'Follow-up: ${fmtDateTime(lead.nextFollowup)}',
              style: TextStyle(color: lead.isOverdue ? Theme.of(context).colorScheme.error : null),
            ),
        ]),
      ),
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
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: _color().withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(tr(status), style: TextStyle(color: _color(), fontSize: 12, fontWeight: FontWeight.w600)),
          ),
          if (temperature != null)
            Text(tr(temperature!), style: const TextStyle(fontSize: 11, color: Colors.grey)),
        ],
      );
}
