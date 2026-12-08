import 'package:auto_lead_pro/features/lead_detail/lead_detail_page.dart';
import 'package:auto_lead_pro/features/workboard/workboard_page.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/lead.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/lead_metrics.dart';
import 'package:auto_lead_pro/repositories/lead_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

AppUser user(AppRole r) => AppUser(id: 'me', email: '', name: 'Sample', roles: [RoleRow(r, 'c', 'b')]);

Map<String, dynamic> row({
  String status = 'New',
  String? headTc,
  String? called,
  String? remarks,
  String? assigned,
  String? assignedUser,
  String? headTcAssignedAt,
}) =>
    {
      'id': 'L', 'client_id': 'c', 'branch_id': 'b', 'name': 'N', 'phone': '9876543210', 'status': status,
      'source': 'Facebook', 'created_at': '2026-11-01T00:00:00Z', 'head_telecaller_id': headTc,
      'head_tc_called_at': called, 'remarks': remarks, 'assigned_to': assigned, 'assigned_user_id': assignedUser,
      'head_tc_assigned_at': headTcAssignedAt, 'picked_by': headTc,
    };

class FakeAuth extends AuthRepository {
  final AppUser u;
  FakeAuth(this.u);
  @override
  AppUser get me => u;
}

class ScreenRepo extends LeadRepository {
  final AppUser u;
  final Map<String, dynamic> r;
  final DateTime? lockedUntil;
  ScreenRepo(this.u, this.r, {this.lockedUntil}) : super(FakeAuth(u));
  var marked = 0;

  @override
  Future<LeadDetail> detail(String leadId) async {
    final lead = Lead.fromJson({...r, 'phone_visible': true});
    return LeadDetail(lead, const [], permissionsFor(u, r, headTcActive: true),
        otherCallerUntil: lockedUntil, headTc: headTcProgressFor(u, r, headTcActive: true));
  }

  @override
  Future<void> markFirstContact(String leadId) async {
    marked++;
    r['head_tc_called_at'] = '2026-12-05T10:00:00Z';
  }
}

void main() {
  final now = DateTime.utc(2026, 12, 5, 10);

  group('get_lead_lock_state', () {
    test('warns only about a live lock held by someone else', () {
      final later = '2026-12-05T10:01:00Z';
      expect(otherCallerUntil({'locked': true, 'locked_by': 'x', 'locked_until': later}, 'me', now), DateTime.parse(later));
      expect(otherCallerUntil({'locked': true, 'locked_by': 'me', 'locked_until': later}, 'me', now), isNull, reason: 'own lock');
      expect(otherCallerUntil({'locked': true, 'locked_by': 'x', 'locked_until': '2026-12-05T09:59:00Z'}, 'me', now), isNull,
          reason: 'expired');
      expect(otherCallerUntil(null, 'me', now), isNull, reason: 'the function returns null when nothing is locked');
      expect(otherCallerUntil({'locked': false}, 'me', now), isNull);
    });
  });

  group('Head Telecaller steps', () {
    final htc = user(AppRole.headTelecaller);

    test('only for a Head Telecaller in an active Head Telecaller branch, on an open lead', () {
      expect(headTcProgressFor(user(AppRole.telecaller), row(), headTcActive: true), isNull);
      expect(headTcProgressFor(user(AppRole.manager), row(), headTcActive: true), isNull);
      expect(headTcProgressFor(htc, row(), headTcActive: false), isNull);
      expect(headTcProgressFor(htc, row(status: 'Lost'), headTcActive: true), isNull);
      expect(headTcProgressFor(htc, row(), headTcActive: true), isNotNull);
    });

    test('assigning waits for first contact and the first remark, as the server requires', () {
      HeadTcProgress p(Map<String, dynamic> r) => headTcProgressFor(htc, r, headTcActive: true)!;
      expect(p(row(headTc: 'me')).canAssign, isFalse);
      expect(p(row(headTc: 'me')).assignBlocker, contains('Call or WhatsApp'));
      expect(p(row(headTc: 'me', called: 'x')).canAssign, isFalse);
      expect(p(row(headTc: 'me', called: 'x', remarks: '  ')).assignBlocker, contains('first remark'));
      expect(p(row(headTc: 'me', called: 'x', remarks: 'wants a test drive')).canAssign, isTrue);
      expect(p(row(headTc: 'me', assigned: 't1', headTcAssignedAt: 'x')).canAssign, isTrue, reason: 'reassign');
      expect(p(row(headTc: 'me', assignedUser: 't1')).assigned, isTrue);
    });

    test('another Head Telecaller\'s pick is shown, and cannot be worked', () {
      final p = headTcProgressFor(htc, row(headTc: 'other'), headTcActive: true)!;
      expect(p.pickedByOther, isTrue);
      expect(p.canMarkCalled, isFalse);
      expect(p.canAssign, isFalse);
    });

    test('"Mark first contact made" is offered until contact is logged', () {
      expect(headTcProgressFor(htc, row(headTc: 'me'), headTcActive: true)!.canMarkCalled, isTrue);
      expect(headTcProgressFor(htc, row(headTc: 'me', called: 'x'), headTcActive: true)!.canMarkCalled, isFalse);
      expect(headTcProgressFor(htc, row(), headTcActive: true)!.canMarkCalled, isFalse, reason: 'pick first');
    });

    test('the workboard has a "Waiting to assign" tile with its own list filter', () async {
      expect(tilesFor(htc).map((t) => t.metric), contains('htc_to_assign'));
      late Uri url;
      final c = SupabaseClient('https://x.supabase.co', 'k',
          httpClient: MockClient((q) async {
            url = q.url;
            return http.Response('[]', 200, request: q);
          }));
      await LeadMetrics.apply(c.from('leads').select('id'), 'htc_to_assign', htc, now);
      await c.dispose();
      final p = url.queryParametersAll;
      expect(p['head_telecaller_id'], ['eq.me']);
      expect(p['assigned_to'], ['is.null']);
      expect(p['assigned_user_id'], ['is.null']);
      expect(p['head_tc_assigned_at'], ['is.null']);
      expect(p['status']!.single, startsWith('not.in.'));
    });
  });

  group('lead page', () {
    Future<void> open(WidgetTester t, ScreenRepo r) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: RepositoryProvider<LeadRepository>.value(value: r, child: LeadDetailPage(leadId: 'L', user: r.u)),
      ));
      await t.pumpAndSettle();
    }

    Finder button(String label) => find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
    bool enabled(WidgetTester t, String label) => t.widget<ButtonStyleButton>(button(label)).enabled;

    testWidgets('Head Telecaller: steps shown, Assign held until contact and remark', (t) async {
      final r = ScreenRepo(user(AppRole.headTelecaller), row(headTc: 'me'));
      await open(t, r);

      expect(find.text('Call or WhatsApp the customer'), findsOneWidget);
      expect(enabled(t, 'Assign'), isFalse);

      await t.tap(find.text('Mark first contact made'));
      await t.pumpAndSettle();
      expect(r.marked, 1);
      expect(find.text('First contact logged'), findsWidgets);
      expect(find.text('Mark first contact made'), findsNothing);
      expect(enabled(t, 'Assign'), isFalse, reason: 'still needs the first remark');
    });

    testWidgets('Head Telecaller: a lead picked by another HTC says so', (t) async {
      await open(t, ScreenRepo(user(AppRole.headTelecaller), row(headTc: 'other')));
      expect(find.text('Another Head Telecaller already picked this lead.'), findsOneWidget);
    });

    testWidgets('someone else calling: warning shown and Call is off', (t) async {
      final r = ScreenRepo(user(AppRole.telecaller), row(assigned: 'me'), lockedUntil: DateTime.utc(2026, 12, 5, 10, 1));
      await open(t, r);
      expect(find.text('Someone else is calling this lead'), findsOneWidget);
      expect(enabled(t, 'Call'), isFalse);
    });

    testWidgets('no lock: no warning and Call is on', (t) async {
      await open(t, ScreenRepo(user(AppRole.telecaller), row(assigned: 'me')));
      expect(find.text('Someone else is calling this lead'), findsNothing);
      expect(enabled(t, 'Call'), isTrue);
    });
  });
}
