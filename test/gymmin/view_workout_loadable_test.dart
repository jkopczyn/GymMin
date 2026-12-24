import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'switches.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  switchesOffInEachTest();

  double lb(double v) => fit.fromDisplayWeight(v);
  double shown(double kg) => double.parse(fit.weightValue(kg));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.resetAllData();
    fit.onboarded = true;
    fit.session = null;
    fit.setUnits('lb');
  });

  tearDown(() {
    if (fit.session != null) fit.saveAndExit();
    fit.session = null;
  });

  test('the preview shows the loadable warm-up and working weights the session starts with', () {
    final place = fit.addPlace('Home', equipment: {'Barbell'});
    fit.setActivePlace(place);
    fit.setPlaceBar(place, lb(45));
    for (final p in <double>[45, 25, 10, 5]) {
      fit.setPlatePairs(place, lb(p), 1);
    }
    final bench = fit.matchExerciseByName('Barbell Bench Press')!.id;
    fit.autoProgress = 'weight';
    fit.progressStep[bench] = lb(5);
    fit.toggleAutoWarmup(bench);
    for (final d in [6, 3]) {
      fit.sessions.add(LoggedSession(DateTime.now().subtract(Duration(days: d)), 600,
          [LoggedExercise(bench, 'Bench', 'chest', [for (var i = 0; i < 5; i++) LoggedSet(5, lb(135))])]));
    }
    final id = fit.createRoutine('A');
    fit.toggleRoutineExercise(id, bench);
    final r = fit.routineById(id)!;

    final preview = fit.previewRoutine(r)!;
    final sets = preview.exercises.single.sets;
    final warm = [for (final s in sets) if (s.kind == SetKind.warmup) shown(s.weight)];
    final work = [for (final s in sets) if (s.kind != SetKind.warmup) shown(s.weight)];
    expect(warm, isNotEmpty);
    for (final w in [...warm, ...work]) {
      expect(fit.platesUpTo(w, 45), closeTo(w, 0.01), reason: '$w lb is not loadable');
    }
    // 135 + 5 is not loadable without 2.5 lb plates; the next loadable total is 145.
    expect(work.toSet(), {145.0});

    fit.startRoutine(r);
    final started = fit.session!.exercises.single.sets;
    expect([for (final s in started) (s.kind, s.reps, shown(s.weight))],
        [for (final s in sets) (s.kind, s.reps, shown(s.weight))]);
  });
}
