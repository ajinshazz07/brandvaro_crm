import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/widgets.dart';
import '../../models/lead.dart';
import '../../repositories/lead_repository.dart';

/// Common frame for every bottom sheet: title, fields, error, Save button.
/// The server checks every rule; its message is shown in [error].
class _SheetFrame extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final String? error;
  final bool busy;
  final String saveLabel;
  final VoidCallback onSave;

  const _SheetFrame({
    required this.title,
    required this.children,
    required this.error,
    required this.busy,
    required this.onSave,
    this.saveLabel = 'Save',
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                for (final c in children) ...[c, const SizedBox(height: 12)],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
                FilledButton(
                  onPressed: busy ? null : onSave,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(saveLabel),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

Widget _dropdown(String label, String? value, List<String> items, ValueChanged<String?> onChanged) => DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      items: [for (final i in items) DropdownMenuItem(value: i, child: Text(i))],
      onChanged: onChanged,
    );

Widget _text(TextEditingController c, String label, {int lines = 1, TextInputType? type}) => TextField(
      controller: c,
      maxLines: lines,
      keyboardType: type,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    );

// ---------------------------------------------------------------------
// Call outcome. Several requests: if one fails after the call itself is
// saved, the sheet offers "Finish saving" (see LeadRepository.finishCall).
// Pops `true` if the outcome was "Sale Closed" (open the closure form next).
// ---------------------------------------------------------------------
class CallOutcomeSheet extends StatefulWidget {
  final Lead lead;
  final LeadRepository repo;

  /// Measured length of an in-app call; replaces the typed duration.
  final int? talkSeconds;
  const CallOutcomeSheet({super.key, required this.lead, required this.repo, this.talkSeconds});

  @override
  State<CallOutcomeSheet> createState() => _CallOutcomeSheetState();
}

class _CallOutcomeSheetState extends State<CallOutcomeSheet> {
  String? _outcome;
  DateTime? _followup;
  String? _temperature;
  String? _payment;
  late final _remarks = TextEditingController();
  late final _model = TextEditingController(text: widget.lead.model ?? '');
  final _duration = TextEditingController();
  String? _error;
  bool _busy = false;

  /// Set when the call was saved but a later step was not.
  CallSave? _partial;

  @override
  void dispose() {
    _remarks.dispose();
    _model.dispose();
    _duration.dispose();
    super.dispose();
  }

  static String partialMessage(CallSave s) => 'The call was saved, but not ${s.missing.join(' or ')}. Tap Finish saving to complete it. '
      'Nothing is saved twice.';

  Future<void> _finish() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repo.finishCall(_partial!);
      if (mounted) Navigator.of(context).pop(false);
    } on PartialCallSave catch (e) {
      setState(() {
        _busy = false;
        _partial = e.save;
        _error = partialMessage(e.save);
      });
    } on AppException catch (e) {
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  Future<void> _save() async {
    if (_partial != null) return _finish();
    if (_outcome == null) return setState(() => _error = 'Choose the call outcome');
    setState(() {
      _busy = true;
      _error = null;
    });
    final minutes = int.tryParse(_duration.text.trim());
    try {
      final needsClosure = await widget.repo.logCall(
        lead: widget.lead,
        outcome: _outcome!,
        remarks: _remarks.text,
        nextFollowup: _followup,
        durationSec: widget.talkSeconds ?? (minutes == null ? null : minutes * 60),
        model: _model.text,
        paymentType: _payment,
        temperature: _temperature,
      );
      if (mounted) Navigator.of(context).pop(needsClosure);
    } on PartialCallSave catch (e) {
      setState(() {
        _busy = false;
        _partial = e.save;
        _error = partialMessage(e.save);
      });
    } on AppException catch (e) {
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final needsFollowup = LeadOptions.outcomesNeedingFollowup.contains(_outcome);
    final defaultRetry = LeadOptions.outcomesWithDefaultRetry.contains(_outcome);
    return _SheetFrame(
      title: _partial == null ? 'How did the call go?' : 'Finish saving the call',
      error: _error,
      busy: _busy,
      onSave: _save,
      saveLabel: _partial == null ? 'Save' : 'Finish saving',
      children: _partial != null
          ? [Text('Outcome: ${_partial!.outcome}\nRemarks: ${_partial!.text}')]
          : [
              // A changed answer clears the old complaint about it.
              _dropdown('Outcome *', _outcome, LeadOptions.callOutcomes, (v) => setState(() {
                    _outcome = v;
                    _error = null;
                  })),
              _text(_remarks, 'Remarks * (at least 3 characters)', lines: 2),
              FollowupField(
                value: _followup,
                onChanged: (v) => setState(() {
                  _followup = v;
                  _error = null;
                }),
                label: needsFollowup
                    ? 'Next follow-up *'
                    : defaultRetry
                        ? 'Next follow-up (empty = tomorrow 10:00)'
                        : 'Next follow-up',
              ),
              _dropdown('Interest', _temperature, LeadOptions.temperatures, (v) => setState(() => _temperature = v)),
              _text(_model, 'Model'),
              _dropdown('Payment', _payment, LeadOptions.paymentTypes, (v) => setState(() => _payment = v)),
              if (widget.talkSeconds == null) _text(_duration, 'Duration in minutes (optional)', type: TextInputType.number),
            ],
    );
  }
}

// ---------------------------------------------------------------------
// Update status (and Reopen, for managers).
// ---------------------------------------------------------------------
class UpdateStatusSheet extends StatefulWidget {
  final Lead lead;
  final LeadRepository repo;
  final bool reopen;
  const UpdateStatusSheet({super.key, required this.lead, required this.repo, this.reopen = false});

  @override
  State<UpdateStatusSheet> createState() => _UpdateStatusSheetState();
}

class _UpdateStatusSheetState extends State<UpdateStatusSheet> {
  String? _status;
  String? _lostReason;
  String? _temperature;
  DateTime? _followup;
  final _remarks = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _status = widget.reopen ? 'Contacted' : null;
    _temperature = widget.lead.temperature;
  }

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_status == null) return setState(() => _error = 'Choose a status');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repo.updateStatus(
        leadId: widget.lead.id,
        status: _status!,
        remarks: _remarks.text,
        nextFollowup: _followup,
        lostReason: _lostReason,
        temperature: _temperature,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on AppException catch (e) {
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final statuses =
        widget.reopen ? LeadOptions.manualStatuses.where((s) => !LeadOptions.endStatuses.contains(s)).toList() : LeadOptions.manualStatuses;
    return _SheetFrame(
      title: widget.reopen ? 'Reopen lead' : 'Update status',
      error: _error,
      busy: _busy,
      onSave: _save,
      children: [
        _dropdown('New status *', _status, statuses, (v) => setState(() => _status = v)),
        if (_status == 'Lost') _dropdown('Lost reason *', _lostReason, LeadOptions.lostReasons, (v) => setState(() => _lostReason = v)),
        if (_status != null && !LeadOptions.endStatuses.contains(_status))
          FollowupField(
            value: _followup,
            onChanged: (v) => setState(() => _followup = v),
            label: _status == 'Follow-up' ? 'Follow-up date *' : 'Next follow-up',
          ),
        _dropdown('Interest', _temperature, LeadOptions.temperatures, (v) => setState(() => _temperature = v)),
        _text(_remarks, 'Remarks * (at least 3 characters)', lines: 2),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Reschedule: new follow-up time, same status.
// ---------------------------------------------------------------------
class RescheduleSheet extends StatefulWidget {
  final Lead lead;
  final LeadRepository repo;
  const RescheduleSheet({super.key, required this.lead, required this.repo});

  @override
  State<RescheduleSheet> createState() => _RescheduleSheetState();
}

class _RescheduleSheetState extends State<RescheduleSheet> {
  DateTime? _when;
  final _remarks = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final when = _when;
    if (when == null) return setState(() => _error = 'Choose the new date and time');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repo.reschedule(widget.lead.id, when, _remarks.text);
      if (mounted) Navigator.of(context).pop(true);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => _SheetFrame(
        title: 'Reschedule ${widget.lead.name}',
        error: _error,
        busy: _busy,
        onSave: _save,
        children: [
          FollowupField(value: _when, onChanged: (v) => setState(() => _when = v), label: 'New follow-up *'),
          _text(_remarks, 'Remarks * (at least 3 characters)', lines: 2),
        ],
      );
}

// ---------------------------------------------------------------------
// Close sale. The only way to reach "Sale Closed".
// ---------------------------------------------------------------------
class CloseSaleSheet extends StatefulWidget {
  final Lead lead;
  final LeadRepository repo;
  const CloseSaleSheet({super.key, required this.lead, required this.repo});

  @override
  State<CloseSaleSheet> createState() => _CloseSaleSheetState();
}

class _CloseSaleSheetState extends State<CloseSaleSheet> {
  String? _reason;
  final _other = TextEditingController();
  final _remark = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _other.dispose();
    _remark.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_reason == null) return setState(() => _error = 'Choose a closure reason');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repo.closeSale(
        leadId: widget.lead.id,
        reason: _reason!,
        finalRemark: _remark.text,
        reasonOther: _reason == 'Other' ? _other.text : null,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on AppException catch (e) {
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => _SheetFrame(
        title: 'Close sale — ${widget.lead.name}',
        error: _error,
        busy: _busy,
        saveLabel: 'Close sale',
        onSave: _save,
        children: [
          _dropdown('Closure reason *', _reason, LeadOptions.closureReasons, (v) => setState(() => _reason = v)),
          if (_reason == 'Other') _text(_other, 'Describe the reason *'),
          _text(_remark, _reason == 'Other' ? 'Final remark * (at least 10 characters)' : 'Final remark (optional detail)', lines: 3),
        ],
      );
}

// ---------------------------------------------------------------------
// Simple list picker (assign telecaller / route to branch). Pops the id.
// ---------------------------------------------------------------------
class PickerSheet extends StatelessWidget {
  final String title;
  final Future<List<NamedItem>> Function() loader;
  final String emptyText;
  const PickerSheet({super.key, required this.title, required this.loader, required this.emptyText});

  @override
  Widget build(BuildContext context) => SafeArea(
        child: FutureBuilder<List<NamedItem>>(
          future: loader(),
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()));
            }
            if (snap.hasError) {
              return SizedBox(height: 200, child: EmptyView(snap.error.toString()));
            }
            final items = snap.data!;
            return Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(title, style: Theme.of(context).textTheme.titleLarge),
              ),
              if (items.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(emptyText)),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final i in items) ListTile(title: Text(i.name), onTap: () => Navigator.of(context).pop(i.id)),
                ]),
              ),
            ]);
          },
        ),
      );
}

// ---------------------------------------------------------------------
// Assign / reassign, or send back to the common queue. Pops a success
// message when saved. The server checks who may do this.
// ---------------------------------------------------------------------
class AssignSheet extends StatefulWidget {
  final Lead lead;
  final LeadRepository repo;
  final bool allowQueue, reasonNeeded;
  const AssignSheet({super.key, required this.lead, required this.repo, this.allowQueue = false, this.reasonNeeded = true});

  @override
  State<AssignSheet> createState() => _AssignSheetState();
}

class _AssignSheetState extends State<AssignSheet> {
  static const queue = '__queue__';
  late Future<List<StaffChoice>> _choices = widget.repo.assignChoices(widget.lead);
  String? _target, _reason, _error;
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(List<StaffChoice> staff) async {
    if (_target == null) return setState(() => _error = 'Choose who gets this lead.');
    if (widget.reasonNeeded && _reason == null) return setState(() => _error = 'Choose a reason.');
    final person = staff.where((s) => s.id == _target).firstOrNull;
    if (person != null && person.offline) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('This person is Offline'),
          content: Text('${person.name} is Offline right now. Assign anyway?'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Assign anyway')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final toQueue = _target == queue;
      await widget.repo.assign(widget.lead.id, toQueue ? null : _target, reason: widget.reasonNeeded ? reassignReason(_reason!, _note.text) : null);
      if (mounted) Navigator.of(context).pop(toQueue ? 'Lead sent to the common queue' : 'Lead assigned to ${person?.name ?? 'the telecaller'}');
    } on AppException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<StaffChoice>>(
        future: _choices,
        builder: (context, snap) {
          final staff = snap.data ?? const <StaffChoice>[];
          final again = widget.lead.assignedTo != null;
          Widget option(String id, String title, {String? subtitle, bool dim = false}) => RadioListTile<String>(
                value: id,
                enabled: !_busy,
                contentPadding: EdgeInsets.zero,
                title: Text(title, style: dim ? TextStyle(color: Theme.of(context).hintColor) : null),
                subtitle: subtitle == null ? null : Text(subtitle),
              );
          final List<Widget> who;
          if (snap.connectionState != ConnectionState.done) {
            who = [const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))];
          } else if (snap.hasError) {
            who = [
              Text(snap.error is AppException ? (snap.error as AppException).message : 'Could not load the staff list.'),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(onPressed: () => setState(() => _choices = widget.repo.assignChoices(widget.lead)), child: const Text('Retry')),
              ),
            ];
          } else {
            who = [
              if (staff.isEmpty) const Text('No other active telecallers in this branch.'),
              for (final s in staff) option(s.id, s.name, subtitle: s.offline ? 'Offline' : 'Telecaller', dim: s.offline),
              if (widget.allowQueue && again) option(queue, 'Common queue', subtitle: 'Nobody owns it; any telecaller can pick it'),
            ];
          }
          return _SheetFrame(
            title: again ? 'Reassign lead' : 'Assign lead',
            error: _error,
            busy: _busy || snap.connectionState != ConnectionState.done,
            saveLabel: _target == queue ? 'Send to queue' : (again ? 'Reassign' : 'Assign'),
            onSave: () => _save(staff),
            children: [
              if (again && widget.lead.assigneeName != null) Text('Now with ${widget.lead.assigneeName}'),
              Semantics(header: true, child: Text('Give to', style: Theme.of(context).textTheme.titleSmall)),
              RadioGroup<String>(
                groupValue: _target,
                onChanged: (v) => setState(() => _target = v),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: who),
              ),
              if (widget.reasonNeeded) ...[
                Semantics(header: true, child: Text('Reason', style: Theme.of(context).textTheme.titleSmall)),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final r in reassignReasons)
                    ChoiceChip(label: Text(r), selected: _reason == r, onSelected: _busy ? null : (_) => setState(() => _reason = r)),
                ]),
                TextField(
                  controller: _note,
                  maxLength: 300,
                  maxLines: 2,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                      labelText: 'Note (optional)', hintText: 'Any extra context for the new owner', border: OutlineInputBorder()),
                ),
              ],
            ],
          );
        },
      );
}
