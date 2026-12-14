/// A call this person just saved on this phone: what an uploaded phone
/// recording is attached to, and the time window to look for it in.
class SavedCall {
  final String attemptId, leadId, phone, outcome;

  /// When Call was tapped (or [savedAt] if the call was logged without a tap).
  final DateTime startedAt, savedAt;
  const SavedCall({
    required this.attemptId,
    required this.leadId,
    required this.phone,
    required this.outcome,
    required this.startedAt,
    required this.savedAt,
  });

  /// The ledger counts every outcome except these as an answered call.
  static const notAnswered = {'Not Answered', 'Busy', 'Switched Off', 'Wrong Number'};
  bool get answered => !notAnswered.contains(outcome);
}
