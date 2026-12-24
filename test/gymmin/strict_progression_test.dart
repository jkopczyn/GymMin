import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/models/live_session.dart';
import 'package:gymmane/models/progression.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'switches.dart';

// Weight goes up only when every set planned at the start of a routine
// session was done with at least its planned reps.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  switchesOffInEachTest();

  late String squat;
  late String deadlift;
  late String routineId;

  double lb(double v) => fit.fromDisplayWeight(v);
  double shown(double kg) => double.parse(fit.weightValue(kg));
  Routine routine() => fit.routineById(routineId)!;

  void seed(String id, int sets, double weight) => fit.sessions.add(LoggedSession(
      DateTime.now().subtract(const Duration(days: 2)),
      600,
      [LoggedExercise(id, 'x', 'quads', [for (var i = 0; i < sets; i++) LoggedSet(5, lb(weight))])],
      routineId: routineId));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.resetAllData();
    fit.onboarded = true;
    fit.session = null;
    fit.setUnits('lb');
    final place = fit.addPlace('Home', equipment: {'Barbell'});
    fit.setActivePlace(place);
    fit.setPlaceBar(place, lb(45));
    for (final p in <double>[45, 25, 10, 5, 2.5]) {
      fit.setPlatePairs(place, lb(p), 2);
    }
    squat = fit.matchExerciseByName('Barbell Squat')!.id;
    deadlift = fit.matchExerciseByName('Deadlift')!.id;
    fit.autoProgress = 'weight';
    fit.progressStep[squat] = lb(5);
    fit.progressStep[deadlift] = lb(5);
    routineId = fit.createRoutine('A');
    fit.toggleRoutineExercise(routineId, squat);
    fit.setRoutineSetCount(routineId, squat, 5);
    seed(squat, 5, 80);
  });

  tearDown(() {
    if (fit.session != null) fit.saveAndExit();
    fit.session = null;
  });

  /// A logged session as saved before plans were kept.
  Map<String, dynamic> oldJson(List<(int, double)> sets, {String? routine, int days = 1}) => {
        'd': DateTime.now().subtract(Duration(days: days)).toIso8601String(),
        'dur': 600,
        'ex': [
          {
            'id': squat,
            'n': 'Squat',
            'p': 'quads',
            's': [for (final (r, w) in sets) {'r': r, 'w': lb(w)}],
          }
        ],
        'r': ?routine,
      };

  List<(int, double)> working(List<SessionSet> sets) =>
      [for (final s in sets) if (s.kind != SetKind.warmup) (s.reps, shown(s.weight))];

  List<(int, double)> nBy(int n, double w) => [for (var i = 0; i < n; i++) (5, w)];

  int workingIndex(int n) {
    final sets = fit.session!.exercises.single.sets;
    var seen = 0;
    for (var i = 0; i < sets.length; i++) {
      if (sets[i].kind == SetKind.warmup) continue;
      if (seen++ == n) return i;
    }
    throw StateError('no working set $n');
  }

  /// Starts the routine and records [reps] on its working sets in order. A
  /// null entry leaves that set unticked. Entries past the planned sets are
  /// added as extra sets.
  void logSession(List<int?> reps, {List<(int, double)>? opensWith}) {
    fit.startRoutine(routine());
    final ex = fit.session!.exercises.single;
    if (opensWith != null) expect(working(ex.sets), opensWith);
    final planned = ex.sets.where((s) => s.kind != SetKind.warmup).length;
    for (var i = planned; i < reps.length; i++) {
      ex.sets.add(ex.sets.last.copy());
    }
    for (var i = 0; i < reps.length; i++) {
      final r = reps[i];
      if (r == null) continue;
      fit.setSessionReps(0, workingIndex(i), r);
    }
    for (var i = 0; i < reps.length; i++) {
      if (reps[i] != null) fit.toggleSet(0, workingIndex(i));
    }
    fit.finishSession();
  }

  List<(int, double)> nextOpens() {
    final preview = working(fit.previewRoutine(routine())!.exercises.single.sets);
    fit.startRoutine(routine());
    final opened = working(fit.session!.exercises.single.sets);
    fit.discardSession();
    expect(opened, preview, reason: 'the preview and the started session disagree');
    return opened;
  }

  group('linear rule, planned 5 by 5 at 85 lb', () {
    test('5,5,5,5,5 gives 5 by 5 at 90', () {
      logSession([5, 5, 5, 5, 5], opensWith: nBy(5, 85));
      expect(nextOpens(), nBy(5, 90));
    });

    test('5,5,5,5,3 gives 5 by 5 at 85', () {
      logSession([5, 5, 5, 5, 3], opensWith: nBy(5, 85));
      expect(nextOpens(), nBy(5, 85));
      expect(fit.nextTarget(squat)!.move, NextMove.hold);
      expect(fit.nextWhy(squat), t.nextHold);
    });

    test('four sets of 5 and the fifth unticked gives 5 by 5 at 85', () {
      logSession([5, 5, 5, 5, null], opensWith: nBy(5, 85));
      expect(nextOpens(), nBy(5, 85));
    });

    test('a middle set unticked is a miss', () {
      logSession([5, 5, null, 5, 5]);
      expect(nextOpens(), nBy(5, 85));
    });

    test('a removed planned set is a miss', () {
      fit.startRoutine(routine());
      final ex = fit.session!.exercises.single;
      fit.removeSetObject(0, ex.sets[workingIndex(4)]);
      for (var i = 0; i < 4; i++) {
        fit.toggleSet(0, workingIndex(i));
      }
      fit.finishSession();
      expect(nextOpens(), nBy(5, 85));
    });

    test('6,5,5,5,5 gives 90', () {
      logSession([6, 5, 5, 5, 5]);
      expect(nextOpens(), nBy(5, 90));
    });

    test('an extra set does not rescue a short set', () {
      logSession([5, 5, 5, 5, 3, 5]);
      expect(nextOpens(), nBy(5, 85));
    });

    test('an extra set does not stand in for an unticked planned set', () {
      logSession([5, 5, 5, 5, null, 5]);
      expect(nextOpens(), nBy(5, 85));
    });

    test('5,5,5,5,3 three sessions in a row gives the deload', () {
      for (var i = 0; i < 3; i++) {
        logSession([5, 5, 5, 5, 3], opensWith: nBy(5, 85));
      }
      final next = nextOpens();
      expect(fit.nextTarget(squat)!.move, NextMove.deload);
      expect(fit.stallStreak(squat), 3);
      expect(next, nBy(5, 75));
      expect(fit.nextWhy(squat), t.nextDeload(3));
    });

    test('unticked sets count toward the stall streak', () {
      for (var i = 0; i < 3; i++) {
        logSession([5, 5, 5, 5, null], opensWith: nBy(5, 85));
      }
      expect(fit.stallStreak(squat), 3);
      expect(nextOpens(), nBy(5, 75));
    });

    test('unticked warm-up sets do not count as a miss', () {
      fit.toggleAutoWarmup(squat);
      fit.startRoutine(routine());
      expect(fit.session!.exercises.single.sets.where((s) => s.kind == SetKind.warmup), isNotEmpty);
      for (var i = 0; i < 5; i++) {
        fit.toggleSet(0, workingIndex(i));
      }
      fit.finishSession();
      expect(nextOpens(), nBy(5, 90));
    });

    test('the plan survives a parked session being restored', () {
      fit.startRoutine(routine());
      final restored = WorkoutSession.fromJson(fit.session!.toJson());
      fit.session = restored;
      for (var i = 0; i < 4; i++) {
        fit.toggleSet(0, workingIndex(i));
      }
      fit.finishSession();
      expect(nextOpens(), nBy(5, 85));
    });

    test('the plan survives saving the logged session', () {
      logSession([5, 5, 5, 5, null]);
      final saved = LoggedSession.fromJson(fit.sessions.last.toJson());
      fit.sessions
        ..removeLast()
        ..add(saved);
      expect(nextOpens(), nBy(5, 85));
    });
  });

  group('deadlift planned 1 by 5', () {
    setUp(() {
      fit.toggleRoutineExercise(routineId, squat);
      fit.toggleRoutineExercise(routineId, deadlift);
      fit.setRoutineSetCount(routineId, deadlift, 1);
      seed(deadlift, 1, 80);
    });

    test('5 gives 90', () {
      logSession([5], opensWith: nBy(1, 85));
      expect(nextOpens(), nBy(1, 90));
    });

    test('3 gives 85', () {
      logSession([3], opensWith: nBy(1, 85));
      expect(nextOpens(), nBy(1, 85));
    });

    test('3 three sessions in a row gives the deload', () {
      for (var i = 0; i < 3; i++) {
        logSession([3], opensWith: nBy(1, 85));
      }
      expect(nextOpens(), nBy(1, 75));
    });
  });

  group('routine sessions saved before plans were kept', () {
    void addOld(List<(int, double)> sets, {String? routine, int days = 1}) =>
        fit.sessions.add(LoggedSession.fromJson(oldJson(sets, routine: routine ?? routineId, days: days)));

    test('5,5,5,5,3 at 85 gives 5 by 5 at 85', () {
      addOld([(5, 85), (5, 85), (5, 85), (5, 85), (3, 85)]);
      expect(nextOpens(), nBy(5, 85));
    });

    test('four sets of 5 at 85 gives 5 by 5 at 85', () {
      addOld([for (var i = 0; i < 4; i++) (5, 85.0)]);
      expect(nextOpens(), nBy(5, 85));
    });

    test('a miss holds at the heaviest working weight logged', () {
      addOld([(5, 90), (5, 90), (5, 90), (5, 90), (3, 85)]);
      expect(nextOpens(), nBy(5, 90));
    });

    test('5 by 5 at 85 gives 5 by 5 at 90', () {
      addOld([for (var i = 0; i < 5; i++) (5, 85.0)]);
      expect(nextOpens(), nBy(5, 90));
    });

    test('planned reps in the routine set the target', () {
      routine().plan[squat] = [for (var i = 0; i < 5; i++) const PlannedSet(reps: 5)];
      addOld([(4, 85), (5, 85), (5, 85), (5, 85), (5, 85)]);
      expect(fit.nextTarget(squat)!.move, NextMove.hold);
      expect(nextOpens(), nBy(5, 85));
    });

    test('three old misses in a row give the deload', () {
      fit.sessions.clear();
      for (final d in [3, 2, 1]) {
        addOld([(5, 85), (5, 85), (5, 85), (5, 85), (3, 85)], days: d);
      }
      expect(fit.stallStreak(squat), 3);
      expect(nextOpens(), nBy(5, 75));
    });
  });

  group('sessions without a plan keep the old behaviour', () {
    test('an old free session progresses from its logged sets', () {
      fit.sessions.add(LoggedSession.fromJson(oldJson([for (var i = 0; i < 4; i++) (5, 85.0)])));
      expect(fit.nextTarget(squat)!.move, NextMove.up);
      expect(nextOpens(), nBy(5, 90));
    });

    test('an old session of a deleted routine progresses from its logged sets', () {
      final gone = fit.createRoutine('Gone');
      fit.toggleRoutineExercise(gone, squat);
      fit.sessions.add(LoggedSession.fromJson(oldJson([for (var i = 0; i < 4; i++) (5, 85.0)], routine: gone)));
      fit.deleteRoutine(gone);
      expect(fit.nextTarget(squat)!.move, NextMove.up);
    });

    test('a first session with no history keeps no plan, so typed reps set the target', () {
      fit.toggleRoutineExercise(routineId, squat);
      fit.toggleRoutineExercise(routineId, deadlift);
      fit.setRoutineSetCount(routineId, deadlift, 3);
      fit.startRoutine(routine());
      expect(fit.session!.exercises.single.planned, isEmpty);
      for (var i = 0; i < 3; i++) {
        fit.setSessionReps(0, workingIndex(i), 5);
        fit.setSessionWeight(0, workingIndex(i), lb(85));
        fit.toggleSet(0, workingIndex(i));
      }
      fit.finishSession();
      expect(nextOpens(), nBy(3, 90));
    });

    test('a free workout keeps no plan', () {
      fit.sessionPicks
        ..clear()
        ..add(squat);
      fit.startSession();
      for (var i = 0; i < 4; i++) {
        fit.toggleSet(0, workingIndex(i));
      }
      fit.finishSession();
      expect(fit.sessions.last.exercises.single.planned, isNull);
      expect(fit.nextTarget(squat)!.move, NextMove.up);
    });
  });

  group('other rules do not count an unticked planned set as done', () {
    void rule(ProgressRule r) => fit.setProgressRule(squat, r);

    test('double progression does not add weight', () {
      rule(const ProgressRule(kind: ProgressKind.double, low: 3, high: 5));
      logSession([5, 5, 5, 5, null]);
      expect(fit.nextTarget(squat)!.move, isNot(NextMove.up));
      expect(nextOpens().map((s) => s.$2).toSet(), {85.0});
    });

    test('AMRAP does not add weight', () {
      rule(const ProgressRule(kind: ProgressKind.amrap));
      logSession([5, 5, 5, 10, null]);
      // One AMRAP miss deloads under the default AMRAP rule.
      expect(fit.nextTarget(squat)!.move, NextMove.deload);
      expect(nextOpens().map((s) => s.$2).toSet(), {75.0});
    });

    test('reps-only does not add a rep', () {
      fit.repsOnly.add(squat);
      logSession([5, 5, 5, 5, null]);
      expect(fit.nextTarget(squat)!.move, NextMove.hold);
    });
  });

  group('AMRAP with a stored plan', () {
    void amrap() {
      fit.setProgressRule(squat, const ProgressRule(kind: ProgressKind.amrap));
      fit.setProgressRule(squat, const ProgressRule(kind: ProgressKind.amrap, fails: 3));
    }

    test('a short first set is a miss even when the last set is big', () {
      amrap();
      logSession([3, 5, 5, 5, 6]);
      expect(fit.nextTarget(squat)!.move, NextMove.hold);
      expect(nextOpens(), nBy(5, 85));
    });

    test('the bonus step is judged against the planned reps', () {
      amrap();
      logSession([5, 5, 5, 5, 9]);
      expect(nextOpens(), nBy(5, 90));
    });

    test('twice the planned reps on the last set gives two steps', () {
      amrap();
      logSession([5, 5, 5, 5, 10]);
      expect(nextOpens(), nBy(5, 95));
    });
  });

  group('continuing a saved workout', () {
    test('restores the unticked planned sets so the plan can still be met', () {
      logSession([5, 5, 5, 5, null]);
      fit.resumeLoggedSession(fit.sessions.last);
      final sets = fit.session!.exercises.single.sets.where((s) => s.kind != SetKind.warmup).toList();
      expect([for (final s in sets) (s.reps, shown(s.weight), s.done, s.planIdx)],
          [for (var i = 0; i < 4; i++) (5, 85.0, true, i), (5, 85.0, false, 4)]);
      fit.toggleSet(0, workingIndex(4));
      fit.finishSession();
      expect(fit.sessions.last.exercises.single.metPlan, isTrue);
      expect(nextOpens(), nBy(5, 90));
    });

    test('restores a missing middle set in plan order', () {
      logSession([5, null, 5, 5, 5]);
      fit.resumeLoggedSession(fit.sessions.last);
      final sets = fit.session!.exercises.single.sets.where((s) => s.kind != SetKind.warmup).toList();
      expect([for (final s in sets) (s.done, s.planIdx)],
          [(true, 0), (false, 1), (true, 2), (true, 3), (true, 4)]);
    });
  });

  group('a zero-rep set with a stored plan', () {
    test('is a miss and the next session uses the planned reps', () {
      logSession([0, 5, 5, 5, 5]);
      expect(fit.nextTarget(squat)!.move, NextMove.hold);
      expect(nextOpens(), nBy(5, 85));
    });

    test('counts toward the deload', () {
      for (var i = 0; i < 3; i++) {
        logSession([0, 5, 5, 5, 5], opensWith: nBy(5, 85));
      }
      expect(fit.stallStreak(squat), 3);
      expect(nextOpens(), nBy(5, 75));
    });
  });

  test('skipping an exercise entirely is not a miss', () {
    fit.toggleRoutineExercise(routineId, deadlift);
    fit.setRoutineSetCount(routineId, deadlift, 1);
    seed(deadlift, 1, 80);
    void run(bool doSquat) {
      fit.startRoutine(routine());
      final s = fit.session!;
      for (final (e, ex) in s.exercises.indexed) {
        if (ex.id == squat && !doSquat) continue;
        for (var i = 0; i < ex.sets.length; i++) {
          if (ex.sets[i].kind != SetKind.warmup) fit.toggleSet(e, i);
        }
      }
      fit.finishSession();
    }

    run(true);
    expect(fit.nextTarget(squat)!.weightKg, closeTo(lb(90), 0.01));
    run(false);
    expect(fit.sessions.last.exercises.map((e) => e.id), [deadlift]);
    expect(fit.nextTarget(squat)!.weightKg, closeTo(lb(90), 0.01));
    expect(fit.nextTarget(squat)!.move, NextMove.up);
    expect(fit.stallStreak(squat), 0);
  });
}
