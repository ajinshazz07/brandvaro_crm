import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api.dart';
import '../../../core/widgets.dart';
import '../../../models/call_recording.dart';
import '../../../models/saved_call.dart';
import 'phone_audio.dart';
import 'phone_check.dart';
import 'upload_queue.dart';

/// Placeholder wording: the owner still has to approve it.
const recordingConsentText =
    "The phone's recording of this call will be uploaded to the CRM. Only managers in your dealership can play it.";

/// Offer the upload only for an answered call, on Android, once the server's
/// upload function is deployed.
Future<bool> shouldOfferAttach(SavedCall? call, {TargetPlatform? platform, required Future<bool> Function() available}) async {
  if (call == null || !call.answered) return false;
  if ((platform ?? defaultTargetPlatform) != TargetPlatform.android) return false;
  return available();
}

/// What the app needs to attach phone recordings; provided in main.dart.
class PhoneUploads {
  final RecordingUploadQueue queue;
  final RecordingFinder finder;

  /// Whether the server's upload function is deployed (see UploadAvailability).
  final Future<bool> Function() available;
  const PhoneUploads({required this.queue, required this.finder, required this.available});
}

/// After the call result sheet closes: if it saved a new answered call, offer
/// to attach the phone's recording. [before] and [after] are the lead's
/// lastSavedCall from before and after the sheet.
Future<void> offerRecordingAfterSave(BuildContext context,
    {SavedCall? before, SavedCall? after, TargetPlatform? platform}) async {
  if (after == null || identical(after, before)) return;
  // App calls are recorded by the call server: never offer the phone's file.
  if (after.viaApp) return;
  PhoneUploads uploads;
  try {
    uploads = context.read<PhoneUploads>();
  } on ProviderNotFoundException {
    return;
  }
  if (!await shouldOfferAttach(after, platform: platform, available: uploads.available)) return;
  if (context.mounted) await showAttachRecording(context, call: after, finder: uploads.finder, queue: uploads.queue);
}

Future<void> showAttachRecording(BuildContext context,
    {required SavedCall call, required RecordingFinder finder, required RecordingUploadQueue queue}) async {
  final message = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (_) => AttachRecordingSheet(call: call, finder: finder, queue: queue),
  );
  if (message != null && context.mounted) showSnack(context, message);
}

class AttachRecordingSheet extends StatefulWidget {
  final SavedCall call;
  final RecordingFinder finder;
  final RecordingUploadQueue queue;
  const AttachRecordingSheet({super.key, required this.call, required this.finder, required this.queue});

  @override
  State<AttachRecordingSheet> createState() => _AttachRecordingSheetState();
}

class _AttachRecordingSheetState extends State<AttachRecordingSheet> {
  bool _loading = true, _busy = false, _choosing = false;
  List<PhoneAudio> _found = const [];
  String? _error;
  bool _googleDialer = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    List<PhoneAudio> found;
    try {
      found = _choosing ? await widget.finder.around(widget.call) : await widget.finder.near(widget.call);
    } on PlatformException catch (e) {
      found = const [];
      _error = e.message ?? 'The phone did not list its recordings.';
    }
    final google = found.isEmpty && !_choosing && await widget.finder.dialer() == googleDialerPackage;
    if (!mounted) return;
    setState(() {
      _googleDialer = google;
      _found = found;
      _loading = false;
    });
  }

  Future<void> _allow() async {
    await widget.finder.ensurePermission();
    if (mounted) await _load();
  }

  Future<void> _upload(PhoneAudio a) async {
    if (a.sizeBytes > maxRecordingBytes) return _fail('This recording is larger than 25 MB.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final path = await widget.finder.copy(a);
      await widget.queue.addUpload(widget.call.attemptId, path,
          durationSeconds: (a.durationMs / 1000).round(), callSavedAt: widget.call.savedAt);
      if (mounted) Navigator.of(context).pop('Uploading the recording…');
    } on PlatformException catch (e) {
      _fail(e.message ?? 'The recording could not be read.');
    } on AppException catch (e) {
      _fail(e.message);
    }
  }

  /// The CRM has no "skip": a saved answered call with no recording shows
  /// as Missing by itself, so nothing is sent.
  void _skip() => Navigator.of(context).pop('Saved without a recording.');

  void _fail(String message) {
    if (mounted) {
      setState(() {
        _busy = false;
        _error = message;
      });
    }
  }

  void _chooseAnother() {
    _choosing = true;
    _load();
  }

  static String _describe(PhoneAudio a) => '${istTime(a.added)} · ${formatTalkTime((a.durationMs / 1000).round())}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final denied = widget.finder.permissionDenied;
    final best = !_choosing && _found.isNotEmpty ? _found.first : null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_choosing ? 'Choose the recording' : 'Add the call recording', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text(recordingConsentText),
            const SizedBox(height: 16),
            if (_loading)
              const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))
            else if (denied) ...[
              const Text('To find the recording, the app needs access to audio files on this phone.'),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(onPressed: _busy ? null : _allow, child: const Text('Allow access')),
              ),
            ] else if (_choosing)
              _found.isEmpty
                  ? const Text('No call recordings from the last 24 hours on this phone.')
                  : ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final a in _found)
                            ListTile(
                              leading: const Icon(Icons.mic_none),
                              title: Text(a.name),
                              subtitle: Text(_describe(a)),
                              enabled: !_busy,
                              onTap: () => _upload(a),
                            ),
                        ],
                      ),
                    )
            else if (best != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.mic_none),
                title: Text(best.name),
                subtitle: Text(_describe(best)),
              )
            else if (_googleDialer)
              const Text(googleDialerMessage)
            else
              const Text('No call recording found on this phone. Is call recording turned on in your Phone app?'),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(onPressed: _busy ? null : _skip, child: const Text('Skip')),
                if (!_loading && !denied && (_found.isEmpty || _error != null))
                  OutlinedButton(onPressed: _busy ? null : _load, child: const Text('Look again')),
                if (!_choosing && !denied && !_loading)
                  OutlinedButton(onPressed: _busy ? null : _chooseAnother, child: const Text('Choose another')),
                if (best != null && !denied)
                  FilledButton(onPressed: _busy ? null : () => _upload(best), child: const Text('Upload')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
