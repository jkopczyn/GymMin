import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/app/gymmane_app.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/services/train_reminder.dart';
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
    setAppLanguage('en');
    TrainReminder.instance.enabled = false;
  });

  tearDown(() {
    if (fit.session != null) fit.saveAndExit();
  });

  DateTime today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  DateTime day(int offset, [int hour = 10]) {
    final t = today();
    return DateTime(t.year, t.month, t.day + offset, hour);
  }

  String bench() => fit.matchExerciseByName('Bench Press')!.id;

  Routine routine(String name) {
    final id = fit.createRoutine(name);
    fit.toggleRoutineExercise(id, bench());
    return fit.routines.firstWhere((r) => r.id == id);
  }

  void train(Routine r, DateTime on) {
    fit.startRoutine(r, on: on);
    fit.endCountdown();
    fit.toggleSet(0, 0);
    fit.finishSession();
    fit.saveAndExit();
  }

  late Routine push, pull;

  void rotation() {
    push = routine('Push Day');
    pull = routine('Pull Day');
    fit.setRotation(true);
    fit.toggleRotationRoutine(push.id);
    fit.addRotationRest();
    fit.toggleRotationRoutine(pull.id);
    fit.addRotationRest();
  }

  Future<void> open(WidgetTester tester, String route) async {
    fit.refreshAwards(silent: true);
    fit.pendingAwards.clear();
    if (route == 'history') {
      fit.resetRoute('settings');
      fit.goHistory();
    } else {
      fit.resetRoute(route);
    }
    await tester.pumpWidget(const GymManeApp());
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  group('home week strip', () {
    testWidgets('future days show the projected routine letter and rest days a bed', (tester) async {
      rotation();
      await open(tester, 'home');
      final start = fit.dateForWeekday(fit.todayIndex);
      final end = fit.dateForWeekday(6);
      final days = fit.rotationProjection(start, end);
      expect(find.text('A'), findsNWidgets(days.where((d) => d.routine?.id == push.id).length));
      expect(find.text('B'), findsNWidgets(days.where((d) => d.routine?.id == pull.id).length));
      await close(tester);
    });

    testWidgets('weekly-plan mode shows no letters', (tester) async {
      final a = routine('Push Day');
      for (var d = 1; d <= 7; d++) {
        fit.assignRoutineToDay(d, a.id);
      }
      await open(tester, 'home');
      expect(find.text('A'), findsNothing);
      await close(tester);
    });
  });

  group('history calendar', () {
    testWidgets('pages one month ahead and marks projected days there', (tester) async {
      rotation();
      await open(tester, 'history');
      final now = today();
      final next = DateTime(now.year, now.month + 1);
      await tester.tap(find.bySemanticsLabel(t.noteNextMonth));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(t.monthYear(next)), findsOneWidget);
      expect(fit.historyAtLatest, isTrue);
      final days = fit.rotationProjection(next, DateTime(next.year, next.month + 1, 0));
      expect(find.text('A'), findsNWidgets(days.where((d) => d.routine?.id == push.id).length));
      expect(find.text('B'), findsNWidgets(days.where((d) => d.routine?.id == pull.id).length));
      await close(tester);
    });

    testWidgets('the current month marks today onward but not past days', (tester) async {
      rotation();
      train(push, day(-4));
      await open(tester, 'history');
      final now = today();
      final days = fit.rotationProjection(now, DateTime(now.year, now.month + 1, 0));
      final want = days.where((d) => d.routine != null).length;
      expect(find.textContaining(RegExp(r'^[AB]$')), findsNWidgets(want));
      await close(tester);
    });

    testWidgets('weekly-plan mode cannot page past the current month', (tester) async {
      final a = routine('A');
      fit.assignRoutineToDay(DateTime.monday, a.id);
      await open(tester, 'history');
      expect(fit.historyAtLatest, isTrue);
      fit.shiftHistoryMonth(1);
      final now = today();
      expect(fit.historyMonth, DateTime(now.year, now.month));
      await close(tester);
    });
  });

  group('rotation card', () {
    testWidgets('shows the next session with its weekday', (tester) async {
      rotation();
      train(push, day(0));
      await open(tester, 'routines');
      expect(find.text('Next: Pull Day on ${t.weekday(day(2).weekday)}'), findsOneWidget);
      await close(tester);
    });

    testWidgets('says today when the next session is today', (tester) async {
      rotation();
      await open(tester, 'routines');
      expect(find.text('Next: Push Day today'), findsOneWidget);
      await close(tester);
    });
  });
}
