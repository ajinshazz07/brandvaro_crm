import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api.dart';
import '../models/call_recording.dart';

/// Call recordings, read ONLY through the server's scoped functions (the same
/// ones the web's Call Recordings page uses). The app never reads recording
/// tables or storage paths, and never writes anything here.
class RecordingsRepository {
  Future<RecordingPage> list(RecordingFilters f, int page) async {
    final rows = await api(() async => await db.rpc('list_call_recordings', params: f.toParams(page)));
    if (rows is! List) throw const AppException("Couldn't load the call list. Tap Retry.");
    return RecordingPage.fromRows(rows);
  }

  Future<RecordingSummary> summary(RecordingFilters f) async {
    final data = await api(() async => await db.rpc('call_recording_summary', params: f.filterParams()));
    try {
      return RecordingSummary.fromJson(data);
    } on FormatException {
      throw const AppException("Couldn't load the totals. Tap Retry.");
    }
  }

  Future<RecordingFilterOptions> filterOptions(DateTime from, DateTime to) async {
    final data = await api(() async =>
        await db.rpc('call_recording_filter_options', params: RecordingFilters(from: from, to: to).filterParams()));
    return RecordingFilterOptions.fromJson(data);
  }

  /// A private link valid for about 5 minutes. Ask only when Play is tapped.
  Future<Uri> playUrl(String recordingId) async {
    final data = await api(() async {
      try {
        return (await db.functions.invoke('get-recording-url', body: {'recording_id': recordingId})).data;
      } on FunctionException catch (e) {
        throw AppException(recordingUrlError(e.status));
      }
    });
    final link = data is Map ? (data['url'] ?? data['signed_url'] ?? data['signedUrl']) : null;
    final uri = link is String ? Uri.tryParse(link) : null;
    if (uri == null || uri.scheme != 'https') throw AppException(recordingUrlError(0));
    return uri;
  }
}
