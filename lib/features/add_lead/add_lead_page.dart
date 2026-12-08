import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api.dart';
import '../../core/widgets.dart';
import '../../models/lead.dart';
import '../../repositories/lead_repository.dart';

/// Add a lead by hand. Pops the new (or existing) lead id, or null.
/// The server warns about a duplicate phone BEFORE saving.
class AddLeadPage extends StatefulWidget {
  const AddLeadPage({super.key});

  @override
  State<AddLeadPage> createState() => _AddLeadPageState();
}

class _AddLeadPageState extends State<AddLeadPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _model = TextEditingController();
  final _remarks = TextEditingController();
  String _source = 'Walk-In';
  String? _branchId;
  late Future<List<NamedItem>> _branches;
  bool _busy = false;
  String? _error;

  LeadRepository get _repo => context.read<LeadRepository>();

  @override
  void initState() {
    super.initState();
    _branches = context.read<LeadRepository>().myBranches();
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _model, _remarks]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save({bool confirmDuplicate = false}) async {
    if (_branchId == null) return setState(() => _error = 'Choose a branch');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await _repo.addLead(
        branchId: _branchId!,
        name: _name.text,
        phone: _phone.text,
        model: _model.text.trim().isEmpty ? null : _model.text.trim(),
        source: _source,
        remarks: _remarks.text.trim().isEmpty ? null : _remarks.text.trim(),
        confirmDuplicate: confirmDuplicate,
      );
      if (!mounted) return;

      switch (r['status']) {
        case 'duplicate_found':
          setState(() => _busy = false);
          final yes = await showDialog<bool>(
            context: context,
            builder: (_) => AlertDialog(
              title: const Text('This number already exists'),
              content: Text(r['visible'] == true
                  ? 'A lead with this phone number is already in the system. '
                      'Save this as a new enquiry on that lead?'
                  : 'This phone number belongs to a lead handled by someone else. '
                      'Save this as a new enquiry on that lead? It will be reopened if it had ended.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save as re-enquiry')),
              ],
            ),
          );
          if (yes == true) await _save(confirmDuplicate: true);
        case 're_enquiry':
          showSnack(context, 'Recorded as a new enquiry on the existing lead');
          Navigator.of(context).pop(r['visible'] == false ? null : r['lead_id'] as String?);
        default:
          showSnack(context, 'Lead added');
          Navigator.of(context).pop(r['lead_id'] as String?);
      }
    } on AppException catch (e) {
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add lead')),
      body: FutureBuilder<List<NamedItem>>(
        future: _branches,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ErrorView(
              message: snap.error.toString(),
              onRetry: () => setState(() => _branches = _repo.myBranches()),
            );
          }
          final branches = snap.data!;
          if (branches.length == 1) _branchId ??= branches.first.id;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (branches.length > 1) ...[
                DropdownButtonFormField<String>(
                  initialValue: _branchId,
                  decoration: const InputDecoration(labelText: 'Branch *', border: OutlineInputBorder()),
                  items: [for (final b in branches) DropdownMenuItem(value: b.id, child: Text(b.name))],
                  onChanged: (v) => setState(() => _branchId = v),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Customer name *', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Phone *',
                  hintText: '10-digit mobile, or +country code',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _model,
                decoration: const InputDecoration(labelText: 'Model', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _source,
                decoration: const InputDecoration(labelText: 'Source', border: OutlineInputBorder()),
                items: [for (final s in LeadOptions.sources) DropdownMenuItem(value: s, child: Text(s))],
                onChanged: (v) => setState(() => _source = v ?? 'Walk-In'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _remarks,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Remarks', border: OutlineInputBorder()),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy ? null : () => _save(),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: _busy
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Save lead'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
