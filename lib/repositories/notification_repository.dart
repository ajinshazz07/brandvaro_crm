import 'package:supabase_flutter/supabase_flutter.dart' show CountOption;

import '../core/api.dart';
import '../models/app_notification.dart';
import '../models/app_user.dart';

/// The signed-in person's own notifications. Reading and marking follow the
/// database rules: everyone may read and open only rows sent to them.
class NotificationRepository {
  static const columns = 'id, kind, status, title, body, data, lead_id, branch_id, client_id, created_at, opened_at';

  Future<List<AppNotification>> inbox(AppUser me, {int days = 7, DateTime? now}) async {
    final since = (now ?? DateTime.now()).toUtc().subtract(Duration(days: days));
    final rows = await api(() => db
        .from('notification_logs')
        .select(columns)
        .eq('recipient_user_id', me.id)
        .gte('created_at', since.toIso8601String())
        .order('created_at', ascending: false)
        .limit(300));
    return [for (final r in rows) AppNotification.fromRow(r)];
  }

  /// Unread in the last 30 days, for the bell.
  Future<int> unreadCount(AppUser me, {DateTime? now}) async {
    final since = (now ?? DateTime.now()).toUtc().subtract(const Duration(days: 30));
    final res = await api(() => db
        .from('notification_logs')
        .select('id')
        .eq('recipient_user_id', me.id)
        .isFilter('opened_at', null)
        .gte('created_at', since.toIso8601String())
        .limit(1)
        .count(CountOption.exact));
    return res.count;
  }

  /// The same server function the web's push click uses.
  Future<void> markOpened(String id) => api(() => db.rpc('mark_notification_opened', params: {'_log_id': id}));

  /// Like the web's "Mark all read": only this person's own unread rows.
  Future<void> markAllRead(AppUser me, List<String> ids) async {
    if (ids.isEmpty) return;
    await api(() => db
        .from('notification_logs')
        .update({'opened_at': DateTime.now().toUtc().toIso8601String()})
        .inFilter('id', ids)
        .eq('recipient_user_id', me.id)
        .isFilter('opened_at', null));
  }
}
