import 'dart:async';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/features/call/app_call_page.dart';
import 'package:auto_lead_pro/features/call/call_line.dart';
import 'package:auto_lead_pro/features/lead_detail/sheets.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/lead.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/lead_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeAuth extends AuthRepository {
  @override
  AppUser get me => const AppUser(id: 'me', email: '', name: 'Sample', roles: [RoleRow(AppRole.telecaller, 'c', 'b')]);
}

const passJson = {
  'url': 'wss://calls.example.com',
  'room': 'crm-A1',
  'call_attempt_id': 'A1',
  'staff_token': 'staff-pass',
  'customer_token': 'customer-pass',
};

Lead sampleLead() => Lead.fromJson({
      'id': 'L',
      'client_id': 'c',
      'branch_id': 'b',
      'name': 'Sample Customer',
      'phone': '9876543210',
      'status': 'New',
      'source': 'Facebook',
      'assigned_to': 'me',
      'created_at': '2026-11-01T00:00:00Z',
    });

class FakeLine implements CallLine {
  final controller = StreamController<LineEvent>.broadcast();
  CallPass? connectedWith;
  AppException? refuse;
  var hangUps = 0;
  bool? muted, speaker;
  @override
  Stream<LineEvent> get events => controller.stream;
  @override
  Future<void> connect(CallPass pass) async {
    if (refuse != null) throw refuse!;
    connectedWith = pass;
  }

  @override
  Future<void> setMuted(bool m) async => muted = m;
  @override
  Future<void> setSpeaker(bool on) async => speaker = on;
  @override
  Future<void> hangUp() async => hangUps++;
}

class ScreenRepo extends LeadRepository {
  ScreenRepo() : super(FakeAuth());
  String? refusal;
  final ended = <String>[];
  @override
  Future<CallPass> startAppCall(String leadId) async =>
      refusal != null ? throw AppException(refusal!) : CallPass.fromJson(passJson);
  @override
  Future<void> endAppCall(String attemptId) async => ended.add(attemptId);
}

class SavingRepo extends LeadRepository {
  SavingRepo() : super(FakeAuth());
  int? savedDuration = -1;
  @override
  Future<bool> logCall({
    required Lead lead,
    required String outcome,
    required String remarks,
    DateTime? nextFollowup,
    int? durationSec,
    String? model,
    String? paymentType,
    String? temperature,
  }) async {
    savedDuration = durationSec;
    return false;
  }
}

void main() {
  Future<(Future<int?>, FakeLine, ScreenRepo)> open(WidgetTester t, {String? refusal, AppException? lineRefuses}) async {
    final line = FakeLine()..refuse = lineRefuses;
    final repo = ScreenRepo()..refusal = refusal;
    late Future<int?> result;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => result = Navigator.of(context)
                .push<int>(MaterialPageRoute(builder: (_) => AppCallPage(lead: sampleLead(), repo: repo, line: line))),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    return (result, line, repo);
  }

  testWidgets('joins with the staff pass, talks, then ends the room once and reports the talk time', (t) async {
    final (result, line, repo) = await open(t);
    expect(line.connectedWith?.staffToken, 'staff-pass');
    expect(find.textContaining('Waiting for the customer'), findsOneWidget);
    expect(find.text('This call is recorded.'), findsOneWidget);

    line.controller.add(LineEvent.otherJoined);
    await t.pump();
    await t.pump();
    expect(find.textContaining('In call'), findsOneWidget);

    await t.tap(find.byTooltip('Mute'));
    await t.pump();
    expect(line.muted, isTrue);
    await t.tap(find.byTooltip('Speaker on'));
    await t.pump();
    expect(line.speaker, isTrue);

    await t.tap(find.text('End call'));
    await t.pumpAndSettle();
    expect(line.hangUps, 1);
    expect(repo.ended, ['A1']);
    expect(await result, isNotNull, reason: 'a started call always leads to the result form');
  });

  testWidgets('the customer hanging up ends the call for staff too, once', (t) async {
    final (result, line, repo) = await open(t);
    line.controller.add(LineEvent.otherJoined);
    await t.pump();
    line.controller.add(LineEvent.otherLeft);
    line.controller.add(LineEvent.dropped); // the room closing right after
    await t.pumpAndSettle();
    expect(repo.ended, ['A1']);
    expect(line.hangUps, 1);
    expect(await result, isNotNull);
  });

  testWidgets('End before anyone joined: talk time 0, still a started call', (t) async {
    final (result, _, repo) = await open(t);
    await t.tap(find.text('End call'));
    await t.pumpAndSettle();
    expect(repo.ended, ['A1']);
    expect(await result, 0);
  });

  testWidgets('a dropped connection says so and still opens the result form', (t) async {
    final (result, line, _) = await open(t);
    line.controller.add(LineEvent.otherJoined);
    await t.pump();
    line.controller.add(LineEvent.dropped);
    await t.pump();
    expect(find.text('The call was disconnected.'), findsWidgets);
    await t.pumpAndSettle();
    expect(await result, isNotNull);
  });

  testWidgets('a refused start shows the reason and never opens the result form', (t) async {
    final (result, line, repo) = await open(t, refusal: 'Someone else is calling this lead right now.');
    expect(find.text('Someone else is calling this lead right now.'), findsOneWidget);
    expect(line.connectedWith, isNull);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(await result, isNull);
    expect(repo.ended, isEmpty);
  });

  testWidgets('microphone refused after the room was opened: the room is closed, no result form', (t) async {
    final (result, _, repo) =
        await open(t, lineRefuses: const AppException('Allow microphone access in Settings to make app calls.'));
    expect(find.text('Allow microphone access in Settings to make app calls.'), findsOneWidget);
    expect(repo.ended, ['A1'], reason: 'the server room must not stay open');
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(await result, isNull);
  });

  testWidgets('the testing join-pass button is not there in normal builds', (t) async {
    await open(t);
    expect(find.textContaining('Copy customer join pass'), findsNothing);
  });

  group('call result form after an app call', () {
    Future<SavingRepo> fill(WidgetTester t, {int? talkSeconds}) async {
      t.view.physicalSize = const Size(412, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final repo = SavingRepo();
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showModalBottomSheet<bool>(
                    context: c,
                    isScrollControlled: true,
                    builder: (_) => CallOutcomeSheet(lead: sampleLead(), repo: repo, talkSeconds: talkSeconds)),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      return repo;
    }

    Future<void> save(WidgetTester t) async {
      await t.tap(find.text('Outcome *'));
      await t.pumpAndSettle();
      await t.tap(find.text('Call Back Later').last);
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField, 'Remarks * (at least 3 characters)'), 'Talked in the app');
      await t.tap(find.widgetWithText(FilledButton, 'Save'));
      await t.pumpAndSettle();
    }

    testWidgets('the measured talk time is saved and the typed duration is hidden', (t) async {
      final repo = await fill(t, talkSeconds: 95);
      expect(find.text('Duration in minutes (optional)'), findsNothing);
      await save(t);
      expect(repo.savedDuration, 95);
    });

    testWidgets('after a SIM call the typed duration stays', (t) async {
      final repo = await fill(t);
      expect(find.text('Duration in minutes (optional)'), findsOneWidget);
      await save(t);
      expect(repo.savedDuration, isNull);
    });
  });
}
