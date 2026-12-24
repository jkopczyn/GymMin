import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/app/gymmane_app.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/screens/routines_screen.dart';
import 'package:gymmane/screens/start_sheet.dart';
import 'package:gymmane/screens/workout_preview_sheet.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/widgets/ui_kit.dart' show titleCase;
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
    fit.resetRoute('home');
    setAppLanguage('en');
  });

  tearDown(() {
    fit.session = null;
    fit.resetRoute('home');
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    fit.persistNow();
    await tester.pumpWidget(const GymManeApp());
    await tester.pumpAndSettle();
  }

  Future<void> settleStarted(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> exitSession(WidgetTester tester) async {
    fit.saveAndExit();
    await settleStarted(tester);
    fit.persistNow();
    await tester.pump(const Duration(seconds: 1));
  }

  String idOf(String name) => fit.matchExerciseByName(name)!.id;

  String stronglifts([String name = 'Workout A']) {
    final id = fit.createRoutine(name);
    for (final n in ['Barbell Squat', 'Barbell Bench Press', 'Barbell Row']) {
      fit.toggleRoutineExercise(id, idOf(n));
    }
    return id;
  }

  void history() {
    final n = DateTime.now();
    fit.sessions.add(LoggedSession(DateTime(n.year, n.month, n.day - 2, 18), 1800, [
      LoggedExercise(idOf('Barbell Squat'), 'Squat', 'legs', [for (var i = 0; i < 5; i++) LoggedSet(5, 100)]),
    ]));
  }

  Finder viewButton() => find.text(t.viewWorkout);
  Finder inPreview(Finder f) => find.descendant(of: find.byType(WorkoutPreviewSheet), matching: f);

  group('Home', () {
    testWidgets('weekly plan: View workout opens the preview, which starts nothing until Start', (tester) async {
      final id = stronglifts();
      fit.assignRoutineToDay(DateTime.now().weekday, id);
      history();
      await pumpApp(tester);

      expect(viewButton(), findsOneWidget);
      await tester.tap(viewButton());
      await tester.pumpAndSettle();

      expect(find.byType(WorkoutPreviewSheet), findsOneWidget);
      final preview = fit.previewRoutine(fit.routineById(id)!)!;
      final squat = preview.exercises.first;
      expect(inPreview(find.text(t.catalogName(squat.id, squat.name))), findsWidgets);
      final top = squat.sets.last;
      expect(inPreview(find.textContaining(fit.weightValueFor(squat.id, top.weight))), findsWidgets);
      expect(fit.session, isNull);

      await tester.tap(inPreview(find.text(titleCase(t.startWorkout))));
      await settleStarted(tester);
      expect(find.byType(WorkoutPreviewSheet), findsNothing);
      expect(fit.session?.routineId, id);
      await exitSession(tester);
    });

    testWidgets('closing the preview leaves no session', (tester) async {
      final id = stronglifts();
      fit.assignRoutineToDay(DateTime.now().weekday, id);
      await pumpApp(tester);
      await tester.tap(viewButton());
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutPreviewSheet), findsNothing);
      expect(fit.session, isNull);
    });

    testWidgets('rotation mode shows View workout for the next routine', (tester) async {
      final a = stronglifts();
      final b = stronglifts('Workout B');
      fit.toggleRotationRoutine(a);
      fit.toggleRotationRoutine(b);
      fit.setRotation(true);
      await pumpApp(tester);
      expect(viewButton(), findsOneWidget);
    });

    testWidgets('a rest day with no routine has no View workout', (tester) async {
      stronglifts();
      await pumpApp(tester);
      expect(fit.todayRoutine, isNull);
      expect(viewButton(), findsNothing);
    });
  });

  testWidgets('the Start sheet offers View workout for planned and other routines', (tester) async {
    final a = stronglifts();
    stronglifts('Workout B');
    fit.assignRoutineToDay(DateTime.now().weekday, a);
    await pumpApp(tester);
    showStartSheet(tester.element(find.byType(Scaffold).first));
    await tester.pumpAndSettle();
    final inSheet = find.descendant(of: find.byType(StartSheet), matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.label == t.viewWorkout));
    expect(inSheet, findsNWidgets(2));
    await tester.tap(inSheet.first);
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutPreviewSheet), findsOneWidget);
    expect(fit.session, isNull);
    await tester.tap(inPreview(find.text(titleCase(t.startWorkout))));
    await settleStarted(tester);
    expect(find.byType(StartSheet), findsNothing);
    expect(fit.session?.routineId, a);
    await exitSession(tester);
  });

  testWidgets('the routine menu offers View workout', (tester) async {
    final id = stronglifts();
    await pumpApp(tester);
    showRoutineMenu(tester.element(find.byType(Scaffold).first), fit.routineById(id)!);
    await tester.pumpAndSettle();
    await tester.tap(viewButton());
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutPreviewSheet), findsOneWidget);
    expect(fit.session, isNull);
  });

  testWidgets('with a workout parked, the preview offers to resume it instead of starting', (tester) async {
    final a = stronglifts();
    final b = stronglifts('Workout B');
    await pumpApp(tester);
    fit.startRoutine(fit.routineById(a)!);
    fit.parkSession();
    await settleStarted(tester);
    expect(fit.sessionParked, isTrue);
    showRoutineMenu(tester.element(find.byType(Scaffold).first), fit.routineById(b)!);
    await tester.pumpAndSettle();
    await tester.tap(viewButton());
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutPreviewSheet), findsOneWidget);
    expect(inPreview(find.text(titleCase(t.startWorkout))), findsNothing);
    await tester.tap(inPreview(find.text(titleCase(t.resumeWorkout))));
    await settleStarted(tester);
    expect(fit.session?.routineId, a);
    expect(fit.sessionParked, isFalse);
    await exitSession(tester);
  });

  testWidgets('the preview shows both sides for an each-side exercise', (tester) async {
    final id = fit.createRoutine('Bench');
    final sided = idOf('Barbell Bench Press');
    fit.toggleRoutineExercise(id, sided);
    fit.toggleEachSide(sided);
    expect(fit.isSidedReps(sided), isTrue);
    final st = fit.previewRoutine(fit.routineById(id)!)!.exercises.single.sets.last;
    expect(st.repsR, isNotNull);
    await pumpApp(tester);
    showRoutineMenu(tester.element(find.byType(Scaffold).first), fit.routineById(id)!);
    await tester.pumpAndSettle();
    await tester.tap(viewButton());
    await tester.pumpAndSettle();
    expect(inPreview(find.textContaining(t.sidesReps(st.reps, st.repsR!))), findsWidgets);
  });

  testWidgets('a screen reader can open the preview from Home', (tester) async {
    final handle = tester.ensureSemantics();
    final id = stronglifts();
    fit.assignRoutineToDay(DateTime.now().weekday, id);
    await pumpApp(tester);
    final node = tester.getSemantics(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == t.viewWorkout));
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    tester.semantics.tap(find.semantics.byLabel(t.viewWorkout));
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutPreviewSheet), findsOneWidget);
    expect(fit.session, isNull);
    handle.dispose();
  });
}
