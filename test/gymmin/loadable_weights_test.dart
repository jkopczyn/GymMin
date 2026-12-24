import 'package:flutter_test/flutter_test.dart';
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
  late String bench;

  double lb(double v) => fit.fromDisplayWeight(v);
  double shown(double kg) => double.parse(fit.weightValue(kg));

  void homePlates({bool small = true}) {
    place = fit.addPlace('Home', equipment: {'Barbell', 'Dumbbell'});
    fit.setActivePlace(place);
    fit.setPlaceBar(place, lb(45));
    for (final p in <double>[45, 25, 10, 5, if (small) 2.5]) {
      fit.setPlatePairs(place, lb(p), 1);
    }
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.resetAllData();
    fit.onboarded = true;
    fit.setUnits('lb');
    bench = fit.matchExerciseByName('Barbell Bench Press')!.id;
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

  group('warm-ups on a barbell', () {
    test('a 60 lb working weight warms up with the empty bar only', () {
      homePlates();
      expect(warmupsFor(bench, 60), [45]);
    });

    test('a 135 lb working weight gives loadable ramps', () {
      homePlates();
      expect(warmupsFor(bench, 135), [50, 80, 105]);
    });

    test('removing the 2.5 lb pair changes the ramps to what can be loaded', () {
      homePlates(small: false);
      expect(warmupsFor(bench, 135), [45, 75, 105]);
    });

    test('working weights from 45 to 100 lb never go under the bar and never repeat', () {
      homePlates();
      for (var w = 45.0; w <= 100; w += 5) {
        final warm = warmupsFor(bench, w);
        expect(warm, isNotEmpty, reason: '$w');
        expect(warm.toSet().length, warm.length, reason: '$w: $warm');
        for (final v in warm) {
          expect(v, greaterThanOrEqualTo(45), reason: '$w: $warm');
          expect(v, lessThanOrEqualTo(w), reason: '$w: $warm');
          expect(fit.loadableTotal(v, 45), v, reason: '$w: $warm');
        }
      }
      expect(warmupsFor(bench, 100), [45, 60, 80]);
    });

    test('automatic warm-ups at session start use the same weights', () {
      homePlates();
      fit.sessions.add(LoggedSession(DateTime.now().subtract(const Duration(days: 2)), 600,
          [LoggedExercise(bench, 'Bench', 'chest', [for (var i = 0; i < 5; i++) LoggedSet(5, lb(135))])]));
      fit.toggleAutoWarmup(bench);
      fit.sessionPicks
        ..clear()
        ..add(bench);
      fit.startSession();
      final warm = [for (final s in fit.session!.exercises.single.sets) if (s.kind == SetKind.warmup) shown(s.weight)];
      expect(warm, [50, 80, 105]);
    });

    test('the planned warm-up weight is loadable', () {
      homePlates();
      fit.sessions.add(LoggedSession(DateTime.now().subtract(const Duration(days: 2)), 600,
          [LoggedExercise(bench, 'Bench', 'chest', [LoggedSet(5, lb(75))])]));
      final r = fit.createRoutine('A');
      fit.toggleRoutineExercise(r, bench);
      fit.setPlannedSets(r, bench, [const PlannedSet(kind: SetKind.warmup), const PlannedSet()]);
      fit.startRoutine(fit.routines.single);
      final warm = fit.session!.exercises.single.sets.firstWhere((s) => s.kind == SetKind.warmup);
      expect(shown(warm.weight), 45);
    });

    test('without plate information warm-ups round as before', () {
      expect(warmupsFor(bench, 60), [25, 35, 50]);
    });
  });

  group('other equipment is unchanged', () {
    test('dumbbells keep rounding to the plate step', () {
      homePlates();
      final db = fit.allExercises.firstWhere((e) => e.equipment == 'Dumbbell' && !fit.isAssisted(e.id)).id;
      expect(warmupsFor(db, 60), [25, 35, 50]);
    });

    test('a machine with a weight stack keeps snapping to the stack', () {
      homePlates();
      final m = fit.allExercises.firstWhere((e) => e.equipment == 'Machine' && !fit.isAssisted(e.id)).id;
      fit.setWeightStack(m, [lb(10), lb(20), lb(30), lb(40), lb(50), lb(60)]);
      expect(warmupsFor(m, 60), [20, 40, 50]);
    });
  });

  group('the Warm-up Sets tool', () {
    test('uses the place bar and plates', () {
      homePlates();
      fit.warmupTarget = lb(135);
      expect(fit.warmupSets.map((s) => s.weight), [50, 80, 105, 120]);
      fit.warmupTarget = lb(60);
      expect(fit.warmupSets.map((s) => s.weight), [45, 50]);
      expect(fit.warmupSets.map((s) => s.pct), ['40%', '90%']);
    });

    test('rounds as before without plate information', () {
      fit.warmupTarget = lb(60);
      expect(fit.warmupSets.map((s) => s.weight), [25, 35, 50, 55]);
    });
  });

  group('opening and progression weights', () {
    test('a barbell exercise with no history opens on the bar', () {
      homePlates();
      fit.sessionPicks
        ..clear()
        ..add(bench);
      fit.startSession();
      for (final s in fit.session!.exercises.single.sets) {
        expect(shown(s.weight), 45);
      }
    });

    test('without plate information the opening weight is as before', () {
      fit.sessionPicks
        ..clear()
        ..add(bench);
      fit.startSession();
      expect(fit.session!.exercises.single.sets.first.weight, 20);
    });

    void logged(int days, double w, int reps, [int first = 5]) => fit.sessions.add(LoggedSession(
        DateTime.now().subtract(Duration(days: days)), 600,
        [LoggedExercise(bench, 'Bench', 'chest', [LoggedSet(first, lb(w)), for (var i = 0; i < 4; i++) LoggedSet(reps, lb(w))])]));

    test('a step up lands on a loadable weight', () {
      homePlates(small: false);
      fit.progressStep[bench] = lb(5);
      logged(2, 65, 5);
      expect(shown(fit.nextTarget(bench)!.weightKg), 75);
    });

    test('a step up that is already loadable is unchanged', () {
      homePlates();
      fit.progressStep[bench] = lb(5);
      logged(2, 65, 5);
      expect(shown(fit.nextTarget(bench)!.weightKg), 70);
    });

    test('a deload lands on a loadable weight and not under the bar', () {
      homePlates(small: false);
      fit.progressStep[bench] = lb(5);
      for (final d in [9, 6, 3]) {
        logged(d, 95, 3);
      }
      final next = fit.nextTarget(bench)!;
      expect(next.deload, isTrue);
      expect(shown(next.weightKg), 75);
    });

    test('a deload from the empty bar stays on the bar', () {
      homePlates();
      fit.progressStep[bench] = lb(5);
      for (final d in [9, 6, 3]) {
        logged(d, 45, 3);
      }
      final next = fit.nextTarget(bench)!;
      expect(next.deload, isTrue);
      expect(shown(next.weightKg), 45);
    });
  });

  group('loadable totals with exchanged plates', () {
    void stock(double bar, Map<double, int> pairs) {
      place = fit.addPlace('Home', equipment: {'Barbell'});
      fit.setActivePlace(place);
      fit.setPlaceBar(place, lb(bar));
      pairs.forEach((p, n) => fit.setPlatePairs(place, lb(p), n));
    }

    test('the next weight above swaps plates when it has to', () {
      stock(45, {35: 1, 25: 2});
      expect(fit.platesAbove(115, 45), 145);
      expect(fit.platesAbove(145, 45), 165);
      expect(fit.platesAbove(165, 45), 215);
      expect(fit.platesAbove(215, 45), isNull);
    });

    test('the heaviest weight at or under a target swaps plates when it has to', () {
      stock(45, {35: 1, 25: 2});
      expect(fit.loadableTotal(150, 45), 145);
      expect(fit.platesPerSide(145, 45).map((p) => (p.weight, p.count)), [(25.0, 2)]);
      expect(fit.loadableTotal(144.9, 45), 115);
    });

    test('lb values that went through kg still compare equal', () {
      stock(45, {45: 1, 25: 1, 10: 1, 5: 1, 2.5: 1});
      expect(fit.loadableTotal(fit.toDisplayWeight(lb(80)), 45), 80);
      expect(fit.loadableTotal(fit.toDisplayWeight(lb(80)) - 0.001, 45), 80);
      expect(fit.platesAbove(fit.toDisplayWeight(lb(80)), 45), 95);
      expect(fit.platesAbove(fit.toDisplayWeight(lb(80)) + 0.001, 45), 95);
      expect(fit.platesAbove(fit.toDisplayWeight(lb(47.5)), 45), 50);
    });

    void logged(int days, double w, List<int> reps) => fit.sessions.add(LoggedSession(
        DateTime.now().subtract(Duration(days: days)), 600,
        [LoggedExercise(bench, 'Bench', 'chest', [for (final r in reps) LoggedSet(r, lb(w))])]));

    test('progression from the heaviest loadable total stays there', () {
      stock(45, {35: 1, 25: 2});
      fit.progressStep[bench] = lb(5);
      logged(2, 215, [5, 5, 5]);
      expect(shown(fit.nextTarget(bench)!.weightKg), 215);
    });

    test('progression swaps plates to reach the next total', () {
      stock(45, {35: 1, 25: 2});
      fit.progressStep[bench] = lb(15);
      logged(2, 115, [5, 5, 5]);
      expect(shown(fit.nextTarget(bench)!.weightKg), 145);
    });

    test('progression holds when the next loadable total is more than two steps up', () {
      stock(45, {45: 1});
      fit.progressStep[bench] = lb(5);
      logged(2, 45, [5, 5, 5, 5, 5]);
      final next = fit.nextTarget(bench)!;
      expect(shown(next.weightKg), 45);
      expect(next.move, NextMove.hold);
      expect(fit.platesAbove(45, 45), 135);
    });

    test('progression may jump up to two steps to reach a loadable total', () {
      stock(45, {5: 1});
      fit.progressStep[bench] = lb(5);
      logged(2, 45, [5, 5, 5]);
      expect(shown(fit.nextTarget(bench)!.weightKg), 55);
    });

    test('a deload lands under the current weight whenever a lighter load exists', () {
      stock(45, {35: 1, 25: 2});
      fit.progressStep[bench] = lb(5);
      for (final w in <List<double>>[[145, 115], [165, 145], [115, 95], [95, 45]]) {
        fit.sessions.clear();
        for (final d in [9, 6, 3]) {
          logged(d, w[0], [5, 3, 3]);
        }
        final next = fit.nextTarget(bench)!;
        expect(next.deload, isTrue);
        expect(shown(next.weightKg), w[1], reason: '${w[0]}');
      }
    });

    test('the owner\'s squat climbs 45 to 100 lb in 5 lb steps', () {
      stock(45, {45: 1, 25: 1, 10: 2, 5: 1, 2.5: 1});
      final squat = fit.matchExerciseByName('Barbell Squat')?.id ??
          fit.allExercises.firstWhere((e) => e.equipment == 'Barbell' && e.primary == 'quads').id;
      fit.progressStep[squat] = lb(5);
      final seen = <double>[];
      var w = 45.0;
      for (var day = 30; w < 100; day--) {
        fit.sessions.add(LoggedSession(DateTime.now().subtract(Duration(days: day)), 600,
            [LoggedExercise(squat, 'Squat', 'quads', [for (var i = 0; i < 5; i++) LoggedSet(5, lb(w))])]));
        w = shown(fit.nextTarget(squat)!.weightKg);
        seen.add(w);
      }
      expect(seen, [for (var v = 50.0; v <= 100; v += 5) v]);
    });
  });

  group('plates and bars in mixed units', () {
    void lbBarKgPlates() {
      place = fit.addPlace('Home', equipment: {'Barbell'});
      fit.setActivePlace(place);
      fit.setPlaceBar(place, lb(45));
      fit.setPlatePairs(place, 10, 1);
    }

    test('a pair of 10 kg plates on a 45 lb bar gives a heavier total than the bar', () {
      lbBarKgPlates();
      expect(fit.platesAbove(45, 45), 89.1);
      expect(fit.platesAbove(89, 45), 89.1);
      expect(fit.platesAbove(89.1, 45), isNull);
    });

    test('the opener on a 45 lb bar is stored at the bar\'s mass after switching to kg', () {
      lbBarKgPlates();
      final bar = fit.placeBarKg!;
      fit.setUnits('kg');
      fit.sessionPicks
        ..clear()
        ..add(bench);
      fit.startSession();
      for (final s in fit.session!.exercises.single.sets) {
        expect(s.weight, closeTo(bar, 1e-6));
      }
    });

    test('a deload in kg on a 45 lb bar lands on a loadable total', () {
      lbBarKgPlates();
      final bar = fit.placeBarKg!;
      fit.setUnits('kg');
      fit.progressStep[bench] = 2.5;
      final full = bar + 20;
      for (final d in [9, 6, 3]) {
        fit.sessions.add(LoggedSession(DateTime.now().subtract(Duration(days: d)), 600,
            [LoggedExercise(bench, 'Bench', 'chest', [LoggedSet(5, full), LoggedSet(3, full), LoggedSet(3, full)])]));
      }
      final next = fit.nextTarget(bench)!;
      expect(next.deload, isTrue);
      expect(next.weightKg, closeTo(bar, 1e-6));
    });
  });

  test('a large mixed inventory answers repeated lookups quickly', () {
    place = fit.addPlace('Gym', equipment: {'Barbell'});
    fit.setActivePlace(place);
    fit.setPlaceBar(place, lb(45));
    for (final kg in <double>[25, 20, 15, 10, 5, 2.5, 1.25]) {
      fit.setPlatePairs(place, kg, 4);
    }
    for (final p in <double>[45, 35, 25, 10, 5, 2.5]) {
      fit.setPlatePairs(place, lb(p), 4);
    }
    fit.progressStep[bench] = lb(5);
    fit.sessions.add(LoggedSession(DateTime.now().subtract(const Duration(days: 2)), 600,
        [LoggedExercise(bench, 'Bench', 'chest', [for (var i = 0; i < 5; i++) LoggedSet(5, lb(135))])]));
    final watch = Stopwatch()..start();
    for (var i = 0; i < 100; i++) {
      fit.nextTarget(bench);
      fit.platesPerSide(135.0 + i, 45);
      fit.platesAbove(135.0 + i, 45);
    }
    expect(watch.elapsedMilliseconds, lessThan(3000));
    expect(shown(fit.nextTarget(bench)!.weightKg), 140);
  });

  group('weights reused from another place', () {
    void sparsePlace() {
      place = fit.addPlace('Hotel', equipment: {'Barbell'});
      fit.setActivePlace(place);
      fit.setPlaceBar(place, lb(45));
      fit.setPlatePairs(place, lb(45), 1);
    }

    void logged95(List<int> reps) => fit.sessions.add(LoggedSession(
        DateTime.now().subtract(const Duration(days: 2)), 600,
        [LoggedExercise(bench, 'Bench', 'chest', [for (final r in reps) LoggedSet(r, lb(95))])]));

    test('with progression off the opener drops to a loadable weight', () {
      fit.autoProgress = 'off';
      fit.progressStep.remove(bench);
      sparsePlace();
      logged95([5, 5, 5]);
      fit.sessionPicks
        ..clear()
        ..add(bench);
      fit.startSession();
      expect([for (final s in fit.session!.exercises.single.sets) shown(s.weight)], [45, 45, 45]);
    });

    test('a hold target drops to a loadable weight', () {
      sparsePlace();
      fit.progressStep[bench] = lb(5);
      logged95([5, 5, 3]);
      final next = fit.nextTarget(bench)!;
      expect(next.move, NextMove.hold);
      expect(shown(next.weightKg), 45);
    });

    test('a weight typed into the routine plan stays as typed', () {
      sparsePlace();
      logged95([5, 5, 5]);
      final r = fit.createRoutine('A');
      fit.toggleRoutineExercise(r, bench);
      fit.setPlannedSets(r, bench, [PlannedSet(reps: 5, weightKg: lb(95))]);
      fit.startRoutine(fit.routines.single);
      expect(shown(fit.session!.exercises.single.sets.single.weight), 95);
    });
  });
}
