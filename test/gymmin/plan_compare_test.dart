import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/models/live_session.dart';
import 'package:gymmane/models/plan_compare.dart';
import 'package:gymmane/models/workout.dart';

import 'switches.dart';

// The last-workout comparison lines up by kind and plan position, and a set
// falls short of its plan with fewer reps or less weight.
void main() {
  switchesOffInEachTest();

  SessionSet warm(double w) => SessionSet(5, w, false, kind: SetKind.warmup);
  SessionSet work(double w, [int? pi]) => SessionSet(5, w, false, planIdx: pi);
  LoggedSet lWarm(double w) => LoggedSet(5, w, kind: SetKind.warmup);
  LoggedSet lWork(double w, [int? pi]) => LoggedSet(5, w, planIdx: pi);

  // Plan flags as the state passes them: whether each side stored a plan.
  List<LoggedSet?> align(List<SessionSet> now, List<LoggedSet> last) => alignLastSets(now, last,
      nowPlanned: now.any((s) => s.planIdx != null), lastPlanned: last.any((l) => l.planIdx != null));

  group('alignLastSets', () {
    test('a stored plan with every planned set skipped: the extra set is not planned set 1', () {
      final last = [lWork(60)];
      final now = [work(85, 0), work(85, 1), work(85)];
      final got = alignLastSets(now, last, nowPlanned: true, lastPlanned: true);
      expect(got[0], isNull);
      expect(got[1], isNull);
      expect(got[2]!.weight, 60);
    });

    test('last week without its warm-up: working set 1 compares with working set 1', () {
      final last = [for (var i = 0; i < 5; i++) lWork(80.0 + i, i)];
      final now = [warm(20), for (var i = 0; i < 5; i++) work(85, i)];
      final got = align(now, last);
      expect(got.first, isNull);
      expect([for (final s in got.skip(1)) s!.weight], [80, 81, 82, 83, 84]);
    });

    test('warm-ups compare with warm-ups in order', () {
      final last = [lWarm(20), lWarm(30), lWork(80, 0)];
      final now = [warm(21), warm(31), warm(41), work(85, 0)];
      final got = align(now, last);
      expect(got[0]!.weight, 20);
      expect(got[1]!.weight, 30);
      expect(got[2], isNull);
      expect(got[3]!.weight, 80);
    });

    test('an extra set with no counterpart shows no comparison', () {
      final last = [lWarm(20), for (var i = 0; i < 5; i++) lWork(80.0 + i, i)];
      final now = [for (var i = 0; i < 5; i++) work(85, i), work(85)];
      final got = align(now, last);
      expect([for (final s in got.take(5)) s!.weight], [80, 81, 82, 83, 84]);
      expect(got[5], isNull);
    });

    test('planned sets match by plan position, extras match extras', () {
      final last = [lWork(80, 1), lWork(70, 0), lWork(60)];
      final now = [work(85, 0), work(85, 1), work(85), work(85)];
      final got = align(now, last);
      expect(got[0]!.weight, 70);
      expect(got[1]!.weight, 80);
      expect(got[2]!.weight, 60);
      expect(got[3], isNull);
    });

    test('without stored plan positions, by order among working sets', () {
      final last = [lWarm(20), lWork(80), lWork(81)];
      final now = [work(85, 0), work(85, 1), work(85, 2)];
      final got = align(now, last);
      expect(got[0]!.weight, 80);
      expect(got[1]!.weight, 81);
      expect(got[2], isNull);
    });
  });

  group('shortOfPlan', () {
    test('fewer reps or lower weight is short; more is not', () {
      expect(shortOfPlan(5, 85, 5, 85), isFalse);
      expect(shortOfPlan(3, 85, 5, 85), isTrue);
      expect(shortOfPlan(5, 80, 5, 85), isTrue);
      expect(shortOfPlan(6, 90, 5, 85), isFalse);
      expect(shortOfPlan(5, 80, 5, null), isFalse);
      expect(shortOfPlan(5, 90, 5, 85, assisted: true), isTrue);
    });
  });

  group('planRows', () {
    test('puts planned sets that were not done back at their plan position', () {
      final e = LoggedExercise('x', 'x', 'quads', [lWarm(20), lWork(85, 0), lWork(85, 2)],
          planned: [5, 5, 5], plannedKg: [85, 85, 85]);
      final rows = planRows(e);
      expect([for (final r in rows) (r.set?.weight, r.planIdx)], [(20, null), (85, 0), (null, 1), (85, 2)]);
    });

    test('without a plan the rows are the sets', () {
      final e = LoggedExercise('x', 'x', 'quads', [lWork(85), lWork(85)]);
      expect([for (final r in planRows(e)) r.planIdx], [null, null]);
    });
  });

  test('planned weights may be missing per set and round-trip through JSON', () {
    final e = LoggedExercise('x', 'x', 'quads', [lWork(85, 0), lWork(60, 1)],
        planned: [5, 5], plannedKg: [85, null]);
    final back = LoggedExercise.fromJson(e.toJson());
    expect(back.plannedKg, [85.0, null]);
    expect(back.metPlan, isTrue);
  });
}
