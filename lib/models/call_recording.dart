// Call recordings: one row per saved call in the server's call ledger, with
// its recording state. Field names follow docs/contracts/call-recordings.md;
// where the server's exact name is not yet confirmed, the known alternatives
// are read in order (see [_pick]).
import 'package:intl/intl.dart';

import '../core/utils/lead_rules.dart';

final _when = DateFormat('d MMM yyyy, h:mm a');

/// Calls are stored in UTC; the CRM shows India time.
String istTime(DateTime at) => _when.format(at.toUtc().add(const Duration(hours: 5, minutes: 30)));

/// Rows shown per page. The list asks for one more to know if there is a next page.
const recordingsPageSize = 25;

/// India time: the CRM's days start and end at midnight IST.
String _istMidnight(DateTime day) {
  final d = DateTime.utc(day.year, day.month, day.day);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}T00:00:00+05:30';
}

class RecordingFilters {
  /// First and last calendar day shown (both included in the screen).
  final DateTime from, to;
  final String? clientId, staffId, callStatus, recordingStatus, callType;
  final String search;

  const RecordingFilters({
    required this.from,
    required this.to,
    this.clientId,
    this.staffId,
    this.callStatus,
    this.recordingStatus,
    this.callType,
    this.search = '',
  });

  /// The last 30 calendar days up to today (India time).
  factory RecordingFilters.last30Days(DateTime nowUtc) {
    final ist = nowUtc.toUtc().add(const Duration(hours: 5, minutes: 30));
    final today = DateTime(ist.year, ist.month, ist.day);
    return RecordingFilters(from: DateTime(today.year, today.month, today.day - 29), to: today);
  }

  RecordingFilters copyWith({
    DateTime? from,
    DateTime? to,
    String? Function()? clientId,
    String? Function()? staffId,
    String? Function()? callStatus,
    String? Function()? recordingStatus,
    String? Function()? callType,
    String? search,
  }) =>
      RecordingFilters(
        from: from ?? this.from,
        to: to ?? this.to,
        clientId: clientId == null ? this.clientId : clientId(),
        staffId: staffId == null ? this.staffId : staffId(),
        callStatus: callStatus == null ? this.callStatus : callStatus(),
        recordingStatus: recordingStatus == null ? this.recordingStatus : recordingStatus(),
        callType: callType == null ? this.callType : callType(),
        search: search ?? this.search,
      );

  /// Filters shared by the list and the totals. End = the next midnight (exclusive).
  Map<String, Object> filterParams() {
    final s = search.trim();
    return {
      '_from': _istMidnight(from),
      '_to': _istMidnight(DateTime(to.year, to.month, to.day + 1)),
      if (clientId != null) '_client_id': clientId!,
      if (staffId != null) '_telecaller_id': staffId!,
      if (callStatus != null) '_call_status': callStatus!,
      if (recordingStatus != null) '_recording_status': recordingStatus!,
      if (callType != null) '_call_type': callType!,
      if (s.isNotEmpty) '_search': s,
    };
  }

  /// One page of the list: 26 rows asked, 25 shown.
  Map<String, Object> toParams(int page) =>
      {...filterParams(), '_limit': recordingsPageSize + 1, '_offset': page * recordingsPageSize};
}

Object? _pick(Map j, List<String> keys) {
  for (final k in keys) {
    if (j[k] != null) return j[k];
  }
  return null;
}

int? _int(Object? v) => v is num ? v.round() : (v is String ? num.tryParse(v)?.round() : null);

class CallRecording {
  final String callLogId;
  final String? recordingId;
  final DateTime? at;
  final String? leadId, leadName, phone, staffName, clientName, callType;
  final String callStatus, recordingStatus;
  final int? durationSeconds;

  const CallRecording({
    required this.callLogId,
    this.recordingId,
    this.at,
    this.leadId,
    this.leadName,
    this.phone,
    this.staffName,
    this.clientName,
    this.callType,
    required this.callStatus,
    required this.recordingStatus,
    this.durationSeconds,
  });

  factory CallRecording.fromJson(Map<String, dynamic> j) {
    String? s(List<String> k) => _pick(j, k)?.toString();
    final at = s(['started_at', 'call_started_at', 'created_at']);
    return CallRecording(
      callLogId: s(['call_log_id', 'id']) ?? '',
      recordingId: s(['recording_id']),
      at: at == null ? null : DateTime.tryParse(at),
      leadId: s(['lead_id']),
      leadName: s(['lead_name', 'customer_name']),
      phone: s(['phone_number', 'lead_phone', 'phone']),
      staffName: s(['telecaller_name', 'staff_name']),
      clientName: s(['client_name', 'dealership_name']),
      callType: s(['call_type']),
      callStatus: s(['call_status']) ?? '',
      recordingStatus: s(['recording_status']) ?? 'none',
      durationSeconds: _int(_pick(j, ['duration_seconds', 'recording_duration', 'duration_sec'])),
    );
  }

  bool get answered => callStatus == 'answered';
  bool get canPlay => recordingId != null && recordingStatus == 'available';

  String get maskedPhone => maskPhone(phone);

  String get recordingLabel => switch (recordingStatus) {
        'available' => 'Available',
        'processing' => 'Waiting for audio',
        'failed' => 'Missing',
        _ => answered ? 'Missing' : 'No recording',
      };

  String get callLabel => switch (callStatus) {
        'answered' => 'Answered',
        'no_answer' => 'No answer',
        'busy' => 'Busy',
        'failed' => 'Failed',
        '' => '—',
        _ => callStatus,
      };
}

class RecordingPage {
  final List<CallRecording> items;
  final bool hasNext;
  const RecordingPage(this.items, this.hasNext);

  factory RecordingPage.fromRows(List<dynamic> rows) => RecordingPage(
        [for (final r in rows.take(recordingsPageSize)) CallRecording.fromJson(Map<String, dynamic>.from(r as Map))],
        rows.length > recordingsPageSize,
      );
}

String formatTalkTime(int seconds) {
  if (seconds < 60) return '$seconds s';
  if (seconds < 3600) return '${seconds ~/ 60} min ${seconds % 60} s';
  return '${seconds ~/ 3600} h ${((seconds % 3600) ~/ 60).toString().padLeft(2, '0')} min';
}

class RecordingSummary {
  final int total, answered, available, processing, failedOrMissing, totalDurationSeconds;
  const RecordingSummary({
    this.total = 0,
    this.answered = 0,
    this.available = 0,
    this.processing = 0,
    this.failedOrMissing = 0,
    this.totalDurationSeconds = 0,
  });

  /// Throws [FormatException] when the answer carries no totals: the screen
  /// then shows an error, never zeros.
  factory RecordingSummary.fromJson(Object? data) {
    if (data is List) {
      if (data.isEmpty) return const RecordingSummary();
      data = data.first;
    }
    if (data is! Map) throw const FormatException('No totals in the answer.');
    final total = _int(_pick(data, ['total_calls', 'total']));
    if (total == null) throw const FormatException('No totals in the answer.');
    int n(List<String> k) => _int(_pick(data as Map, k)) ?? 0;
    final combined = _int(_pick(data, ['recordings_failed_or_missing', 'failed_or_missing', 'failed_missing', 'missing_or_failed']));
    return RecordingSummary(
      total: total,
      answered: n(['answered_calls', 'answered']),
      available: n(['available_recordings', 'recordings_available', 'available']),
      processing: n(['processing_recordings', 'recordings_processing', 'processing']),
      failedOrMissing: combined ??
          n(['failed_recordings', 'recordings_failed', 'failed']) + n(['missing_recordings', 'recordings_missing', 'missing']),
      totalDurationSeconds: n(['total_duration_seconds']),
    );
  }

  String get durationLabel => formatTalkTime(totalDurationSeconds);
}

class FilterOption {
  final String id, name;
  const FilterOption(this.id, this.name);
}

class RecordingFilterOptions {
  final List<FilterOption> clients, staff;
  const RecordingFilterOptions(this.clients, this.staff);

  factory RecordingFilterOptions.fromJson(Object? data) {
    if (data is List && data.length == 1 && data.first is Map) data = data.first;
    List<FilterOption> read(Object? list) => [
          if (list is List)
            for (final e in list.whereType<Map>())
              if (e['id'] != null) FilterOption('${e['id']}', '${_pick(e, ['name', 'full_name', 'label']) ?? '—'}'),
        ];
    if (data is! Map) return const RecordingFilterOptions([], []);
    return RecordingFilterOptions(
      read(_pick(data, ['clients', 'dealerships'])),
      read(_pick(data, ['telecallers', 'staff'])),
    );
  }
}

/// What the person sees when a playback link cannot be had.
String recordingUrlError(int status) => switch (status) {
      401 => 'Please sign in again.',
      404 => "This recording isn't available.",
      409 => 'The recording is still being processed.',
      _ => "Couldn't load the recording. Try again.",
    };
