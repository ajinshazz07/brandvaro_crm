/// Pure rules copied from the web app, so both apps write the same data.
/// No network calls here: this file is covered by unit tests.
library;

const _istOffset = Duration(hours: 5, minutes: 30);

/// India wall-clock parts, held in a UTC DateTime.
DateTime toIst(DateTime d) => d.toUtc().add(_istOffset);
DateTime _istToUtc(int y, int m, int d, [int h = 0, int min = 0]) =>
    DateTime.utc(y, m, d, h, min).subtract(_istOffset);

DateTime istDayStart(DateTime now) {
  final i = toIst(now);
  return _istToUtc(i.year, i.month, i.day);
}

/// Start of a chosen calendar day in India.
DateTime istDateStart(DateTime day) => _istToUtc(day.year, day.month, day.day);

DateTime istMonthStart(DateTime now) {
  final i = toIst(now);
  return _istToUtc(i.year, i.month, 1);
}

DateTime tomorrowTenIst(DateTime now) {
  final i = toIst(now);
  return _istToUtc(i.year, i.month, i.day + 1, 10);
}

String istDate(DateTime d) => toIst(d).toIso8601String().substring(0, 10);
String istTime(DateTime d) => toIst(d).toIso8601String().substring(11, 19);

/// Showroom hours 09:00–19:00 IST. Earlier → 09:00; later → 09:00 next day.
DateTime toBusinessHours(DateTime d) {
  final i = toIst(d);
  if (i.hour < 9) return _istToUtc(i.year, i.month, i.day, 9);
  if (i.hour > 19 || (i.hour == 19 && i.minute > 0)) return _istToUtc(i.year, i.month, i.day + 1, 9);
  return d.toUtc();
}

/// Null when the follow-up time is acceptable.
String? followupProblem(DateTime d, DateTime now) {
  if (d.isBefore(now.subtract(const Duration(seconds: 30)))) return 'Next follow-up must be in the future.';
  if (d.isAfter(DateTime(now.year, now.month + 12, now.day, now.hour, now.minute))) {
    return 'Next follow-up cannot be more than 12 months away.';
  }
  return null;
}

const terminalStatuses = {'Sale Closed', 'Lost', 'Not Interested', 'No Response', 'Invalid', 'Duplicate'};

const contactedOutcomes = {'Connected', 'Interested', 'Booking', 'Sale Closed'};

/// Call outcomes that close the lead, and the status they set.
const closingOutcomes = {
  'Not Interested': 'Not Interested',
  'Wrong Number': 'Invalid',
  'Duplicate Lead': 'Duplicate',
};

const verifiedCallStatuses = {'Booking', 'Test Drive Scheduled', 'Test Drive Completed'};

final _negative = [
  r"\bnot\s+interested\b", r"\bno\s+interest\b", r"\bnot\s+looking\b", r"\bdon'?t\s+(?:want|need|call)\b",
  r"\bdo\s+not\s+call\b", r"\balready\s+(?:bought|purchased)\b", r"\bpurchased\s+elsewhere\b", r"\bbought\s+from\b",
  r"\bwrong\s+number\b", r"\bduplicate\b", r"\binvalid\b", r"\bdnd\b", r"\bvendam\b", r"\binteresttilla\b",
  r"\bedukkilla\b", r"\bvenda\b", r"\bno\s+answer\b", r"\bnot\s+answer(?:ed)?\b", r"\bno\s+response\b", r"\bntr\b",
  r"\bnr\b", r"\bbusy\b", r"\bswitched?\s+off\b", r"\bnot\s+reach(?:able)?\b", r"\bunreachable\b",
  r"\bcall\s+back\s+later\b", r"\bcallback\s+later\b", r"\bcall\s+eduthilla\b",
].map((p) => RegExp(p, caseSensitive: false)).toList();

final _hot = [
  r"\binterested\b", r"\blooking\s+for\b", r"\bwants?\b", r"\bneeds?\b", r"\bbooking\s+interest\b",
  r"\btest\s*drive\b", r"\bquotation\b", r"\bloan\s+required\b", r"\bexchange\s+available\b",
  r"\bvisit\s+showroom\b", r"\bshowroom\s+visit\b", r"\bready\s+to\s+buy\b",
].map((p) => RegExp(p, caseSensitive: false)).toList();

final _warm = RegExp(
  r'\b(tomorrow|nale|naale|next\s+week|next\s+month|later|comparing|compare|checking|thinking|consider|maybe)\b',
  caseSensitive: false,
);

bool hasNegativeIntent(String text) => _negative.any((r) => r.hasMatch(text));

const _coldOutcomes = {'Not Answered', 'Busy', 'Switched Off', 'Wrong Number', 'Not Interested'};
const _coldStatuses = {'Lost', 'Not Interested', 'Invalid', 'Duplicate', 'No Response'};

bool shouldDemoteToCold(String remark, String? outcome, String? status) =>
    _coldStatuses.contains(status) || _coldOutcomes.contains(outcome) || hasNegativeIntent(remark);

/// Hot / Warm / Cold, or null when the call says nothing about it.
String? classifyTemperature(String remark, String outcome, String status) {
  if (shouldDemoteToCold(remark, outcome, status)) return 'Cold';
  if (outcome == 'Interested' || outcome == 'Booking' || _hot.any((r) => r.hasMatch(remark))) return 'Hot';
  if (outcome == 'Call Back Later' || _warm.hasMatch(remark)) return 'Warm';
  return null;
}

/// interest_level is never stored as Hot when the call itself was negative.
String guardInterest(String chosen, String remark, String? outcome, String status) =>
    chosen == 'Hot' && shouldDemoteToCold(remark, outcome, status) ? 'Cold' : chosen;

const _blockedClosure = [
  'not interested', 'not answer', 'callback', 'call back', 'call later', 'cibil', 'duplicate', 'invalid',
  'wrong number', 'no response',
];

bool isBlockedClosureRemark(String remark) {
  final n = remark.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  return _blockedClosure.any(n.contains);
}

/// The stored final remark, or throws [FormatException] with the reason.
String closureRemark(String reason, String detail) {
  final d = detail.trim();
  if (reason == 'Other' && d.isEmpty) throw const FormatException('Final remark is required before closing a lead.');
  final text = reason == 'Other' ? d : (d.isEmpty ? reason : '$reason — $d');
  if (text.length < 10) throw const FormatException('Final remark must be at least 10 characters.');
  if (isBlockedClosureRemark(text)) throw const FormatException('This remark is not valid for a closed sale.');
  return text;
}

/// +91 XXXXX 8794: last four digits only.
String maskPhone(String? phone) {
  final digits = (phone ?? '').replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return '—';
  if (digits.length < 4) return '•••• ••••';
  final last4 = digits.substring(digits.length - 4);
  return digits.length > 10 ? '+${digits.substring(0, digits.length - 10)} XXXXX $last4' : 'XXXXXX $last4';
}

/// The number for a wa.me link, which needs the country code. A 10-digit
/// number is taken as Indian and gets 91; any other length is used as stored.
String whatsAppNumber(String? phone) {
  final digits = (phone ?? '').replaceAll(RegExp(r'\D'), '');
  return digits.length == 10 ? '91$digits' : digits;
}

/// Removes characters that have meaning inside a PostgREST filter.
String cleanSearch(String? text) =>
    (text ?? '').replaceAll(RegExp(r'[,()"\\%*_:]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

int minutesSince(DateTime created, DateTime now) {
  final m = now.difference(created).inMinutes;
  return m < 1 ? 1 : m;
}
