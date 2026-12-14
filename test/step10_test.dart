import 'dart:convert';
import 'dart:io';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/features/lead_detail/sheets.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/lead.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/lead_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FakeAuth extends AuthRepository {
  @override
  AppUser get me => const AppUser(id: 'me', email: '', name: 'Sample', roles: [RoleRow(AppRole.telecaller, 'c', 'b')]);
}

class Mem extends GotrueAsyncStorage {
  const Mem();
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> setItem({required String key, required String value}) async {}
  @override
  Future<void> removeItem({required String key}) async {}
}

/// A tiny in-memory server for one lead.
late Map<String, dynamic> lead;
late List<Map<String, dynamic>> activity, followups;
var leadPatches = 0;
var seq = 0;

/// Cut the connection on the first request that matches, before or after
/// the server has applied it.
String? failOn;
var failAfterApply = false;

http.Response j(Object? o, http.Request r, [int code = 200]) =>
    http.Response(jsonEncode(o), code, headers: {'content-type': 'application/json'}, request: r);

Object? handle(http.Request r) {
  final p = r.url.path, m = r.method;
  if (p.endsWith('/acquire_call_lock')) return {'ok': true, 'attempt_id': 'A'};
  if (p.endsWith('/call_attempts')) {
    return m == 'PATCH' && r.url.query.contains('id=eq.A') ? [{'id': 'A'}] : [];
  }
  if (p.endsWith('/leads')) {
    if (m == 'PATCH') {
      lead.addAll(Map<String, dynamic>.from(jsonDecode(r.body) as Map));
      leadPatches++;
      return [
        {'id': 'L'}
      ];
    }
    return lead;
  }
  if (p.endsWith('/lead_activity')) {
    if (m == 'POST') {
      activity.add({...Map<String, dynamic>.from(jsonDecode(r.body) as Map), 'created_at': DateTime.now().toUtc().toIso8601String()});
      return null;
    }
    return [
      for (final a in activity)
        if (a['kind'] == 'call_logged') {'text': a['text']}
    ];
  }
  if (p.endsWith('/lead_follow_ups')) {
    if (m == 'POST') {
      followups.add({
        ...Map<String, dynamic>.from(jsonDecode(r.body) as Map),
        'id': 'F${++seq}',
        'created_at': DateTime.now().toUtc().add(Duration(milliseconds: seq)).toIso8601String(),
      });
      return null;
    }
    if (m == 'PATCH') {
      final body = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
      final q = r.url.query;
      for (final f in followups) {
        if (q.contains(f['id'] as String)) f.addAll(body);
      }
      return null;
    }
    final pending = followups.where((f) => f['status'] == 'pending').toList()
      ..sort((a, b) => (b['created_at'] as String).compareTo(a['created_at'] as String));
    return pending;
  }
  return [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LeadRepository repo;

  setUpAll(() async {
    await Supabase.initialize(
        url: 'https://x.supabase.co',
        publishableKey: 'k',
        httpClient: MockClient((r) async {
          final key = '${r.method} ${r.url.path.split('/').last}';
          final cut = failOn != null && key == failOn;
          if (cut && !failAfterApply) {
            failOn = null;
            throw const SocketException('no network');
          }
          final body = handle(r);
          if (cut) {
            failOn = null;
            throw const SocketException('reply lost');
          }
          return body == null ? http.Response('', 201, request: r) : j(body, r);
        }),
        authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), pkceAsyncStorage: Mem(), detectSessionInUri: false));
    repo = LeadRepository(FakeAuth());
  });

  setUp(() {
    // The repository keeps the open call attempt on the phone.
    SharedPreferences.setMockInitialValues({});
    lead = {
      'id': 'L',
      'client_id': 'c',
      'branch_id': 'b',
      'name': 'N',
      'phone': '1',
      'status': 'New',
      'source': 'Facebook',
      'assigned_to': 'me',
      'created_at': '2026-11-01T00:00:00Z',
      'call_attempts': 0,
      'remarks': null,
      'last_action_at': null,
    };
    activity = [];
    followups = [
      {
        'id': 'OLD',
        'status': 'pending',
        'due_at': '2026-11-02T05:00:00Z',
        'created_at': '2026-11-01T00:00:00Z',
        'source': 'manual',
        'created_by_user_id': 'x'
      },
    ];
    leadPatches = 0;
    failOn = null;
    failAfterApply = false;
  });

  Future<CallSave> partly() async {
    try {
      await repo.logCall(lead: Lead.fromJson(lead), outcome: 'Call Back Later', remarks: 'Asked to call tomorrow');
      fail('expected a partial save');
    } on PartialCallSave catch (e) {
      return e.save;
    }
  }

  void expectWholeOnce() {
    expect(activity.where((a) => a['kind'] == 'call_logged'), hasLength(1));
    expect(lead['call_attempts'], 1);
    expect(lead['status'], 'New'); // Call Back Later is not a contact
    expect(lead['remarks'], 'Asked to call tomorrow');
    final made = followups.where((f) => f['source'] == 'call_outcome').toList();
    expect(made, hasLength(1));
    expect(made.single['status'], 'pending');
    expect(followups.firstWhere((f) => f['id'] == 'OLD')['status'], 'superseded');
  }

  test('a normal save does every step once', () async {
    expect(await repo.logCall(lead: Lead.fromJson(lead), outcome: 'Call Back Later', remarks: 'Asked to call tomorrow'), isFalse);
    expectWholeOnce();
  });

  test('nothing is resumable when the call itself fails', () async {
    failOn = 'PATCH call_attempts';
    await expectLater(
      repo.logCall(lead: Lead.fromJson(lead), outcome: 'Call Back Later', remarks: 'Asked to call tomorrow'),
      throwsA(allOf(isA<AppException>(), isNot(isA<PartialCallSave>()))),
    );
  });

  for (final after in [false, true]) {
    final how = after ? 'saved but the reply was lost' : 'not saved';
    for (final (step, cut) in [
      ('timeline', 'POST lead_activity'),
      ('lead', 'PATCH leads'),
      ('new follow-up', 'POST lead_follow_ups'),
      ('closing old follow-ups', 'PATCH lead_follow_ups'),
    ]) {
      test('drop at $step ($how): Finish saving completes it once', () async {
        failOn = cut;
        failAfterApply = after;
        final save = await partly();
        expect(save.complete, isFalse);
        expect(save.missing, isNotEmpty);
        await repo.finishCall(save);
        expect(save.complete, isTrue);
        expectWholeOnce();
      });
    }
  }

  test('a second failure while finishing stays resumable', () async {
    failOn = 'POST lead_activity';
    final save = await partly();
    failOn = 'PATCH leads';
    await expectLater(repo.finishCall(save), throwsA(isA<PartialCallSave>()));
    expect(save.timelineDone, isTrue);
    expect(save.leadDone, isFalse);
    await repo.finishCall(save);
    expectWholeOnce();
  });

  test('missing steps in plain words', () {
    final s = CallSave(lead: Lead.fromJson(lead), outcome: 'Busy', text: 'x', next: DateTime(2027), at: DateTime(2026));
    expect(s.missing, ['the timeline entry', 'the lead status and remarks', 'the next follow-up']);
    s.timelineDone = s.leadDone = true;
    expect(s.missing, ['the next follow-up']);
  });

  testWidgets('the sheet offers Finish saving, then closes', (t) async {
    t.view.physicalSize = const Size(412, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Object? popped = 'open';
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: Builder(
        builder: (c) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () async => popped = await showModalBottomSheet<bool>(
                  context: c, isScrollControlled: true, builder: (_) => CallOutcomeSheet(lead: Lead.fromJson(lead), repo: repo)),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.text('Outcome *'));
    await t.pumpAndSettle();
    await t.tap(find.text('Call Back Later').last);
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Remarks * (at least 3 characters)'), 'Asked to call tomorrow');
    failOn = 'PATCH leads';
    await t.tap(find.widgetWithText(FilledButton, 'Save'));
    await t.pumpAndSettle();
    expect(find.textContaining('The call was saved, but not the lead status and remarks'), findsOneWidget);
    expect(find.text('Finish saving the call'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Finish saving'));
    await t.pumpAndSettle();
    expect(popped, isFalse);
    expectWholeOnce();
  });
}
