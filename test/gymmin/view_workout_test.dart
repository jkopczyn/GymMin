import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/models/live_session.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'switches.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  switchesOffInEachTest();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.resetAllData();
    fit.onboarded = true;
    fit.session = null;
    setAppLanguage('en');
  });

  tearDown(() {
    if (fit.session != null) fit.saveAndExit();
    fit.session = null;
  });

  String idOf(String name) => fit.matchExerciseByName(name)!.id;

  DateTime ago(int days) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day - days, 18);
  }

  String stronglifts() {
    final id = fit.createRoutine('Workout A');
    for (final name in ['Barbell Squat', 'Barbell Bench Press', 'Barbell Row']) {
      fit.toggleRoutineExercise(id, idOf(name));
    }
    return id;
  }

  void logged(int days, Map<String, List<LoggedSet>> sets) => fit.sessions.add(LoggedSession(
      ago(days), 1800, [for (final e in sets.entries) LoggedExercise(e.key, e.key, 'legs', e.value)]));

  List<LoggedSet> fives(double kg, [List<int>? reps]) =>
      [for (final r in reps ?? const [5, 5, 5, 5, 5]) LoggedSet(r, kg)];

  List<Object?> shape(List<SessionExercise> exs) => [
        for (final e in exs)
          [e.id, e.slot, for (final s in e.sets) [s.kind, s.reps, s.repsR, s.weight, s.sec, s.km, s.goal]],
      ];

  group('previewRoutine', () {
    test('matches the session started immediately afterwards, with progression and deload', () {
      fit.units = 'lb';
      fit.autoProgress = 'weight';
      final r = fit.routineById(stronglifts())!;
      final squat = idOf('Barbell Squat');
      final bench = idOf('Barbell Bench Press');
      final row = idOf('Barbell Row');
      for (final d in [9, 6, 3]) {
        logged(d, {squat: fives(60), bench: fives(40, [5, 5, 4, 4, 3]), row: fives(40)});
      }
      final preview = fit.previewRoutine(r)!;
      expect(fit.session, isNull);
      expect(preview.exercises.map((e) => e.id), [squat, bench, row]);
      expect(preview.exercises.first.sets.first.weight, greaterThan(60));
      expect(fit.nextTarget(bench)!.deload, isTrue);

      fit.startRoutine(r);
      expect(shape(preview.exercises), shape(fit.session!.exercises));
    });

    test('includes auto warm-up sets the started session also gets', () {
      final r = fit.routineById(stronglifts())!;
      final squat = idOf('Barbell Squat');
      logged(3, {squat: fives(100)});
      fit.toggleAutoWarmup(squat);
      final preview = fit.previewRoutine(r)!;
      final warm = preview.exercises.first.sets.where((s) => s.kind == SetKind.warmup);
      expect(warm, isNotEmpty);
      fit.startRoutine(r);
      expect(shape(preview.exercises), shape(fit.session!.exercises));
    });

    test('a routine with no history shows the opening sets a fresh start gives', () {
      final r = fit.routineById(stronglifts())!;
      final preview = fit.previewRoutine(r)!;
      expect(preview.exercises, hasLength(3));
      expect(preview.exercises.every((e) => e.sets.isNotEmpty), isTrue);
      fit.startRoutine(r);
      expect(shape(preview.exercises), shape(fit.session!.exercises));
    });

    test('in a deload week the preview is lightened like the started session', () {
      final r = fit.routineById(stronglifts())!;
      logged(3, {idOf('Barbell Squat'): fives(100)});
      fit.deloadEvery = 1;
      fit.deloadFrom = DateTime.now();
      expect(fit.deloadWeek, isTrue);
      final preview = fit.previewRoutine(r)!;
      expect(preview.deload, isTrue);
      fit.startRoutine(r);
      expect(shape(preview.exercises), shape(fit.session!.exercises));
    });

    test('starts nothing, moves no rotation and changes no saved data', () async {
      final a = fit.routineById(stronglifts())!;
      final b = fit.createRoutine('Workout B');
      fit.toggleRoutineExercise(b, idOf('Barbell Squat'));
      fit.toggleRotationRoutine(a.id);
      fit.toggleRotationRoutine(b);
      fit.setRotation(true);
      logged(3, {idOf('Barbell Squat'): fives(100)});
      fit.persistNow();
      final before = jsonEncode(fit.toJson());
      final prefs = await SharedPreferences.getInstance();
      await Future<void>.delayed(Duration.zero);
      final stored = prefs.getString('gymmane_v1');
      final step = fit.rotationStep;
      final route = fit.route;

      fit.previewRoutine(a);
      await Future<void>.delayed(const Duration(milliseconds: 500));

      expect(fit.session, isNull);
      expect(fit.rotationStep, step);
      expect(fit.route, route);
      expect(jsonEncode(fit.toJson()), before);
      expect(prefs.getString('gymmane_v1'), stored);
      expect(stored, isNotNull);
    });

    test('returns null for a routine without exercises', () {
      final r = fit.routineById(fit.createRoutine('Empty'))!;
      expect(fit.previewRoutine(r), isNull);
    });
  });
}
