import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/widgets.dart';
import '../../models/lead.dart';
import '../../repositories/lead_repository.dart';
import '../recordings/upload/attach_recording_sheet.dart';
import 'sheets.dart';

/// Call → dialer → back to the app → outcome form. Opening the dialer is never
/// saved as a finished call.
mixin CallFlow<T extends StatefulWidget> on State<T> implements WidgetsBindingObserver {
  LeadRepository get leadRepo;

  /// Reload whatever is on screen after something was saved.
  Future<void> onLeadSaved();

  Lead? _calling;
  bool callBusy = false;

  void startCallFlow() => WidgetsBinding.instance.addObserver(this);
  void stopCallFlow() => WidgetsBinding.instance.removeObserver(this);

  void onResumed(AppLifecycleState state) {
    final lead = _calling;
    if (state != AppLifecycleState.resumed || lead == null) return;
    _calling = null;
    if (mounted) openOutcome(lead);
  }

  Future<void> callLead(Lead lead) async {
    if (callBusy) return;
    setState(() => callBusy = true);
    try {
      final phone = await leadRepo.startCall(lead.id);
      if (!mounted) return;
      _calling = lead;
      var opened = false;
      try {
        opened = await launchUrl(Uri(scheme: 'tel', path: phone));
      } catch (_) {
        // No phone app on this device.
      }
      if (!opened && _calling != null) {
        _calling = null;
        if (mounted) openOutcome(lead);
      }
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message);
      // Refused (lead taken, someone else calling): show the current state.
      if (mounted) await onLeadSaved();
    } finally {
      if (mounted) setState(() => callBusy = false);
    }
  }

  Future<void> openOutcome(Lead lead) async {
    final before = leadRepo.lastSavedCall(lead.id);
    final needsClosure = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      builder: (_) => CallOutcomeSheet(lead: lead, repo: leadRepo),
    );
    if (!mounted) return;
    await onLeadSaved();
    if (mounted) await offerRecordingAfterSave(context, before: before, after: leadRepo.lastSavedCall(lead.id));
    if (needsClosure == true && mounted) await openCloseSale(lead);
  }

  Future<void> openCloseSale(Lead lead) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CloseSaleSheet(lead: lead, repo: leadRepo),
    );
    if (saved == true && mounted) await onLeadSaved();
  }

  Future<void> openReschedule(Lead lead) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => RescheduleSheet(lead: lead, repo: leadRepo),
    );
    // A refused save may still have changed something: reload either way.
    if (!mounted) return;
    if (saved == true) showSnack(context, 'Follow-up rescheduled');
    await onLeadSaved();
  }
}
