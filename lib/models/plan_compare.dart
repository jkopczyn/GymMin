import 'live_session.dart';
import 'workout.dart';

/// For each set of [now], the set of [last] it compares with, or null.
///
/// Warm-ups compare with warm-ups in order. When both sessions stored a plan
/// ([nowPlanned], [lastPlanned]), a planned set compares with the set done
/// for the same planned set, and a set added beyond the plan compares with
/// the sets added beyond the plan last time, in order. Otherwise working sets
/// compare in order among working sets.
List<LoggedSet?> alignLastSets(List<SessionSet> now, List<LoggedSet> last,
    {required bool nowPlanned, required bool lastPlanned}) {
  final lastWarm = [for (final l in last) if (!l.counts) l];
  final lastWork = [for (final l in last) if (l.counts) l];
  final byPlan = nowPlanned && lastPlanned;
  final lastExtra = [for (final l in lastWork) if (l.planIdx == null) l];
  var warm = 0, work = 0, extra = 0;
  return [
    for (final s in now)
      if (!s.counts)
        _at(lastWarm, warm++)
      else if (!byPlan)
        _at(lastWork, work++)
      else if (s.planIdx == null)
        _at(lastExtra, extra++)
      else
        _firstWhere(lastWork, (l) => l.planIdx == s.planIdx),
  ];
}

LoggedSet? _at(List<LoggedSet> l, int i) => i < l.length ? l[i] : null;

LoggedSet? _firstWhere(List<LoggedSet> l, bool Function(LoggedSet) test) {
  for (final x in l) {
    if (test(x)) return x;
  }
  return null;
}

/// Whether a working set of [reps] at [weight] falls short of a planned set
/// of [planReps] at [planKg] (null: reps only).
bool shortOfPlan(int reps, double weight, int planReps, double? planKg, {bool assisted = false}) =>
    reps < planReps || (planKg != null && !meetsPlannedWeight(weight, planKg, assisted: assisted));

/// The sets of [e] in order, with each planned set that was not done put back
/// with no set at its plan position.
List<({LoggedSet? set, int? planIdx})> planRows(LoggedExercise e) {
  final rows = <({LoggedSet? set, int? planIdx})>[
    for (final s in e.sets) (set: s, planIdx: s.counts ? s.planIdx : null),
  ];
  final plan = e.planned ?? const <int>[];
  final have = {for (final r in rows) ?r.planIdx};
  for (var i = 0; i < plan.length; i++) {
    if (have.contains(i)) continue;
    var at = rows.lastIndexWhere((r) => r.planIdx != null && r.planIdx! < i) + 1;
    if (at == 0) {
      final first = rows.indexWhere((r) => r.set?.counts ?? true);
      at = first < 0 ? rows.length : first;
    }
    rows.insert(at, (set: null, planIdx: i));
  }
  return rows;
}
