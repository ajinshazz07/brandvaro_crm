import 'package:auto_lead_pro/models/call_recording.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> row(int i) => {
      'id': 'log$i',
      'recording_id': 'rec$i',
      'started_at': '2026-12-14T05:00:00Z',
      'lead_name': 'N$i',
      'telecaller_name': 'S',
      'client_name': 'D',
      'call_status': 'answered',
      'recording_status': 'available',
      'duration_seconds': 75,
    };

void main() {
  group('RecordingFilters.toParams', () {
    test('one India day: start inclusive at midnight, end exclusive at the next midnight', () {
      final p = RecordingFilters(from: DateTime(2026, 12, 14), to: DateTime(2026, 12, 14)).toParams(0);
      expect(p, {'_from': '2026-12-14T00:00:00+05:30', '_to': '2026-12-15T00:00:00+05:30', '_limit': 26, '_offset': 0});
    });

    test('the end of a year rolls over to 1 January', () {
      final p = RecordingFilters(from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 31)).toParams(0);
      expect(p['_to'], '2027-01-01T00:00:00+05:30');
    });

    test('page 2 asks for 26 rows from row 50', () {
      final p = RecordingFilters(from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 14)).toParams(2);
      expect(p['_offset'], 50);
      expect(p['_limit'], 26);
    });

    test('filters are sent only when set, search trimmed', () {
      final p = RecordingFilters(
        from: DateTime(2026, 12, 1),
        to: DateTime(2026, 12, 14),
        clientId: 'c1',
        staffId: 's1',
        callStatus: 'answered',
        recordingStatus: 'processing',
        callType: 'outgoing',
        search: '  ravi ',
      ).filterParams();
      expect(p['_client_id'], 'c1');
      expect(p['_telecaller_id'], 's1');
      expect(p['_call_status'], 'answered');
      expect(p['_recording_status'], 'processing');
      expect(p['_call_type'], 'outgoing');
      expect(p['_search'], 'ravi');
      expect(p.containsKey('_limit'), isFalse, reason: 'totals cover every matching call, not one page');
      final empty = RecordingFilters(from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 14), search: '  ').filterParams();
      expect(empty.keys.toSet(), {'_from', '_to'});
    });
  });

  group('RecordingPage', () {
    test('26 rows show 25 and enable Next', () {
      final p = RecordingPage.fromRows([for (var i = 0; i < 26; i++) row(i)]);
      expect(p.items, hasLength(25));
      expect(p.hasNext, isTrue);
    });
    test('25 rows: no Next', () {
      final p = RecordingPage.fromRows([for (var i = 0; i < 25; i++) row(i)]);
      expect(p.items, hasLength(25));
      expect(p.hasNext, isFalse);
    });
  });

  group('CallRecording', () {
    test('reads a list row', () {
      final r = CallRecording.fromJson(row(1));
      expect(r.recordingId, 'rec1');
      expect(r.leadName, 'N1');
      expect(r.staffName, 'S');
      expect(r.clientName, 'D');
      expect(r.callStatus, 'answered');
      expect(r.durationSeconds, 75);
      expect(r.at, DateTime.utc(2026, 12, 14, 5));
      expect(r.canPlay, isTrue);
    });
    test('status labels', () {
      CallRecording with_(String call, String rec) => CallRecording.fromJson({...row(1), 'call_status': call, 'recording_status': rec});
      expect(with_('answered', 'processing').recordingLabel, 'Waiting for audio');
      expect(with_('answered', 'processing').canPlay, isFalse);
      expect(with_('answered', 'available').recordingLabel, 'Available');
      expect(with_('answered', 'failed').recordingLabel, 'Missing');
      expect(with_('answered', 'none').recordingLabel, 'Missing');
      expect(with_('answered', 'deleted').recordingLabel, 'Missing');
      expect(with_('no_answer', 'none').recordingLabel, 'No recording');
    });
    test('available without a recording id cannot be played', () {
      final r = CallRecording.fromJson({...row(1), 'recording_id': null});
      expect(r.canPlay, isFalse);
    });
  });

  group('RecordingSummary', () {
    test('reads the totals, from an object or a one-row list', () {
      final j = {
        'total_calls': 40,
        'answered_calls': 30,
        'available_recordings': 20,
        'processing_recordings': 4,
        'failed_recordings': 2,
        'missing_recordings': 3,
        'total_duration_seconds': 3900,
      };
      for (final data in [j, [j]]) {
        final s = RecordingSummary.fromJson(data);
        expect(s.total, 40);
        expect(s.answered, 30);
        expect(s.available, 20);
        expect(s.processing, 4);
        expect(s.failedOrMissing, 5);
        expect(s.totalDurationSeconds, 3900);
      }
    });
    test("reads the CRM's own totals (call_recording_summary)", () {
      final s = RecordingSummary.fromJson({
        'total_calls': 12,
        'answered_calls': 9,
        'recordings_available': 5,
        'recordings_processing': 1,
        'recordings_failed_or_missing': 3,
        'total_duration_seconds': 840,
        'by_telecaller': <Object>[],
      });
      expect((s.total, s.answered, s.available, s.processing, s.failedOrMissing, s.totalDurationSeconds), (12, 9, 5, 1, 3, 840));
    });
    test('no matching calls is zero, not an error', () {
      expect(RecordingSummary.fromJson(const []).total, 0);
    });
    test('an answer without totals is an error, never zeros', () {
      expect(() => RecordingSummary.fromJson({'unexpected': 1}), throwsFormatException);
    });
    test('talk time label', () {
      String l(int s) => RecordingSummary(totalDurationSeconds: s).durationLabel;
      expect(l(0), '0 s');
      expect(l(45), '45 s');
      expect(l(252), '4 min 12 s');
      expect(l(3900), '1 h 05 min');
    });
  });

  group('RecordingFilterOptions', () {
    test('reads dealership and staff choices', () {
      final o = RecordingFilterOptions.fromJson({
        'clients': [
          {'id': 'c1', 'name': 'Dealer One'}
        ],
        'telecallers': [
          {'id': 's1', 'full_name': 'Staff One'}
        ],
      });
      expect(o.clients.single.id, 'c1');
      expect(o.clients.single.name, 'Dealer One');
      expect(o.staff.single.name, 'Staff One');
    });
  });

  test('playback errors per status', () {
    expect(recordingUrlError(401), 'Please sign in again.');
    expect(recordingUrlError(404), "This recording isn't available.");
    expect(recordingUrlError(409), 'The recording is still being processed.');
    expect(recordingUrlError(503), "Couldn't load the recording. Try again.");
    expect(recordingUrlError(500), "Couldn't load the recording. Try again.");
  });
}
