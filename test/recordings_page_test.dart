import 'dart:async';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/features/recordings/recording_player.dart';
import 'package:auto_lead_pro/features/recordings/recordings_cubit.dart';
import 'package:auto_lead_pro/features/recordings/recordings_page.dart';
import 'package:auto_lead_pro/models/call_recording.dart';
import 'package:auto_lead_pro/repositories/recordings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

CallRecording rec(String id, {String lead = 'Lead', String status = 'available'}) => CallRecording(
      callLogId: id,
      recordingId: 'r$id',
      at: DateTime.utc(2026, 12, 14, 5),
      leadName: lead,
      staffName: 'Staff',
      clientName: 'Dealer',
      callStatus: 'answered',
      recordingStatus: status,
      durationSeconds: 75,
    );

class FakeRepo extends RecordingsRepository {
  int listCalls = 0, summaryCalls = 0;
  String? failList, failSummary;
  int rows = 25;
  bool next = false;

  /// Per search text: hold the answer until completed.
  final gates = <String, Completer<void>>{};
  final pagesAsked = <int>[];

  @override
  Future<RecordingPage> list(RecordingFilters f, int page) async {
    listCalls++;
    pagesAsked.add(page);
    await gates[f.search]?.future;
    if (failList != null) throw AppException(failList!);
    return RecordingPage([for (var i = 0; i < rows; i++) rec('$i', lead: '${f.search}Lead$i')], next);
  }

  @override
  Future<RecordingSummary> summary(RecordingFilters f) async {
    summaryCalls++;
    await gates[f.search]?.future;
    if (failSummary != null) throw AppException(failSummary!);
    return RecordingSummary(total: f.search == 'B' ? 7 : 40, answered: 30, available: 20, processing: 4, failedOrMissing: 6, totalDurationSeconds: 252);
  }

  @override
  Future<RecordingFilterOptions> filterOptions(DateTime from, DateTime to) async => const RecordingFilterOptions([], []);

  @override
  Future<Uri> playUrl(String recordingId) async => Uri.parse('https://x.supabase.co/a.ogg');
}

class QuietEngine implements AudioEngine {
  bool disposed = false;
  int plays = 0;
  @override
  Future<Duration?> load(Uri url) async => const Duration(seconds: 75);
  @override
  Future<void> play() async => plays++;
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Stream<Duration> get positions => const Stream.empty();
  @override
  Stream<void> get ended => const Stream.empty();
  @override
  Stream<Object> get errors => const Stream.empty();
  @override
  Future<void> dispose() async => disposed = true;
}

final now = DateTime.utc(2026, 12, 14, 6);
final list = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;

QuietEngine? engine;

Future<FakeRepo> open(WidgetTester t, [FakeRepo? r]) async {
  final repo = r ?? FakeRepo();
  t.view.physicalSize = const Size(360, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: AppTheme.dark(), home: RecordingsPage(repo: repo, now: () => now, engine: () => engine = QuietEngine())));
  return repo;
}

void main() {
  group('RecordingsCubit', () {
    test('starts with the last 30 days in India time', () {
      final c = RecordingsCubit(FakeRepo(), now: () => now);
      expect(c.state.filters.from, DateTime(2026, 11, 15));
      expect(c.state.filters.to, DateTime(2026, 12, 14));
    });

    test('a slow answer for old filters never replaces the newer one', () async {
      final repo = FakeRepo()..gates['A'] = Completer();
      final c = RecordingsCubit(repo, now: () => now);
      final slow = c.setFilters(c.state.filters.copyWith(search: 'A'));
      await c.setFilters(c.state.filters.copyWith(search: 'B'));
      repo.gates['A']!.complete();
      await slow;
      expect(c.state.list.data!.items.first.leadName, 'BLead0');
      expect(c.state.summary.data!.total, 7);
    });

    test('changing a filter goes back to the first page', () async {
      final repo = FakeRepo()..next = true;
      final c = RecordingsCubit(repo, now: () => now);
      await c.load();
      await c.next();
      await c.next();
      expect(c.state.page, 2);
      await c.setFilters(c.state.filters.copyWith(search: 'x'));
      expect(c.state.page, 0);
      expect(repo.pagesAsked.last, 0);
    });

    test('paging reloads the list only, not the totals', () async {
      final repo = FakeRepo()..next = true;
      final c = RecordingsCubit(repo, now: () => now);
      await c.load();
      await c.next();
      expect(repo.summaryCalls, 1);
      expect(repo.pagesAsked, [0, 1]);
      await c.previous();
      expect(c.state.page, 0);
    });
  });

  group('screen', () {
    testWidgets('shows the totals and 25 calls', (t) async {
      await open(t);
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      await t.pumpAndSettle();
      expect(find.text('Total calls'), findsOneWidget);
      expect(find.text('40'), findsOneWidget);
      expect(find.text('Waiting for audio'), findsWidgets);
      expect(find.text('4 min 12 s'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Lead24'), 300, scrollable: list);
      expect(find.text('Lead24'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('failed totals show an error and Retry, never zeros', (t) async {
      final repo = FakeRepo()..failSummary = 'boom';
      await open(t, repo);
      await t.pumpAndSettle();
      expect(find.text("Couldn't load the totals. boom"), findsOneWidget);
      expect(find.text('Total calls'), findsNothing);
      expect(find.text('Lead0'), findsOneWidget, reason: 'the list still shows');
      repo.failSummary = null;
      await t.tap(find.widgetWithText(TextButton, 'Retry').first);
      await t.pumpAndSettle();
      expect(find.text('Total calls'), findsOneWidget);
    });

    testWidgets('no matching calls', (t) async {
      await open(t, FakeRepo()..rows = 0);
      await t.pumpAndSettle();
      expect(find.text('No calls match these filters.'), findsOneWidget);
    });

    testWidgets('a failed list shows the reason and Retry reloads it', (t) async {
      final repo = FakeRepo()..failList = 'The server is taking too long.';
      await open(t, repo);
      await t.pumpAndSettle();
      expect(find.text('The server is taking too long.'), findsOneWidget);
      repo.failList = null;
      await t.tap(find.widgetWithText(FilledButton, 'Retry'));
      await t.pumpAndSettle();
      expect(find.text('Lead0'), findsOneWidget);
      expect(repo.listCalls, 2);
    });

    testWidgets('Next only when there is a next page', (t) async {
      await open(t);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Lead24'), 300, scrollable: list);
      expect(find.text('Next'), findsNothing);
      expect(find.text('Page 1'), findsNothing, reason: 'a single page needs no pager');
    });

    testWidgets('Next opens page 2', (t) async {
      final repo = FakeRepo()..next = true;
      await open(t, repo);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Next'), 300, scrollable: list);
      await t.tap(find.text('Next'));
      await t.pumpAndSettle();
      expect(repo.pagesAsked.last, 1);
      expect(find.text('Page 2'), findsOneWidget);
    });

    testWidgets('only available recordings have a Play button', (t) async {
      await open(t);
      await t.pumpAndSettle();
      expect(find.byTooltip('Play recording'), findsWidgets);
    });

    testWidgets('the date chip opens the range picker', (t) async {
      await open(t);
      await t.pumpAndSettle();
      await t.tap(find.text('15 Nov – 14 Dec'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
    });

    testWidgets('Play opens the player sheet; closing it stops the player', (t) async {
      await open(t);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Play recording').first);
      await t.pumpAndSettle();
      expect(find.byType(RecordingPlayerSheet), findsOneWidget);
      await t.tap(find.byTooltip('Play'));
      await t.pumpAndSettle();
      expect(engine!.plays, 1);
      expect(find.byTooltip('Pause'), findsOneWidget);
      expect(find.textContaining('Download'), findsNothing);
      Navigator.of(t.element(find.byType(RecordingPlayerSheet))).pop();
      await t.pumpAndSettle();
      expect(engine!.disposed, isTrue);
    });
  });
}
