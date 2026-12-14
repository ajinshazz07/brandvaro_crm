import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// The only error type the UI ever sees. Its message is safe to show.
class AppException implements Exception {
  final String message;
  const AppException(this.message);
  @override
  String toString() => message;
}

/// The record does not exist for this user: deleted, moved, or outside their
/// scope (row security hides those the same way). Retrying will not help.
class NotAvailableException extends AppException {
  const NotAvailableException(super.message);
}

/// The one shared client. Initialised once in main().
SupabaseClient get db => Supabase.instance.client;

/// False after a request could not reach the server; true again after the
/// next one that does. Nothing is queued while offline.
final connection = ValueNotifier<bool>(true);

bool _isNetwork(Object e) => e is SocketException || e is AuthRetryableFetchException || e is http.ClientException;

/// Codes raised by the database functions → plain messages (same as the web).
const _serverMessages = {
  'not_authenticated': 'Please sign in again.',
  'lead_not_found': 'Lead not found.',
  'lead_is_terminal': 'This lead is already closed.',
  'lead_already_picked': 'This lead was already picked.',
  'lead_already_assigned': 'This lead is already assigned to someone.',
  'lead_not_in_queue': 'This lead is no longer in the queue.',
  'not_in_branch': 'You are not assigned to this branch.',
  'not_authorized': "You don't have permission for this action.",
  'cap_exceeded': 'Maximum active leads reached.',
  'assignee_not_in_branch': 'That person is not an active telecaller in this branch.',
  'telecaller_not_in_branch': 'That person is not an active telecaller in this branch.',
  'head_tc_not_active': 'This branch has no active Head Telecaller.',
  'head_tc_already_picked': 'This lead is picked by another Head Telecaller.',
  'head_tc_pick_required': 'A Head Telecaller must pick this lead first.',
  'head_tc_assignment_required': 'Head Telecaller must qualify and assign this lead.',
  'head_tc_call_required': 'Call or WhatsApp the customer before assigning staff.',
  'head_tc_remark_required': 'Add the first remark before assigning staff.',
  'invalid_until': 'Back-at time must be in the future and within 14 days.',
  'invalid_reason': 'Choose a reason.',
  'role_not_eligible': 'Online status is not available for your role.',
  'no_active_telecallers': 'No active telecallers available in this branch.',
  'branch_required': 'Choose a branch first.',
  'branch_not_found': 'That branch was not found.',
};

const _expiredCodes = {'PGRST301', 'PGRST302', 'PGRST303'};

String friendlyDbError(String? code, String message) {
  final known = _serverMessages[message.trim()];
  if (known != null) return known;
  if (code == '42501') return "You don't have permission for this action.";
  if (code == '57014') return 'The server is taking too long. Tap Retry.';
  // A fault inside the server (broken query or rule), not something the user
  // did: keep the database text out of the screen. Nothing was saved.
  if (code != null && (code.startsWith('42') || code.startsWith('23') || code == 'XX000')) {
    return 'The server could not do this because of a server problem. Nothing was changed. Please tell support.';
  }
  return message.trim().isEmpty ? 'The server could not complete this. Tap Retry.' : message;
}

/// Wrap EVERY server call in this: timeout, readable messages, and an expired
/// session always ends at the sign-in screen.
Future<T> api<T>(Future<T> Function() call) async {
  try {
    final result = await call().timeout(const Duration(seconds: 15));
    connection.value = true;
    return result;
  } on TimeoutException {
    throw const AppException('The server is taking too long. Check your network and tap Retry.');
  } on PostgrestException catch (e) {
    connection.value = true; // the server answered
    if (_expiredCodes.contains(e.code)) {
      await _endSession();
      throw const AppException('Your session has expired. Please sign in again.');
    }
    throw AppException(friendlyDbError(e.code, e.message));
  } on AuthRetryableFetchException {
    connection.value = false;
    throw const AppException('Could not reach the server. Check your network and tap Retry.');
  } on AuthException catch (e) {
    connection.value = true;
    if (e.statusCode == '429' || (e.code ?? '').contains('rate_limit')) {
      throw const AppException('Too many requests. Wait a minute and try again.');
    }
    throw AppException(e.message);
  } on SocketException {
    connection.value = false;
    throw const AppException('Could not reach the server. Check your network and tap Retry.');
  } on AppException {
    rethrow;
  } catch (e, stack) {
    if (_isNetwork(e)) connection.value = false;
    // The user sees a plain message; developers need the real cause.
    if (kDebugMode) debugPrint('[API] unexpected error: ${e.runtimeType}\n$stack');
    throw const AppException('Could not reach the server. Check your network and tap Retry.');
  }
}

Future<void> _endSession() async {
  try {
    await db.auth.signOut(scope: SignOutScope.local);
  } catch (_) {
    // Nothing more to do: the next call will fail the same way.
  }
}
