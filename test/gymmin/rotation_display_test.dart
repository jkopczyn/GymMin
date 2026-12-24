import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/app/gymmane_app.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/home_widget_bridge.dart';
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

  group('state helpers', () {
    test('the rotation letter follows the order of routines in the rotation', () {
      rotation();
      expect(fit.rotationLetter(push), 'A');
      expect(fit.rotationLetter(pull), 'B');
      expect(fit.rotationLetter(routine('Legs')), '');
    });

    test('the next session skips a routine done today and rest days', () {
      rotation();
      expect(fit.rotationNextSession?.routine.id, push.id);
      expect(fit.rotationNextSession?.day, today());
      train(push, day(0));
      expect(fit.rotationNextSession?.routine.id, pull.id);
      expect(fit.rotationNextSession?.day, day(2, 0));
    });

    test('a free session today does not hide the routine due today', () {
      rotation();
      fit.sessions.add(LoggedSession(day(0, 8), 1800, [
        LoggedExercise(bench(), 'Bench Press', 'chest', [LoggedSet(5, 60)]),
      ]));
      expect(fit.rotationNextSession?.routine.id, push.id);
      expect(fit.rotationNextSession?.day, today());
    });

    test('there is no next session in weekly-plan mode', () {
      final a = routine('A');
      fit.assignRoutineToDay(DateTime.monday, a.id);
      expect(fit.rotationNextSession, isNull);
    });
  });

  group('widget payload', () {
    test('planned weekdays equal the projection for the next seven days', () {
      rotation();
      train(push, day(-1));
      final days = fit.rotationProjection(day(0), day(6));
      final want = List.filled(7, '0');
      for (final d in days) {
        if (d.routine != null) want[d.day.weekday - 1] = '1';
      }
      expect(HomeWidgetBridge.plannedWeek(DateTime.now()), want.join());
      expect(want.join().split('').where((c) => c == '1').length, 3);
    });

    test('while today\'s routine is pending, tomorrow is sent as planned', () {
      rotation();
      train(push, day(-2));
      expect(fit.routinesOn(day(0)).single.id, pull.id);
      expect(fit.rotationRestOn(day(1)), isTrue);
      final marks = HomeWidgetBridge.plannedWeek(DateTime.now());
      expect(marks[day(0).weekday - 1], '1');
      expect(marks[day(1).weekday - 1], '1');
    });

    test('once today\'s routine is done, tomorrow\'s rest is sent as rest', () {
      rotation();
      train(push, day(-2));
      train(pull, day(0));
      final marks = HomeWidgetBridge.plannedWeek(DateTime.now());
      expect(marks[day(0).weekday - 1], '1');
      expect(marks[day(1).weekday - 1], '0');
    });

    test('weekly-plan mode sends the current week as before', () {
      final a = routine('A');
      fit.assignRoutineToDay(DateTime.tuesday, a.id);
      fit.assignRoutineToDay(DateTime.saturday, a.id);
      expect(HomeWidgetBridge.plannedWeek(DateTime.now()), '0100010');
    });
  });

  group('refresh on resume', () {
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    late List<MethodCall> calls;

    setUp(() {
      calls = [];
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel,
          (call) async {
        calls.add(call);
        return call.method == 'initialize' ? true : null;
      });
    });

    // Waits until the reminder queue has stopped calling the plugin, so no job
    // is left waiting inside a finished test.
    Future<void> settle(WidgetTester tester) async {
      var seen = -1;
      for (var still = 0; still < 3;) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        still = calls.length == seen ? still + 1 : 0;
        seen = calls.length;
      }
    }

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      TrainReminder.instance.enabled = false;
    });

    Future<void> drain() async {
      var seen = -1;
      for (var still = 0; still < 3;) {
        await Future.delayed(const Duration(milliseconds: 100));
        still = calls.length == seen ? still + 1 : 0;
        seen = calls.length;
      }
    }

    Future<void> resumeChecks() async {
      TrainReminder.instance.enabled = true;
      fit.setTrainReminder(23 * 60 + 59);
      await drain();
      expect(calls.where((c) => c.method == 'zonedSchedule'), isNotEmpty);
      calls.clear();
      fit.resumeTrainReminder();
      await drain();
      expect(calls.where((c) => c.method == 'cancel' || c.method == 'zonedSchedule'), isEmpty,
          reason: 'a same-day resume with nothing changed');
      fit.lastReminderSignature = fit.reminderSignature(day(-1));
      fit.resumeTrainReminder();
      await drain();
      expect(calls.where((c) => c.method == 'zonedSchedule'), isNotEmpty, reason: 'a resume on a later day');
    }

    test('resume resyncs rotation reminders only when the schedule changed', () async {
      if (DateTime.now().hour == 23 && DateTime.now().minute >= 58) return;
      rotation();
      train(push, day(-3));
      await resumeChecks();
    });

    test('resume resyncs weekly reminders only when the schedule changed', () async {
      if (DateTime.now().hour == 23 && DateTime.now().minute >= 58) return;
      final a = routine('A');
      for (var d = 1; d <= 7; d++) {
        fit.assignRoutineToDay(d, a.id);
      }
      await resumeChecks();
    });

    testWidgets('reopening after a missed day schedules a reminder for the overdue routine today',
        (tester) async {
      final n = DateTime.now();
      if (n.hour == 23 && n.minute >= 58) return;
      rotation();
      train(push, day(-3));
      fit.setTrainReminder(23 * 60 + 59);
      expect(fit.rotationRestOn(day(0)), isFalse);
      expect(fit.routinesOn(day(0)).single.id, pull.id);
      await open(tester, 'home');
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 500)));
      TrainReminder.instance.enabled = true;
      calls.clear();
      // The reminders were last scheduled yesterday.
      fit.lastReminderSignature = fit.reminderSignature(day(-1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      for (var i = 0; i < 50 && !calls.any((c) => c.method == 'zonedSchedule'); i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      }
      await tester.pump();
      final scheduled = [
        for (final c in calls)
          if (c.method == 'zonedSchedule')
            DateTime.parse((c.arguments as Map)['scheduledDateTimeISO8601'] as String).toLocal(),
      ];
      expect(scheduled, isNotEmpty);
      expect(DateTime(scheduled.first.year, scheduled.first.month, scheduled.first.day), today());
      await settle(tester);
      await close(tester);
    });
  });
}
