import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/core/config/supabase_config.dart';
import 'package:auto_lead_pro/core/utils/lead_rules.dart';
import 'package:auto_lead_pro/main.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/lead_repository.dart';
import 'package:flutter_test/flutter_test.dart';

AppUser user(AppRole role) => AppUser(id: 'me', email: 'a@b.c', name: 'A', roles: [RoleRow(role, 'c', 'b')]);

Map<String, dynamic> lead({String status = 'New', String? assigned, String? picked, String? headTc}) => {
      'status': status, 'branch_id': 'b', 'assigned_to': assigned, 'picked_by': picked,
      'head_telecaller_id': headTc, 'head_tc_assigned_at': null,
    };

void main() {
  test('India day and month boundaries', () {
    final t = DateTime.utc(2026, 11, 30, 19); // 1 Dec 00:30 in India
    expect(istDayStart(t), DateTime.utc(2026, 11, 30, 18, 30));
    expect(istMonthStart(t), DateTime.utc(2026, 11, 30, 18, 30));
    expect(istDate(t), '2026-12-01');
    expect(istTime(t), '00:30:00');
    expect(tomorrowTenIst(t), DateTime.utc(2026, 12, 2, 4, 30));
  });

  test('follow-ups are moved into showroom hours', () {
    expect(toBusinessHours(DateTime.utc(2026, 12, 1, 1)), DateTime.utc(2026, 12, 1, 3, 30));
    expect(toBusinessHours(DateTime.utc(2026, 12, 1, 14)), DateTime.utc(2026, 12, 2, 3, 30));
    expect(toBusinessHours(DateTime.utc(2026, 12, 1, 13, 30)), DateTime.utc(2026, 12, 1, 13, 30));
  });

  test('follow-up must be in the future and within a year', () {
    final now = DateTime(2026, 12, 1);
    expect(followupProblem(DateTime(2026, 11, 30), now), isNotNull);
    expect(followupProblem(DateTime(2028, 1, 1), now), isNotNull);
    expect(followupProblem(DateTime(2026, 12, 2), now), isNull);
  });

  test('temperature follows the call', () {
    expect(classifyTemperature('interested in it', 'Connected', 'Contacted'), 'Hot');
    expect(classifyTemperature('not interested', 'Connected', 'Contacted'), 'Cold');
    expect(classifyTemperature('ok', 'Busy', 'Hot'), 'Cold');
    expect(classifyTemperature('ok', 'Call Back Later', 'New'), 'Warm');
    expect(classifyTemperature('spoke', 'Connected', 'New'), isNull);
  });

  test('closure remarks', () {
    expect(closureRemark('Vehicle Delivered', ''), 'Vehicle Delivered');
    expect(() => closureRemark('Other', ''), throwsFormatException);
    expect(() => closureRemark('Vehicle Delivered', 'wrong number'), throwsFormatException);
  });

  test('phone is masked unless the telecaller owns the lead', () {
    expect(maskPhone('+917510788794'), '+91 XXXXX 8794');
    expect(canSeePhone(user(AppRole.telecaller), lead()), isFalse);
    expect(canSeePhone(user(AppRole.telecaller), lead(assigned: 'me')), isTrue);
    expect(canSeePhone(user(AppRole.manager), lead(assigned: 'x')), isTrue);
  });

  test('WhatsApp number gets 91 when it has only 10 digits', () {
    expect(whatsAppNumber('9000000102'), '919000000102');
    expect(whatsAppNumber('90000 00102'), '919000000102');
    expect(whatsAppNumber('+91 90000 00102'), '919000000102');
    expect(whatsAppNumber('919000000102'), '919000000102');
    expect(whatsAppNumber('+44 20 7946 0958'), '442079460958');
    expect(whatsAppNumber(null), '');
  });

  test('search text cannot change the filter', () {
    expect(cleanSearch('a,id.eq.1)%*'), 'a id.eq.1');
  });

  test('buttons follow ownership', () {
    final tc = user(AppRole.telecaller);
    expect(permissionsFor(tc, lead(), headTcActive: false).pick, isTrue);
    expect(permissionsFor(tc, lead(), headTcActive: true).pick, isFalse);
    expect(permissionsFor(tc, lead(assigned: 'x'), headTcActive: false).work, isFalse);
    expect(permissionsFor(tc, lead(assigned: 'me'), headTcActive: false).work, isTrue);
    final head = user(AppRole.headTelecaller);
    expect(permissionsFor(head, lead(), headTcActive: true).work, isFalse);
    expect(permissionsFor(head, lead(headTc: 'me'), headTcActive: true).work, isTrue);
    final m = user(AppRole.manager);
    expect(permissionsFor(m, lead(status: 'Lost'), headTcActive: false).reopen, isTrue);
    expect(permissionsFor(m, lead(status: 'Sale Closed'), headTcActive: false).reopen, isFalse);
    expect(permissionsFor(user(AppRole.viewer), lead(assigned: 'me'), headTcActive: false).work, isFalse);
  });

  test('nobody can move a lead to another branch until it is confirmed', () {
    for (final r in AppRole.values) {
      expect(permissionsFor(user(r), lead(), headTcActive: false).route, isFalse, reason: r.name);
    }
    expect(LeadRepository(AuthRepository()).route('l', 'b'), throwsA(isA<AppException>()));
  });

  test('role priority equals the web', () {
    final u = AppUser(id: '1', email: '', name: '', roles: const [
      RoleRow(AppRole.bdm, null, null), RoleRow(AppRole.owner, 'c', null),
    ]);
    expect(u.topRole, AppRole.owner);
  });

  test('configuration is checked, secret keys refused', () {
    expect(SupabaseConfig.problem(url: '', key: ''), isNotNull);
    expect(SupabaseConfig.problem(url: 'https://x.supabase.co', key: 'sb_publishable_x'), isNull);
    expect(SupabaseConfig.problem(url: 'https://x.supabase.co', key: 'sb_secret_x'), isNotNull);
    expect(SupabaseConfig.isSecretKey('h.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.s'), isTrue);
    expect(SupabaseConfig.isSecretKey('h.eyJyb2xlIjoiYW5vbiJ9.s'), isFalse);
  });

  test('database codes become readable', () {
    expect(friendlyDbError('P0001', 'lead_is_terminal'), 'This lead is already closed.');
    expect(friendlyDbError('42501', 'x'), contains('permission'));
    // Faults found on the live server (5 Dec 2026): never show database text.
    for (final (code, msg) in [
      ('42702', 'column reference "bookings_mtd" is ambiguous'),
      ('23514', 'new row for relation "lead_ownership_events" violates check constraint "lead_ownership_events_action_check"'),
    ]) {
      final shown = friendlyDbError(code, msg);
      expect(shown, isNot(contains('relation')));
      expect(shown, isNot(contains('column')));
      expect(shown, contains('Nothing was changed'));
    }
  });

  testWidgets('missing settings show a message', (tester) async {
    await tester.pumpWidget(const StartupErrorApp(message: 'Supabase settings are missing.'));
    expect(find.textContaining('missing'), findsOneWidget);
  });
}
