import 'dart:convert';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/features/lead_detail/lead_detail_page.dart';
import 'package:auto_lead_pro/features/lead_detail/lead_share.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/lead.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/lead_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const me = AppUser(id: 'me', email: '', name: 'Sample', roles: [RoleRow(AppRole.telecaller, 'c', 'b')]);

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

// ---- A tiny server: one lead, its call attempts and the call lock. ----

/// Unsubmitted attempts, by id, and who owns them.
late Map<String, String> openAttempts;

/// Someone else holds the call lock right now.
var otherHoldsLock = false;
var lockCalls = 0;
var seq = 0;
late List<String> submittedTo;

Object? handle(http.Request r) {
  final p = r.url.path, m = r.method, q = Uri.decodeQueryComponent(r.url.query);
  if (p.endsWith('/acquire_call_lock')) {
    lockCalls++;
    if (otherHoldsLock) return {'ok': false, 'reason': 'locked_by_other'};
    final mine = openAttempts.entries.where((e) => e.value == 'me').map((e) => e.key).firstOrNull;
    final id = mine ?? 'A${++seq}';
    openAttempts[id] = 'me';
    return {'ok': true, 'attempt_id': id};
  }
  if (p.endsWith('/branch_has_active_head_tc')) return false;
  if (p.endsWith('/call_attempts')) {
    if (m != 'PATCH') return [];
    // Only an open attempt of this user, matching every filter, is updated.
    final hit = openAttempts.entries.where((e) =>
        q.contains('id=eq.${e.key}') && q.contains('staff_id=eq.${e.value}') && q.contains('submitted_at=is.null'));
    if (hit.isEmpty) return [];
    final id = hit.first.key;
    openAttempts.remove(id);
    submittedTo.add(id);
    return [
      {'id': id}
    ];
  }
  if (p.endsWith('/leads')) {
    if (m == 'PATCH') {
      return [
        {'id': 'L'}
      ];
    }
    return {
      'id': 'L',
      'client_id': 'c',
      'branch_id': 'b',
      'name': 'N',
      'phone': '9876543210',
      'status': 'New',
      'source': 'Facebook',
      'assigned_to': 'me',
      'created_at': '2026-11-01T00:00:00Z',
      'call_attempts': 0,
    };
  }
  if (r.method == 'POST') return null;
  return [];
}

Lead sampleLead() => Lead.fromJson({
      'id': 'L',
      'client_id': 'c',
      'branch_id': 'b',
      'name': 'N',
      'phone': '9876543210',
      'phone_visible': true,
      'status': 'New',
      'source': 'Facebook',
      'assigned_to': 'me',
      'created_at': '2026-11-01T00:00:00Z',
    });

// ---- A repository stand-in for the screen test. ----

class ScreenRepo extends LeadRepository {
  ScreenRepo() : super(FakeAuth());
  var loads = 0;
  var pickable = true;
  String? callRefusal;

  @override
  Future<LeadDetail> detail(String leadId) async {
    loads++;
    return LeadDetail(
      sampleLead(),
      const [],
      LeadPermissions(work: true, pick: pickable, assign: false, route: false, reopen: false),
    );
  }

  @override
  Future<void> pick(String leadId) async {
    pickable = false; // someone else got it first
    throw const AppException('This lead is already assigned to someone.');
  }

  @override
  Future<String> startCall(String leadId) async => throw AppException(callRefusal!);

  var whatsAppTaps = 0;
  @override
  Future<void> whatsAppClicked(String leadId) async => whatsAppTaps++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LeadRepository repo;

  setUpAll(() async {
    await Supabase.initialize(
        url: 'https://x.supabase.co',
        publishableKey: 'k',
        httpClient: MockClient((r) async {
          final body = handle(r);
          return body == null
              ? http.Response('', 201, request: r)
              : http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'}, request: r);
        }),
        authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), pkceAsyncStorage: Mem(), detectSessionInUri: false));
  });

  setUp(() {
    repo = LeadRepository(FakeAuth());
    openAttempts = {};
    otherHoldsLock = false;
    lockCalls = 0;
    submittedTo = [];
  });

  group('saving a call outcome', () {
    test('goes to the call the Call button opened, even if someone else holds the lock now', () async {
      await repo.startCall('L');
      final opened = openAttempts.keys.single;
      // Our 90-second lock ran out mid-call and a manager tapped Call.
      otherHoldsLock = true;

      await repo.logCall(lead: sampleLead(), outcome: 'Not Answered', remarks: 'rang, no answer');

      expect(submittedTo, [opened]);
      expect(lockCalls, 1, reason: 'saving must not ask for the lock again');
    });

    test('without a Call tap it takes the lock, as before', () async {
      await repo.logCall(lead: sampleLead(), outcome: 'Not Answered', remarks: 'rang, no answer');
      expect(lockCalls, 1);
      expect(submittedTo, hasLength(1));
    });

    test('without a Call tap, someone else calling still blocks the save', () async {
      otherHoldsLock = true;
      await expectLater(
        repo.logCall(lead: sampleLead(), outcome: 'Not Answered', remarks: 'rang, no answer'),
        throwsA(isA<AppException>().having((e) => e.message, 'message', contains('Someone else is calling'))),
      );
      expect(submittedTo, isEmpty);
    });

    test('if the opened call was closed meanwhile, a new one is used', () async {
      await repo.startCall('L');
      openAttempts.clear(); // closed elsewhere, e.g. by another save on this lead

      await repo.logCall(lead: sampleLead(), outcome: 'Not Answered', remarks: 'rang, no answer');

      expect(lockCalls, 2);
      expect(submittedTo, hasLength(1));
    });

    test('the opened call is used once: the next save takes the lock again', () async {
      await repo.startCall('L');
      await repo.logCall(lead: sampleLead(), outcome: 'Not Answered', remarks: 'rang, no answer');
      await repo.logCall(lead: sampleLead(), outcome: 'Busy', remarks: 'line busy now');
      expect(lockCalls, 2);
      expect(submittedTo, hasLength(2));
      expect(submittedTo.toSet(), hasLength(2), reason: 'two saves, two different attempts');
    });
  });

  group('lead page after a refused action', () {
    Future<ScreenRepo> open(WidgetTester t) async {
      final r = ScreenRepo();
      await t.pumpWidget(MaterialApp(
        home: RepositoryProvider<LeadRepository>.value(value: r, child: const LeadDetailPage(leadId: 'L', user: me)),
      ));
      await t.pumpAndSettle();
      return r;
    }

    testWidgets('a pick conflict shows the reason and refreshes the lead', (t) async {
      final r = await open(t);
      expect(find.text('Pick this lead'), findsOneWidget);

      await t.tap(find.text('Pick this lead'));
      await t.pumpAndSettle();

      expect(find.text('This lead is already assigned to someone.'), findsOneWidget);
      expect(r.loads, 2);
      expect(find.text('Pick this lead'), findsNothing, reason: 'the stale Pick button must go');
    });

    testWidgets('a refused call shows the reason and refreshes the lead', (t) async {
      final r = await open(t);
      r.callRefusal = 'Someone else is calling this lead right now.';

      await t.tap(find.text('Call'));
      await t.pumpAndSettle();

      expect(find.text('Someone else is calling this lead right now.'), findsOneWidget);
      expect(r.loads, 2);
    });
  });

  group('Share button', () {
    testWidgets('shares the lead summary through the phone\'s share sheet', (t) async {
      final shared = <String>[];
      final before = shareLeadText;
      shareLeadText = (text, subject) async => shared.add('$subject|$text');
      addTearDown(() => shareLeadText = before);

      final r = ScreenRepo();
      await t.pumpWidget(MaterialApp(
        home: RepositoryProvider<LeadRepository>.value(value: r, child: const LeadDetailPage(leadId: 'L', user: me)),
      ));
      await t.pumpAndSettle();

      await t.tap(find.byTooltip('Share lead'));
      await t.pumpAndSettle();

      expect(shared, hasLength(1));
      expect(shared.single, startsWith('Lead: ${sampleLead().name}|'));
      expect(shared.single, contains(leadShareText(sampleLead())));
      expect(r.loads, 1, reason: 'sharing saves nothing, so nothing to reload');
    });
  });

  group('WhatsApp button', () {
    testWidgets('logs the tap and reloads, so the timeline shows it at once', (t) async {
      // No app on this "phone" can open the link.
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (_) async => false);
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, null));
      final r = ScreenRepo();
      await t.pumpWidget(MaterialApp(
        home: RepositoryProvider<LeadRepository>.value(value: r, child: const LeadDetailPage(leadId: 'L', user: me)),
      ));
      await t.pumpAndSettle();

      await t.tap(find.text('WhatsApp'));
      await t.pumpAndSettle();

      expect(r.whatsAppTaps, 1);
      expect(r.loads, 2, reason: 'the new timeline entry must appear without reopening the lead');
      // The user is told; nothing crashes.
      expect(find.text('Could not open WhatsApp on this phone.'), findsOneWidget);
    });
  });
}
