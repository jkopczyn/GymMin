import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/models/live_session.dart';
import 'package:gymmane/models/progression.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'switches.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  switchesOffInEachTest();

  late String place;
  late String dl;

  double lb(double v) => fit.fromDisplayWeight(v);
  double shown(double kg) => double.parse(fit.weightValue(kg));

  void homePlates() {
    place = fit.addPlace('Home', equipment: {'Barbell', 'Dumbbell'});
    fit.setActivePlace(place);
    fit.setPlaceBar(place, lb(45));
    for (final p in <double>[45, 25, 10, 5, 2.5]) {
      fit.setPlatePairs(place, lb(p), 1);
    }
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.resetAllData();
    fit.onboarded = true;
    fit.setUnits('lb');
    dl = fit.matchExerciseByName('Barbell Deadlift')!.id;
  });

  tearDown(() {
    if (fit.session != null) fit.saveAndExit();
  });

  List<double> warmupsFor(String id, double workingLb) {
    fit.sessionPicks
      ..clear()
      ..add(id);
    fit.startSession();
    final sets = fit.session!.exercises.single.sets;
    sets.removeWhere((s) => s.kind == SetKind.warmup);
    for (final s in sets) {
      s.weight = lb(workingLb);
    }
    fit.addWarmupSets(0);
    final out = [for (final s in fit.session!.exercises.single.sets) if (s.kind == SetKind.warmup) shown(s.weight)];
    fit.saveAndExit();
    return out;
  }

  void logged(int days, double w, List<int> reps) => fit.sessions.add(LoggedSession(
      DateTime.now().subtract(Duration(days: days)), 600,
      [LoggedExercise(dl, 'Deadlift', 'back', [for (final r in reps) LoggedSet(r, lb(w))])]));

  group('a typed minimum with plates', () {
    test('no minimum keeps the current warm-ups and deloads', () {
      homePlates();
      expect(fit.minimumKgFor(dl), isNull);
      expect(warmupsFor(dl, 100), [45, 60, 80]);
      expect(shown(fit.deloadWeight(dl, lb(70))), 65);
      expect(warmupsFor(dl, 45), [45]);
    });

    test('100 lb warms up at 65 and 80', () {
      homePlates();
      fit.setExerciseMin(dl, 65);
      expect(shown(fit.minimumKgFor(dl)!), 65);
      expect(warmupsFor(dl, 100), [65, 80]);
    });

    test('a working weight at the minimum gets no warm-up', () {
      homePlates();
      fit.setExerciseMin(dl, 65);
      expect(warmupsFor(dl, 65), isEmpty);
    });

    test('the floor rounds up to the lightest loadable weight', () {
      homePlates();
      fit.setExerciseMin(dl, 63);
      expect(warmupsFor(dl, 100), [65, 80]);
    });

    test('a deload never goes under the minimum', () {
      homePlates();
      fit.setExerciseMin(dl, 65);
      expect(shown(fit.deloadWeight(dl, lb(70))), 65);
      fit.setProgressRule(dl, fit.progressRule(dl).copyWith(deloadPct: 30));
      expect(shown(fit.deloadWeight(dl, lb(70))), 65);
      expect(shown(fit.deloadWeight(dl, lb(100))), 70);
    });

    test('a deload from under the minimum holds the weight', () {
      homePlates();
      fit.setExerciseMin(dl, 65);
      expect(shown(fit.deloadWeight(dl, lb(60))), 60);
    });

    test('the first opening weight with no history starts at the minimum', () {
      homePlates();
      fit.setExerciseMin(dl, 65);
      fit.sessionPicks
        ..clear()
        ..add(dl);
      fit.startSession();
      final working = [for (final s in fit.session!.exercises.single.sets) if (s.kind != SetKind.warmup) shown(s.weight)];
      expect(working, everyElement(65));
    });

    test('a weight from history below the minimum is not raised to it', () {
      homePlates();
      logged(2, 55, [5, 5, 5]);
      fit.setExerciseMin(dl, 65);
      fit.sessionPicks
        ..clear()
        ..add(dl);
      fit.startSession();
      final working = [for (final s in fit.session!.exercises.single.sets) if (s.kind != SetKind.warmup) shown(s.weight)];
      expect(working, isNotEmpty);
      expect(working, everyElement(lessThan(65)));
    });

    test('the planned warm-up weight is floored, and dropped at the working weight', () {
      homePlates();
      fit.setExerciseMin(dl, 65);
      final r = fit.createRoutine('A');
      fit.toggleRoutineExercise(r, dl);
      fit.setPlannedSets(r, dl, [const PlannedSet(kind: SetKind.warmup), const PlannedSet()]);
      logged(2, 75, [5]);
      fit.startRoutine(fit.routines.single);
      final warm = [for (final s in fit.session!.exercises.single.sets) if (s.kind == SetKind.warmup) shown(s.weight)];
      expect(warm, [65]);
      fit.saveAndExit();
      fit.sessions.clear();
      logged(2, 65, [5]);
      fit.startRoutine(fit.routines.single);
      final sets = fit.session!.exercises.single.sets;
      expect(sets.where((s) => s.kind == SetKind.warmup), isEmpty);
      expect(sets.map((s) => shown(s.weight)), [65]);
    });
  });

  group('a typed minimum without plates', () {
    test('it is a plain floor and steps on it merge', () {
      expect(warmupsFor(dl, 100), [40, 60, 80]);
      fit.setExerciseMin(dl, 65);
      expect(warmupsFor(dl, 100), [65, 80]);
      expect(shown(fit.deloadWeight(dl, lb(70))), 65);
    });

    test('a weight stack floors to the lightest plate at or above it', () {
      final m = fit.allExercises.firstWhere((e) => e.equipment == 'Machine' && !fit.isAssisted(e.id)).id;
      fit.setWeightStack(m, [lb(10), lb(20), lb(30), lb(40), lb(50), lb(60)]);
      expect(warmupsFor(m, 60), [20, 40, 50]);
      fit.setExerciseMin(m, 25);
      expect(warmupsFor(m, 60), [30, 40, 50]);
    });
  });

  group('the place floor minimum', () {
    test('an exercise set to the floor minimum follows the place value', () {
      homePlates();
      fit.setPlaceFloorMin(place, lb(65));
      fit.useFloorMin(dl);
      expect(fit.usesFloorMin(dl), isTrue);
      expect(warmupsFor(dl, 100), [65, 80]);
      fit.setPlaceFloorMin(place, lb(75));
      expect(warmupsFor(dl, 100), [75, 80]);
    });

    test('a place with no floor minimum gives the current behaviour', () {
      homePlates();
      fit.useFloorMin(dl);
      expect(fit.minimumKgFor(dl), isNull);
      expect(warmupsFor(dl, 100), [45, 60, 80]);
    });

    test('another place has its own value', () {
      homePlates();
      final home = place;
      fit.setPlaceFloorMin(home, lb(65));
      fit.useFloorMin(dl);
      final gym = fit.addPlace('Gym', equipment: {'Barbell'});
      fit.setActivePlace(gym);
      expect(fit.minimumKgFor(dl), isNull);
      fit.setActivePlace(home);
      expect(shown(fit.minimumKgFor(dl)!), 65);
    });

    test('a typed minimum replaces the floor choice and clearing returns to none', () {
      homePlates();
      fit.setPlaceFloorMin(place, lb(65));
      fit.useFloorMin(dl);
      fit.setExerciseMin(dl, 70);
      expect(fit.usesFloorMin(dl), isFalse);
      expect(shown(fit.minimumKgFor(dl)!), 70);
      fit.setExerciseMin(dl, null);
      expect(fit.minimumKgFor(dl), isNull);
      expect(fit.usesFloorMin(dl), isFalse);
    });
  });

  group('saving', () {
    Map<String, dynamic> saved() => jsonDecode(jsonEncode(fit.toJson())) as Map<String, dynamic>;

    void setUpChoices() {
      homePlates();
      fit.setPlaceFloorMin(place, lb(65));
      fit.useFloorMin(dl);
      fit.setExerciseMin(fit.matchExerciseByName('Barbell Bench Press')!.id, 50);
    }

    void expectChoices() {
      final bench = fit.matchExerciseByName('Barbell Bench Press')!.id;
      expect(fit.usesFloorMin(dl), isTrue);
      expect(shown(fit.minimumKgFor(dl)!), 65);
      expect(shown(fit.minimumKgFor(bench)!), 50);
      expect(shown(fit.places.single.floorMin!), 65);
    }

    test('survives save and load', () async {
      setUpChoices();
      final data = saved();
      fit.resetAllData();
      expect(fit.minimumKgFor(dl), isNull);
      await Store.instance.save(data);
      fit.loadFromStore();
      expectChoices();
    });

    test('survives a backup round trip', () {
      setUpChoices();
      final backup = saved();
      fit.resetAllData();
      expect(fit.minimumKgFor(dl), isNull);
      fit.applyBackup(backup);
      expectChoices();
    });

    test('absent keys load as empty', () async {
      setUpChoices();
      final data = saved()
        ..remove('minKg')
        ..remove('minFloor');
      for (final p in data['places'] as List) {
        (p as Map).remove('fm');
      }
      fit.applyBackup(data);
      expect(fit.usesFloorMin(dl), isFalse);
      expect(fit.minimumKgFor(dl), isNull);
      expect(fit.places.single.floorMin, isNull);
    });
  });

  group('warm-ups against the final working sets', () {
    List<double> warmOf(List<SessionSet> sets) => [for (final s in sets) if (s.kind == SetKind.warmup) shown(s.weight)];
    List<double> workOf(List<SessionSet> sets) => [for (final s in sets) if (s.kind != SetKind.warmup) shown(s.weight)];

    test('a typed routine working weight under the floored warm-up drops the warm-up', () {
      homePlates();
      fit.setExerciseMin(dl, 65);
      logged(2, 100, [5]);
      final r = fit.createRoutine('A');
      fit.toggleRoutineExercise(r, dl);
      fit.setPlannedSets(r, dl, [const PlannedSet(kind: SetKind.warmup), PlannedSet(weightKg: lb(60))]);
      fit.startRoutine(fit.routines.single);
      final sets = fit.session!.exercises.single.sets;
      expect(workOf(sets), [60]);
      expect(warmOf(sets), isEmpty);
    });

    test('a warm-up typed into the routine plan is kept', () {
      homePlates();
      fit.setExerciseMin(dl, 65);
      logged(2, 100, [5]);
      final r = fit.createRoutine('A');
      fit.toggleRoutineExercise(r, dl);
      fit.setPlannedSets(
          r, dl, [PlannedSet(kind: SetKind.warmup, weightKg: lb(70)), PlannedSet(weightKg: lb(60))]);
      fit.startRoutine(fit.routines.single);
      expect(warmOf(fit.session!.exercises.single.sets), [70]);
    });

    test('a lighter week drops warm-ups that reach the remaining work', () {
      homePlates();
      fit.setExerciseMin(dl, 65);
      fit.toggleAutoWarmup(dl);
      fit.setProgressRule(dl, fit.progressRule(dl).copyWith(kind: ProgressKind.manual));
      logged(2, 70, [5, 5, 5, 5]);
      fit.sessionPicks
        ..clear()
        ..add(dl);
      fit.startSession();
      expect(warmOf(fit.session!.exercises.single.sets), [65]);
      fit.saveAndExit();
      fit.deloadEvery = 4;
      fit.deloadFrom = DateTime.now().subtract(const Duration(days: 21));
      expect(fit.deloadWeek, isTrue);
      fit.sessionPicks
        ..clear()
        ..add(dl);
      fit.startSession();
      final sets = fit.session!.exercises.single.sets;
      expect(workOf(sets), everyElement(65));
      expect(warmOf(sets), isEmpty);
    });

    test('a lighter week with no minimum keeps today\'s warm-ups', () {
      homePlates();
      fit.toggleAutoWarmup(dl);
      fit.setProgressRule(dl, fit.progressRule(dl).copyWith(kind: ProgressKind.manual));
      logged(2, 70, [5, 5, 5, 5]);
      fit.deloadEvery = 4;
      fit.deloadFrom = DateTime.now().subtract(const Duration(days: 21));
      fit.sessionPicks
        ..clear()
        ..add(dl);
      fit.startSession();
      final sets = fit.session!.exercises.single.sets;
      expect(workOf(sets), everyElement(60));
      expect(warmOf(sets), [45, 55]);
    });
  });

  group('a minimum the equipment cannot reach', () {
    test('plates that cannot reach it behave as if there were no minimum', () {
      fit.setUnits('kg');
      place = fit.addPlace('Home', equipment: {'Barbell'});
      fit.setActivePlace(place);
      fit.setPlaceBar(place, 20);
      fit.setPlatePairs(place, 10, 1);
      List<double> opener() {
        fit.sessionPicks
          ..clear()
          ..add(dl);
        fit.startSession();
        final out = [for (final s in fit.session!.exercises.single.sets) s.weight];
        fit.saveAndExit();
        return out;
      }

      final none = (opener(), warmupsFor(dl, 40), fit.deloadWeight(dl, 40));
      fit.setExerciseMin(dl, 60);
      expect(fit.minimumKgFor(dl), 60);
      expect(opener(), none.$1);
      expect(warmupsFor(dl, 40), none.$2);
      expect(fit.deloadWeight(dl, 40), none.$3);
    });

    test('a stack that cannot reach it behaves as if there were no minimum', () {
      final m = fit.allExercises.firstWhere((e) => e.equipment == 'Machine' && !fit.isAssisted(e.id)).id;
      fit.setWeightStack(m, [lb(10), lb(20), lb(30), lb(40), lb(50), lb(60)]);
      fit.setExerciseMin(m, 70);
      expect(warmupsFor(m, 60), [20, 40, 50]);
      expect(shown(fit.deloadWeight(m, lb(60))), 50);
    });
  });
}
