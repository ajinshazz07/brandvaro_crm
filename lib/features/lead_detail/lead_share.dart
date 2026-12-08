import 'package:share_plus/share_plus.dart';

import '../../core/widgets.dart';
import '../../models/lead.dart';

/// What "Share" sends: just enough for a colleague to follow up. The phone
/// number only when this user may see it; never email, remarks or history.
String leadShareText(Lead l) {
  final status = [l.status, if (l.temperature != null && l.temperature!.isNotEmpty) l.temperature].join(' · ');
  final lines = <String>[
    l.name,
    if (l.phoneVisible && l.phone != null && l.phone!.isNotEmpty) 'Phone: ${l.phone}',
    if (l.model != null && l.model!.isNotEmpty) 'Model: ${l.model}',
    if (l.branchName != null && l.branchName!.isNotEmpty) 'Branch: ${l.branchName}',
    'Status: $status',
    if (l.nextFollowup != null) 'Next follow-up: ${fmtDateTime(l.nextFollowup)}',
    'Source: ${l.source}',
  ];
  return '${lines.join('\n')}\n';
}

/// Opens the phone's own share sheet. Replaced in tests.
Future<void> Function(String text, String subject) shareLeadText = (text, subject) async {
  await SharePlus.instance.share(ShareParams(text: text, subject: subject));
};
