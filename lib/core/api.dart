import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

/// The only error type the UI ever sees. Its message is safe to show.
class AppException implements Exception {
  final String message;
  const AppException(this.message);
  @override
  String toString() => message;
}

SupabaseClient get db => Supabase.instance.client;

/// Wrap EVERY server call in this:
///  - 15 s timeout, so no screen spins forever
///  - server rule messages ("Remarks must be at least 3 characters") pass through
///  - network problems become one clear message
Future<T> api<T>(Future<T> Function() call) async {
  try {
    return await call().timeout(const Duration(seconds: 15));
  } on TimeoutException {
    throw const AppException('The server is taking too long. Check your network and tap Retry.');
  } on PostgrestException catch (e) {
    throw AppException(e.message);
  } on AuthException catch (e) {
    throw AppException(e.message);
  } on AppException {
    rethrow;
  } catch (_) {
    throw const AppException('Could not reach the server. Check your network and tap Retry.');
  }
}
