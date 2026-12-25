import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/app/gymmane_app.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'switches.dart';

// The live session shows the plan beside each working set, lines the
// last-workout comparison up by plan position, and shows the plates for the
// current set prominently. The past-workout view shows the plan too.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  switchesOffInEachTest();

  late String squat;
  late String routineId;

  double lb(double v) => fit.fromDisplayWeight(v);
  Routine routine() => fit.routineById(routineId)!;
  String label(int reps, double lbs) => fit.loggedSetLabel(LoggedSet(reps, lb(lbs)), id: squat);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.resetAllData();
    fit.onboarded = true;
    fit.session = null;
    fit.resetRoute('home');
    setAppLanguage('en');
    fit.setUnits('lb');
    fit.setSessionLayout('list');
    fit.startCountdown = false;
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
  });

  tearDown(() {
    fit.session = null;
    fit.resetRoute('home');
  });

  /// Last week: [warmups] warm-up sets at 45 lb, then five planned sets
  /// at 80 lb whose reps are 5 except the last, which has [lastReps].
  void lastWeek({int warmups = 0, int lastReps = 5}) {
    final n = DateTime.now();
    fit.sessions.add(LoggedSession(DateTime(n.year, n.month, n.day - 2, 18), 1800, [
      LoggedExercise(squat, 'Squat', 'quads', [
        for (var i = 0; i < warmups; i++) LoggedSet(5, lb(45), kind: SetKind.warmup),
        for (var i = 0; i < 5; i++) LoggedSet(i == 4 ? lastReps : 5, lb(80), planIdx: i),
      ], planned: [5, 5, 5, 5, 5], plannedKg: [for (var i = 0; i < 5; i++) lb(80)]),
    ], routineId: routineId));
  }

  Future<void> pumpSession(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    fit.startRoutine(routine());
    fit.persistNow();
    await tester.pumpWidget(const GymManeApp());
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> leave(WidgetTester tester) async {
    fit.discardSession();
    await settle(tester);
    fit.persistNow();
    await tester.pump(const Duration(seconds: 1));
  }

  String textOf(WidgetTester tester, Key key) {
    final f = find.descendant(of: find.byKey(key), matching: find.byType(Text), matchRoot: true);
    return tester.widget<Text>(f.first).data!;
  }

  Finder shortMark(int j) => find.byKey(ValueKey('short-0-$j'));

  int workingIndex(int n) {
    final sets = fit.session!.exercises.single.sets;
    var seen = 0;
    for (var i = 0; i < sets.length; i++) {
      if (sets[i].kind == SetKind.warmup) continue;
      if (seen++ == n) return i;
    }
    throw StateError('no working set $n');
  }

  testWidgets('a session planned 5 by 5 at 85 shows the plan on each working row', (tester) async {
    lastWeek();
    await pumpSession(tester);
    expect(find.text(t.planCol), findsOneWidget);
    for (var j = 0; j < 5; j++) {
      expect(textOf(tester, ValueKey('plan-0-$j')), label(5, 85));
      expect(shortMark(j), findsNothing);
    }
    await leave(tester);
  });

  testWidgets('lowering the last set to 80 marks it and keeps the plan at 85', (tester) async {
    lastWeek();
    await pumpSession(tester);
    fit.setSessionWeight(0, 4, lb(80));
    await settle(tester);
    expect(shortMark(4), findsOneWidget);
    expect(shortMark(3), findsNothing);
    expect(textOf(tester, const ValueKey('plan-0-4')), label(5, 85));
    expect(fit.session!.exercises.single.plannedKg![4], closeTo(lb(85), 0.01));
    await leave(tester);
  });

  testWidgets('fewer reps entered than planned shows the mark', (tester) async {
    lastWeek();
    await pumpSession(tester);
    fit.setSessionReps(0, 2, 3);
    await settle(tester);
    expect(shortMark(2), findsOneWidget);
    await leave(tester);
  });

  testWidgets('with last week missing its warm-up, working set 1 compares with working set 1', (tester) async {
    lastWeek(lastReps: 3);
    routine().plan[squat] = [
      const PlannedSet(kind: SetKind.warmup, reps: 5),
      for (var i = 0; i < 5; i++) const PlannedSet(reps: 5),
    ];
    await pumpSession(tester);
    final sets = fit.session!.exercises.single.sets;
    expect(sets.first.kind, SetKind.warmup);
    expect(textOf(tester, const ValueKey('prev-0-0')), '—');
    expect(textOf(tester, ValueKey('prev-0-${workingIndex(0)}')), label(5, 80));
    expect(textOf(tester, ValueKey('prev-0-${workingIndex(4)}')), label(3, 80));
    // A warm-up shows no plan and no mark.
    expect(find.descendant(of: find.byKey(const ValueKey('plan-0-0')), matching: find.byType(Text)), findsNothing);
    await leave(tester);
  });

  testWidgets('an extra set shows no comparison and no plan', (tester) async {
    lastWeek(warmups: 1, lastReps: 3);
    await pumpSession(tester);
    fit.addSet(0);
    await settle(tester);
    expect(fit.session!.exercises.single.sets.length, 6);
    expect(textOf(tester, const ValueKey('prev-0-0')), label(5, 80));
    expect(textOf(tester, const ValueKey('prev-0-4')), label(3, 80));
    expect(textOf(tester, const ValueKey('prev-0-5')), '—');
    expect(find.descendant(of: find.byKey(const ValueKey('plan-0-5')), matching: find.byType(Text)), findsNothing);
    await leave(tester);
  });

  testWidgets('tapping the comparison copies the set it shows', (tester) async {
    lastWeek(warmups: 1, lastReps: 3);
    await pumpSession(tester);
    fit.copyPreviousSet(0, 4);
    expect(fit.session!.exercises.single.sets[4].reps, 3);
    await leave(tester);
  });

  testWidgets('the plates line for an 85 lb set on a 45 lb bar uses the larger style', (tester) async {
    lastWeek();
    await pumpSession(tester);
    final hint = fit.plateHint('Barbell', lb(85), id: squat)!;
    final plates = find.byKey(const ValueKey('plates'));
    expect(plates, findsOneWidget);
    final text = tester.widget<Text>(plates);
    expect(text.data, t.platesPerSide(hint));
    expect(text.style!.fontSize, greaterThanOrEqualTo(14));
    // It sits right under the current set.
    final setRow = tester.getBottomLeft(find.byKey(const ValueKey('plan-0-0')));
    final next = tester.getTopLeft(find.byKey(const ValueKey('plan-0-1')));
    final at = tester.getCenter(plates);
    expect(at.dy, greaterThan(setRow.dy));
    expect(at.dy, lessThan(next.dy));
    await leave(tester);
  });

  testWidgets('the plates line moves to the next set and says when the weight cannot be loaded', (tester) async {
    lastWeek();
    await pumpSession(tester);
    fit.toggleSetAt(0, 0);
    fit.setSessionWeight(0, 1, lb(86));
    await settle(tester);
    final at = tester.getCenter(find.byKey(const ValueKey('plates')));
    expect(at.dy, greaterThan(tester.getBottomLeft(find.byKey(const ValueKey('plan-0-1'))).dy));
    expect(find.text(t.plateAchievable('85 lb')), findsOneWidget);
    await leave(tester);
  });

  testWidgets('with no plate that fits, the plates line says just the bar and the closest load', (tester) async {
    lastWeek();
    await pumpSession(tester);
    fit.setSessionWeight(0, 0, lb(47.5));
    await settle(tester);
    expect(tester.widget<Text>(find.byKey(const ValueKey('plates'))).data, t.justTheBar);
    expect(find.text(t.plateAchievable('45 lb')), findsOneWidget);
    fit.setSessionWeight(0, 0, lb(45));
    await settle(tester);
    expect(tester.widget<Text>(find.byKey(const ValueKey('plates'))).data, t.justTheBar);
    expect(find.textContaining('45 lb'), findsNothing);
    await leave(tester);
  });

  testWidgets('the past-workout view shows the plan, the shortfall and a planned set not done', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final n = DateTime.now();
    final s = LoggedSession(DateTime(n.year, n.month, n.day - 1, 18), 1800, [
      LoggedExercise(squat, 'Squat', 'quads', [
        LoggedSet(5, lb(45), kind: SetKind.warmup),
        LoggedSet(5, lb(85), planIdx: 0),
        LoggedSet(5, lb(85), planIdx: 1),
        LoggedSet(5, lb(85), planIdx: 2),
        LoggedSet(5, lb(80), planIdx: 4),
      ], planned: [5, 5, 5, 5, 5], plannedKg: [for (var i = 0; i < 5; i++) lb(85)]),
    ], routineId: routineId);
    fit.sessions.add(s);
    fit.openWorkout(s);
    fit.persistNow();
    await tester.pumpWidget(const GymManeApp());
    await tester.pumpAndSettle();
    expect(find.text(t.planCol), findsOneWidget);
    expect(find.text(t.planNotDone), findsOneWidget);
    for (var i = 0; i < 5; i++) {
      expect(find.byKey(ValueKey('plan-$squat-$i')), findsOneWidget);
    }
    expect(find.byKey(ValueKey('short-$squat-0')), findsNothing);
    expect(find.byKey(ValueKey('short-$squat-3')), findsOneWidget);
    expect(find.byKey(ValueKey('short-$squat-4')), findsOneWidget);
  });

  testWidgets('a past workout saved before plans shows no plan column', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final n = DateTime.now();
    final s = LoggedSession(DateTime(n.year, n.month, n.day - 1, 18), 1800, [
      LoggedExercise(squat, 'Squat', 'quads', [for (var i = 0; i < 5; i++) LoggedSet(5, lb(85))]),
    ]);
    fit.sessions.add(s);
    fit.openWorkout(s);
    fit.persistNow();
    await tester.pumpWidget(const GymManeApp());
    await tester.pumpAndSettle();
    expect(find.text(t.planCol), findsNothing);
  });
}
