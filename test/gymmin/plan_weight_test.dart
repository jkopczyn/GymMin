import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/models/live_session.dart';
import 'package:gymmane/models/progression.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'switches.dart';

// A planned set is met only when it is done with its planned reps at no less
// than its planned weight. Weight goes up from the planned weight.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  switchesOffInEachTest();

  late String squat;
  late String routineId;

  double lb(double v) => fit.fromDisplayWeight(v);
  double shown(double kg) => double.parse(fit.weightValue(kg));
  Routine routine() => fit.routineById(routineId)!;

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
    fit.autoProgress = 'weight';
    fit.progressStep[squat] = lb(5);
    routineId = fit.createRoutine('A');
    fit.toggleRoutineExercise(routineId, squat);
    fit.setRoutineSetCount(routineId, squat, 5);
    fit.sessions.add(LoggedSession(DateTime.now().subtract(const Duration(days: 2)), 600,
        [LoggedExercise(squat, 'x', 'quads', [for (var i = 0; i < 5; i++) LoggedSet(5, lb(80))])],
        routineId: routineId));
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

  /// Starts the routine, which must open at 5 by 5 at 85 lb, and records
  /// [done] (reps, lb) on its working sets in order. Entries past the planned
  /// sets are added as extra sets.
  void logSession(List<(int, double)> done) {
    fit.startRoutine(routine());
    final ex = fit.session!.exercises.single;
    expect(working(ex.sets), nBy(5, 85));
    for (var i = 5; i < done.length; i++) {
      ex.sets.add(ex.sets.last.copy());
    }
    for (final (i, (r, w)) in done.indexed) {
      fit.setSessionReps(0, workingIndex(i), r);
      fit.setSessionWeight(0, workingIndex(i), lb(w));
    }
    for (var i = 0; i < done.length; i++) {
      fit.toggleSet(0, workingIndex(i));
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

  List<(int, double)> at(List<double> weights) => [for (final w in weights) (5, w)];

  group('planned 5 by 5 at 85 lb with a stored plan', () {
    test('the last set lowered to 80 is a miss: 5 by 5 at 85', () {
      logSession(at([85, 85, 85, 85, 80]));
      expect(fit.nextTarget(squat)!.move, NextMove.hold);
      expect(nextOpens(), nBy(5, 85));
    });

    test('an extra set at 85 after the lowered set does not rescue it', () {
      logSession(at([85, 85, 85, 85, 80, 85]));
      expect(nextOpens(), nBy(5, 85));
    });

    test('the last set raised to 90 steps from the plan: 5 by 5 at 90', () {
      logSession(at([85, 85, 85, 85, 90]));
      expect(nextOpens(), nBy(5, 90));
    });

    test('every set raised to 90 steps from 90: 5 by 5 at 95', () {
      logSession(at([90, 90, 90, 90, 90]));
      expect(nextOpens(), nBy(5, 95));
    });

    test('sets raised to different weights step from the plan', () {
      logSession(at([90, 90, 90, 90, 95]));
      expect(nextOpens(), nBy(5, 90));
    });

    test('every set lowered to 80 is a miss: 5 by 5 at 85', () {
      logSession(at([80, 80, 80, 80, 80]));
      expect(nextOpens(), nBy(5, 85));
    });

    test('every set raised to 90 with a short set is a miss: 5 by 5 at 85', () {
      logSession([(5, 90), (5, 90), (5, 90), (5, 90), (3, 90)]);
      expect(nextOpens(), nBy(5, 85));
    });

    test('a lowered last set three sessions in a row gives the deload', () {
      for (var i = 0; i < 3; i++) {
        logSession(at([85, 85, 85, 85, 80]));
      }
      expect(fit.stallStreak(squat), 3);
      expect(fit.nextTarget(squat)!.move, NextMove.deload);
      expect(nextOpens(), nBy(5, 75));
    });

    test('every set lowered three sessions in a row gives the deload', () {
      for (var i = 0; i < 3; i++) {
        logSession(at([80, 80, 80, 80, 80]));
      }
      expect(fit.stallStreak(squat), 3);
      expect(nextOpens(), nBy(5, 75));
    });

    test('the planned weights survive saving the logged session', () {
      logSession(at([85, 85, 85, 85, 80]));
      final saved = LoggedSession.fromJson(fit.sessions.last.toJson());
      fit.sessions
        ..removeLast()
        ..add(saved);
      expect(nextOpens(), nBy(5, 85));
    });

    test('the planned weights survive a parked session being restored', () {
      fit.startRoutine(routine());
      fit.session = WorkoutSession.fromJson(fit.session!.toJson());
      fit.setSessionWeight(0, workingIndex(4), lb(80));
      for (var i = 0; i < 5; i++) {
        fit.toggleSet(0, workingIndex(i));
      }
      fit.finishSession();
      expect(nextOpens(), nBy(5, 85));
    });

    test('continuing a saved workout keeps the planned weights', () {
      logSession(at([85, 85, 85, 85, 80]));
      fit.resumeLoggedSession(fit.sessions.last);
      fit.finishSession();
      expect(nextOpens(), nBy(5, 85));
    });
  });

  group('at a place with other plates', () {
    void moveToBigPlates() {
      final gym = fit.addPlace('Gym', equipment: {'Barbell'});
      fit.setActivePlace(gym);
      fit.setPlaceBar(gym, lb(45));
      fit.setPlatePairs(gym, lb(25), 2);
    }

    void loadable(List<(int, double)> sets) {
      for (final (_, w) in sets) {
        expect(fit.loadableTotal(w, 45), w, reason: '$w');
      }
    }

    test('a miss holds at the planned weight resolved to what loads', () {
      logSession(at([85, 85, 85, 85, 80]));
      moveToBigPlates();
      final next = nextOpens();
      loadable(next);
      // As before planned weights were kept: the hold resolves down.
      expect(next, nBy(5, 45));
    });

    test('a met plan steps up from the planned weight to what loads', () {
      logSession(at([85, 85, 85, 85, 90]));
      moveToBigPlates();
      final next = nextOpens();
      loadable(next);
      expect(next, nBy(5, 95));
      expect(fit.nextTarget(squat)!.move, NextMove.up);
    });
  });

  group('a stored plan of reps only, saved before planned weights were kept', () {
    void addRepsOnlyPlan(List<double> weights) => fit.sessions.add(LoggedSession.fromJson({
          'd': DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
          'dur': 600,
          'ex': [
            {
              'id': squat,
              'n': 'Squat',
              'p': 'quads',
              's': [for (final (i, w) in weights.indexed) {'r': 5, 'w': lb(w), 'pi': i}],
              'pl': [5, 5, 5, 5, 5],
            }
          ],
          'r': routineId,
        }));

    test('still compares reps only, as before', () {
      addRepsOnlyPlan([85, 85, 85, 85, 80]);
      expect(fit.sessions.last.exercises.single.metPlan, isTrue);
      expect(nextOpens(), nBy(5, 90));
    });
  });

  group('routine sessions saved before plans were kept', () {
    void addOld(List<(int, double)> sets) => fit.sessions.add(LoggedSession.fromJson({
          'd': DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
          'dur': 600,
          'ex': [
            {
              'id': squat,
              'n': 'Squat',
              'p': 'quads',
              's': [for (final (r, w) in sets) {'r': r, 'w': lb(w)}],
            }
          ],
          'r': routineId,
        }));

    test('85,85,85,85,80 gives 5 by 5 at 85', () {
      addOld(at([85, 85, 85, 85, 80]));
      expect(nextOpens(), nBy(5, 85));
    });

    test('85,85,85,85,80 and a sixth set at 85 gives 5 by 5 at 85', () {
      addOld(at([85, 85, 85, 85, 80, 85]));
      expect(nextOpens(), nBy(5, 85));
    });

    test('85,85,85,85,90 gives 5 by 5 at 90', () {
      addOld(at([85, 85, 85, 85, 90]));
      expect(nextOpens(), nBy(5, 90));
    });

    test('five sets at 85 with the last at 3 reps gives 5 by 5 at 85', () {
      addOld([(5, 85), (5, 85), (5, 85), (5, 85), (3, 85)]);
      expect(nextOpens(), nBy(5, 85));
    });

    test('a tie between weights reads the heavier as planned', () {
      addOld(at([85, 85, 90, 90, 80]));
      expect(nextOpens(), nBy(5, 90));
    });
  });

  group('the model check', () {
    LoggedExercise ex(List<(int, double)> sets, List<double>? kg) => LoggedExercise('x', 'x', 'quads',
        [for (final (i, (r, w)) in sets.indexed) LoggedSet(r, w, planIdx: i)],
        planned: [for (final _ in sets) 5], plannedKg: kg);

    test('a set within the tolerance of its planned weight meets it', () {
      expect(ex([(5, 38.55), (5, 38.54)], [38.555, 38.555]).metPlan, isTrue);
    });

    test('a lighter set misses', () {
      expect(ex([(5, 40), (5, 37)], [40, 40]).metPlan, isFalse);
      expect(ex([(5, 40), (5, 37)], [40, 40]).didPlan, isTrue);
    });

    test('for an assisted exercise a heavier set misses and a lighter one meets', () {
      expect(ex([(5, 40), (5, 42)], [40, 40]).meetsPlan(assisted: true), isFalse);
      expect(ex([(5, 40), (5, 37)], [40, 40]).meetsPlan(assisted: true), isTrue);
    });

    test('with no planned weights only reps count', () {
      expect(ex([(5, 40), (5, 37)], null).metPlan, isTrue);
    });

    test('planned weights round-trip through JSON', () {
      final e = LoggedExercise.fromJson(ex([(5, 40), (5, 37)], [40, 40]).toJson());
      expect(e.plannedKg, [40.0, 40.0]);
    });
  });

  test('a first session with planned reps keeps no planned weights, so typed weights count', () {
    fit.sessions.clear();
    routine().plan[squat] = [for (var i = 0; i < 5; i++) const PlannedSet(reps: 5)];
    fit.startRoutine(routine());
    expect(fit.session!.exercises.single.planned, isNotEmpty);
    expect(fit.session!.exercises.single.plannedKg, isNull);
    for (final (i, w) in <double>[85, 85, 85, 85, 80].indexed) {
      fit.setSessionWeight(0, workingIndex(i), lb(w));
    }
    for (var i = 0; i < 5; i++) {
      fit.toggleSet(0, workingIndex(i));
    }
    fit.finishSession();
    expect(nextOpens(), nBy(5, 90));
  });

  test('a reps-only exercise keeps no planned weights', () {
    fit.repsOnly.add(squat);
    fit.startRoutine(routine());
    expect(fit.session!.exercises.single.planned, isNotEmpty);
    expect(fit.session!.exercises.single.plannedKg, isNull);
    fit.discardSession();
  });

  test('a lowered set under AMRAP is a miss', () {
    // Set twice, as the strict progression tests do, so that fails: 3 holds.
    fit.setProgressRule(squat, const ProgressRule(kind: ProgressKind.amrap));
    fit.setProgressRule(squat, const ProgressRule(kind: ProgressKind.amrap, fails: 3));
    logSession([(5, 85), (5, 85), (5, 85), (5, 85), (8, 80)]);
    expect(fit.nextTarget(squat)!.move, NextMove.hold);
  });
}
