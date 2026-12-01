/// Filters of a lead list. Days are India calendar days of the created date.
class LeadFilter {
  final Set<String> statuses, sources;
  final String? staffId, staffName;
  final DateTime? from, to; // date only, both included
  const LeadFilter({this.statuses = const {}, this.sources = const {}, this.staffId, this.staffName, this.from, this.to});

  bool get isEmpty => count == 0;
  int get count => statuses.length + sources.length + (staffId == null ? 0 : 1) + (from == null && to == null ? 0 : 1);

  LeadFilter withoutStatus(String s) => _with(statuses: {...statuses}..remove(s));
  LeadFilter withoutSource(String s) => _with(sources: {...sources}..remove(s));
  LeadFilter withoutStaff() => LeadFilter(statuses: statuses, sources: sources, from: from, to: to);
  LeadFilter withoutDates() => LeadFilter(statuses: statuses, sources: sources, staffId: staffId, staffName: staffName);

  LeadFilter _with({Set<String>? statuses, Set<String>? sources}) => LeadFilter(
      statuses: statuses ?? this.statuses, sources: sources ?? this.sources, staffId: staffId, staffName: staffName, from: from, to: to);
}
