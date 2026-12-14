import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/features/dashboard/dashboard_cubit.dart';
import 'package:auto_lead_pro/features/dashboard/dashboard_page.dart';
import 'package:auto_lead_pro/features/dashboard/widgets/recording_cards.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/call_recording.dart';
import 'package:auto_lead_pro/repositories/recordings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class Repo extends RecordingsRepository {
  final asked = <RecordingFilters>[];
  String? fail;
  @override
  Future<RecordingSummary> summary(RecordingFilters f) async {
    asked.add(f);
    if (fail != null) throw AppException(fail!);
    return const RecordingSummary(total: 40, answered: 30, available: 20, processing: 4, failedOrMissing: 6, totalDurationSeconds: 3900);
  }
}

final now = DateTime.utc(2026, 12, 14, 6);

Future<List<RecordingFilters>> pump(WidgetTester t, Repo repo, {double width = 412}) async {
  final opened = <RecordingFilters>[];
  t.view.physicalSize = Size(width, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: AppTheme.dark(),
    home: Scaffold(body: SingleChildScrollView(child: RecordingCards(repo: repo, now: () => now, onOpen: opened.add))),
  ));
  await t.pumpAndSettle();
  return opened;
}

void main() {
  testWidgets('last 30 days, clearly labelled, six cards', (t) async {
    final repo = Repo();
    await pump(t, repo);
    expect(find.text('CALL RECORDINGS · LAST 30 DAYS'), findsOneWidget);
    expect(find.textContaining('not the branch chosen above'), findsOneWidget);
    for (final label in ['TOTAL CALLS', 'ANSWERED', 'RECORDINGS AVAILABLE', 'WAITING FOR AUDIO', 'MISSING', 'TALK TIME']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('1 h 05 min'), findsOneWidget);
    final f = repo.asked.single;
    expect(f.from, DateTime(2026, 11, 15));
    expect(f.to, DateTime(2026, 12, 14));
    expect([f.clientId, f.staffId], [null, null], reason: 'the server scope applies, not a dashboard choice');
    expect(t.takeException(), isNull);
  });

  testWidgets('a failure shows an error and Retry, never zeros', (t) async {
    final repo = Repo()..fail = 'The server is taking too long.';
    await pump(t, repo);
    expect(find.text('TOTAL CALLS'), findsNothing);
    expect(find.textContaining('The server is taking too long.'), findsOneWidget);
    repo.fail = null;
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(find.text('TOTAL CALLS'), findsOneWidget);
  });

  testWidgets('tapping a card opens the list with the matching filter', (t) async {
    final opened = await pump(t, Repo());
    await t.tap(find.text('WAITING FOR AUDIO'));
    await t.tap(find.text('ANSWERED'));
    await t.tap(find.text('TOTAL CALLS'));
    expect(opened.map((f) => (f.recordingStatus, f.callStatus)).toList(), [('processing', null), (null, 'answered'), (null, null)]);
    expect(opened.first.from, DateTime(2026, 11, 15), reason: 'same 30 days as the cards');
  });

  testWidgets('fits a 320 wide phone', (t) async {
    await pump(t, Repo(), width: 320);
    expect(t.takeException(), isNull);
  });

  testWidgets('changing the dashboard branch does not reload or change the cards', (t) async {
    final repo = Repo();
    final cards = RecordingCards(repo: repo, now: () => now, onOpen: (_) {});
    Widget view(String? branch) => MaterialApp(
          theme: AppTheme.dark(),
          home: DashboardView(
            user: const AppUser(id: 'me', email: '', name: 'A', roles: [RoleRow(AppRole.owner, 'c', null)]),
            state: DashboardState(branchId: branch),
            onRefresh: () async {},
            onBranch: (_) {},
            onOpenSettings: () {},
            onAddLead: () {},
            onOpenList: (a, b) {},
            recordings: cards,
          ),
        );
    await t.pumpWidget(view(null));
    await t.pumpAndSettle();
    await t.pumpWidget(view('b2'));
    await t.pumpAndSettle();
    expect(repo.asked, hasLength(1));
  });
}
