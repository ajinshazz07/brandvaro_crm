// The three count rules the brief asks to be locked in as tests, taken from
// the web's src/lib/pickPool.ts (and its tests) and Dashboard.tsx:
//  - telecaller Pending: own, uncontacted, no future follow-up;
//  - Pick pool: nobody owns it, created in the last 30 days;
//  - sales: counted by converted_at, never by created_at.
import 'package:auto_lead_pro/core/utils/lead_rules.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/repositories/lead_metrics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

AppUser user(AppRole r) => AppUser(id: 'me', email: '', name: 'A', roles: [RoleRow(r, 'c', 'b')], bdmClientIds: const ['x']);

// 11:30 IST on 1 Dec 2026.
final now = DateTime.utc(2026, 12, 1, 6);

/// The query a metric sends, as PostgREST parameters.
Future<Map<String, List<String>>> paramsFor(AppRole r, String metric) async {
  late Uri url;
  final c = SupabaseClient('https://x.supabase.co', 'k',
      httpClient: MockClient((q) async {
        url = q.url;
        return http.Response('[]', 200, request: q);
      }));
  await LeadMetrics.apply(c.from('leads').select('id'), metric, user(r), now);
  await c.dispose();
  return url.queryParametersAll;
}

String terminalFilter() => 'not.in.(${terminalStatuses.map((s) => '"$s"').join(',')})';

void main() {
  group('telecaller Pending', () {
    late Map<String, List<String>> p;
    setUpAll(() async => p = await paramsFor(AppRole.telecaller, 'my_pending'));

    test('only leads the telecaller owns (assigned or picked)', () {
      expect(p['or'], contains('(assigned_to.eq.me,picked_by.eq.me)'));
    });

    test('only leads not yet contacted', () {
      expect(p['first_response_mins'], ['is.null']);
      expect(p['or'], contains('(call_attempts.is.null,call_attempts.eq.0)'));
    });

    test('no future follow-up: none, or already due', () {
      expect(p['or'], contains('(next_followup.is.null,next_followup.lte.${now.toIso8601String()})'));
    });

    test('closed leads are never pending', () {
      expect(p['status'], [terminalFilter()]);
    });

    test('the branch pool is not counted as Pending', () {
      expect(p['picked_by'], isNull);
      expect(p['assigned_to'], isNull);
    });
  });

  group('Pick pool', () {
    late Map<String, List<String>> p;
    setUpAll(() async => p = await paramsFor(AppRole.telecaller, 'pool'));

    test('nobody owns the lead', () {
      for (final f in ['picked_by', 'assigned_to', 'assigned_user_id', 'head_telecaller_id']) {
        expect(p[f], ['is.null'], reason: f);
      }
    });

    test('created in the last 30 days, same floor as the web', () {
      final floor = now.subtract(const Duration(days: 30));
      expect(p['created_at'], ['gte.${floor.toIso8601String()}']);
      // The web's own examples: 29 days old is in, 31 days old is out.
      expect(now.subtract(const Duration(days: 29)).isBefore(floor), isFalse);
      expect(now.subtract(const Duration(days: 31)).isBefore(floor), isTrue);
    });

    test('no closed lead is offered, because the server refuses to pick one', () {
      // pick_lead raises lead_is_terminal for all six (is_terminal_status).
      // The web's badge only leaves out Sale Closed and Lost, so it can show
      // leads that fail when picked; the app deliberately does not copy that
      // (owner decision, 8 Dec 2026).
      expect(terminalStatuses, {'Sale Closed', 'Lost', 'Not Interested', 'No Response', 'Invalid', 'Duplicate'});
      expect(p['status'], [terminalFilter()]);
    });

    test('the badge and the list use the same filter', () async {
      // The dashboard badge counts and the Leads page lists through this one
      // function, so asking twice must give the identical query.
      expect(await paramsFor(AppRole.telecaller, 'pool'), p);
    });
  });

  group('sales counted by converted_at', () {
    final monthStart = istMonthStart(now).toUtc().toIso8601String();

    test('dealership sales this month: Sale Closed, by conversion date', () async {
      final p = await paramsFor(AppRole.owner, 'sales_month');
      expect(p['status'], ['eq.Sale Closed']);
      expect(p['converted_at'], ['gte.$monthStart']);
      expect(p['created_at'], isNull);
    });

    test('the month starts at midnight India time', () {
      expect(monthStart, '2026-11-30T18:30:00.000Z');
    });

    test('my sales this month: closed by me, by conversion date', () async {
      final p = await paramsFor(AppRole.telecaller, 'my_sales_month');
      expect(p['closed_by'], ['eq.me']);
      expect(p['converted_at'], ['gte.$monthStart']);
      expect(p['created_at'], isNull);
    });

    test('a Head Telecaller gets credit through closed_head_telecaller_id', () async {
      final p = await paramsFor(AppRole.headTelecaller, 'sales_month');
      expect(p['closed_head_telecaller_id'], ['eq.me']);
      expect(p['converted_at'], ['gte.$monthStart']);
      expect(p['created_at'], isNull);
    });
  });
}
