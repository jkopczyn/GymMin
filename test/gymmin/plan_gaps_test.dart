import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/models/live_session.dart';
import 'package:gymmane/models/progression.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'switches.dart';

// Three gaps left after planned weights were kept: AMRAP after a weight
// miss, continuing a saved workout, and a first session's planned weights.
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

  void logSession(List<(int, double)> done) {
    fit.startRoutine(routine());
    final ex = fit.session!.exercises.single;
    expect(working(ex.sets), nBy(5, 85));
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

  group('AMRAP after a weight miss', () {
    setUp(() {
      // Set twice, as the strict progression tests do, so that fails: 3 holds.
      fit.setProgressRule(squat, const ProgressRule(kind: ProgressKind.amrap));
      fit.setProgressRule(squat, const ProgressRule(kind: ProgressKind.amrap, fails: 3));
    });

    test('holds every planned set at the planned weight', () {
      logSession([(5, 85), (5, 85), (5, 85), (5, 85), (8, 80)]);
      expect(fit.nextTarget(squat)!.move, NextMove.hold);
      expect(nextOpens(), nBy(5, 85));
    });

    test('deloads from the planned weight', () {
      for (var i = 0; i < 3; i++) {
        logSession([(5, 85), (5, 85), (5, 85), (5, 85), (8, 80)]);
      }
      expect(fit.nextTarget(squat)!.move, NextMove.deload);
      expect(nextOpens(), nBy(5, 75));
    });
  });

  /// A saved routine session with a stored plan of [plan] reps at [kg] lb
  /// per set, done as [done] (reps, lb) in plan order.
  void addPlanned(List<int> plan, List<double> kg, List<(int, double)> done, {int daysAgo = 1}) =>
      fit.sessions.add(LoggedSession.fromJson({
        'd': DateTime.now().subtract(Duration(days: daysAgo)).toIso8601String(),
        'dur': 600,
        'ex': [
          {
            'id': squat,
            'n': 'Squat',
            'p': 'quads',
            's': [for (final (i, (r, w)) in done.indexed) {'r': r, 'w': lb(w), 'pi': i}],
            'pl': plan,
            'pk': [for (final w in kg) lb(w)],
          }
        ],
        'r': routineId,
      }));

  group('AMRAP after a miss with different planned sets', () {
    setUp(() {
      fit.sessions.clear();
      fit.setProgressRule(squat, const ProgressRule(kind: ProgressKind.amrap));
      fit.setProgressRule(squat, const ProgressRule(kind: ProgressKind.amrap, fails: 3));
    });

    test('a hold keeps each planned set\'s own reps and weight', () {
      addPlanned([5, 5, 5, 3, 3], [85, 85, 85, 90, 90], [(5, 85), (5, 85), (5, 85), (3, 80), (3, 90)]);
      expect(fit.nextTarget(squat)!.move, NextMove.hold);
      expect(nextOpens(), [(5, 85.0), (5, 85.0), (5, 85.0), (3, 90.0), (3, 90.0)]);
    });

    test('a deload lowers each planned set from its own weight', () {
      for (var d = 3; d >= 1; d--) {
        addPlanned([5, 5, 5, 3, 3], [85, 85, 85, 90, 90], [(5, 85), (5, 85), (5, 85), (3, 80), (3, 90)], daysAgo: d);
      }
      expect(fit.nextTarget(squat)!.move, NextMove.deload);
      expect(nextOpens(), [(5, 75.0), (5, 75.0), (5, 75.0), (3, 80.0), (3, 80.0)]);
    });
  });

  test('the note suggestion for working set 1 comes from last week\'s working set 1', () {
    fit.sessions
      ..clear()
      ..add(LoggedSession(DateTime.now().subtract(const Duration(days: 1)), 600, [
        LoggedExercise(squat, 'x', 'quads', [
          LoggedSet(5, lb(45), kind: SetKind.warmup, note: 'warm-up note'),
          for (var i = 0; i < 5; i++) LoggedSet(5, lb(80), planIdx: i, note: i == 0 ? 'first set note' : ''),
        ], planned: [5, 5, 5, 5, 5], plannedKg: [for (var i = 0; i < 5; i++) lb(80)]),
      ], routineId: routineId));
    fit.startRoutine(routine());
    expect(fit.session!.exercises.single.sets.first.kind, isNot(SetKind.warmup));
    expect(fit.previousSet(squat, 0, exIdx: 0)?.note, 'first set note');
  });

  test('a planned weight of 0 is shown, not hidden', () {
    expect(fit.plannedSetLabel(5, 0, id: squat), fit.loggedSetLabel(LoggedSet(5, 0), id: squat));
    expect(fit.plannedSetLabel(5, null, id: squat), '×5');
  });

  group('continuing a saved workout', () {
    test('puts a missing planned set back at its planned weight', () {
      fit.startRoutine(routine());
      fit.setSessionWeight(0, workingIndex(0), lb(95));
      for (var i = 0; i < 4; i++) {
        fit.toggleSet(0, workingIndex(i));
      }
      fit.finishSession();
      fit.resumeLoggedSession(fit.sessions.last);
      final st = fit.session!.exercises.single.sets[workingIndex(4)];
      expect(st.done, isFalse);
      expect(st.planIdx, 4);
      expect(shown(st.weight), 85);
    });

    test('without planned weights falls back to the heaviest working weight', () {
      fit.sessions.add(LoggedSession.fromJson({
        'd': DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
        'dur': 600,
        'ex': [
          {
            'id': squat,
            'n': 'Squat',
            'p': 'quads',
            's': [
              {'r': 5, 'w': lb(85), 'pi': 0},
              {'r': 5, 'w': lb(90), 'pi': 1},
            ],
            'pl': [5, 5, 5],
          }
        ],
        'r': routineId,
      }));
      fit.resumeLoggedSession(fit.sessions.last);
      final st = fit.session!.exercises.single.sets[workingIndex(2)];
      expect(st.planIdx, 2);
      expect(shown(st.weight), 90);
    });
  });

  group('a first session', () {
    setUp(() => fit.sessions.clear());

    test('stores a planned weight only for sets the routine gave one', () {
      routine().plan[squat] = [
        PlannedSet(reps: 5, weightKg: lb(85)),
        for (var i = 0; i < 4; i++) const PlannedSet(reps: 5),
      ];
      fit.startRoutine(routine());
      final kg = fit.session!.exercises.single.plannedKg!;
      expect(kg.length, 5);
      expect(shown(kg.first!), 85);
      expect(kg.skip(1), everyElement(isNull));
    });

    test('a typed weight on a set without a planned weight still counts', () {
      routine().plan[squat] = [
        PlannedSet(reps: 5, weightKg: lb(85)),
        for (var i = 0; i < 4; i++) const PlannedSet(reps: 5),
      ];
      fit.startRoutine(routine());
      fit.setSessionWeight(0, workingIndex(0), lb(85));
      for (var i = 1; i < 5; i++) {
        fit.setSessionWeight(0, workingIndex(i), lb(40));
      }
      for (var i = 0; i < 5; i++) {
        fit.toggleSet(0, workingIndex(i));
      }
      fit.finishSession();
      expect(fit.sessions.last.exercises.single.metPlan, isTrue);
    });

    test('a weight on every planned set stores all of them', () {
      routine().plan[squat] = [for (var i = 0; i < 5; i++) PlannedSet(reps: 5, weightKg: lb(85))];
      fit.startRoutine(routine());
      expect([for (final w in fit.session!.exercises.single.plannedKg!) shown(w!)], [85, 85, 85, 85, 85]);
    });
  });
}
