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

  group('sessions without a plan keep the old behaviour', () {
    test('a session saved before plans were kept progresses from its logged sets', () {
      fit.sessions.add(LoggedSession(DateTime.now().subtract(const Duration(days: 1)), 600,
          [LoggedExercise(squat, 'x', 'quads', [for (var i = 0; i < 4; i++) LoggedSet(5, lb(85))])],
          routineId: routineId));
      expect(nextOpens(), nBy(5, 90));
    });

    test('a first session with no history keeps no plan, so typed reps set the target', () {
      fit.toggleRoutineExercise(routineId, squat);
      fit.toggleRoutineExercise(routineId, deadlift);
      fit.setRoutineSetCount(routineId, deadlift, 3);
      fit.startRoutine(routine());
      expect(fit.session!.exercises.single.planned, isNull);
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
}
