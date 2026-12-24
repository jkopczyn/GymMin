import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/app/gymmane_app.dart';
import 'package:gymmane/gymmin.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/widgets/ui_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'switches.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  switchesOffInEachTest();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.resetAllData();
    fit.onboarded = false;
    setAppLanguage('en');
  });

  Future<List<String>> walkOnboarding(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const GymManeApp());
    await tester.pumpAndSettle();
    final labels = <String>[];
    for (var i = 0; i < 12 && find.text(titleCase(t.welcomeStart)).evaluate().isEmpty; i++) {
      final step = find.textContaining(RegExp(r'^STEP \d+ OF \d+$'));
      if (step.evaluate().isNotEmpty) labels.add(tester.widget<Text>(step.first).data!);
      for (final hidden in [t.onbPhotoTitle, t.onbPhotoAdd, titleCase(t.onbPhotoLater)]) {
        expect(find.text(hidden), findsNothing, reason: 'page $i shows "$hidden"');
      }
      await tester.tap(find.text(titleCase(t.next)));
      await tester.pumpAndSettle();
    }
    final step = find.textContaining(RegExp(r'^STEP \d+ OF \d+$'));
    if (step.evaluate().isNotEmpty) labels.add(tester.widget<Text>(step.first).data!);
    return labels;
  }

  testWidgets('onboarding has no photo step and queues no celebration', (tester) async {
    final labels = await walkOnboarding(tester);
    final last = labels.length;
    expect(labels, [for (var i = 1; i <= last; i++) t.onbStep(i, last).toUpperCase()]);
    expect(last, 5);

    await tester.tap(find.text(titleCase(t.welcomeStart)));
    await tester.pumpAndSettle();
    expect(fit.onboarded, isTrue);
    expect(fit.pendingAwards, isEmpty);
    expect(fit.nextCelebration, isNull);
    expect(fit.photoDue, isFalse);
    expect(fit.gamification, isFalse);
    expect(fit.nutritionBeta, isFalse);
    expect(fit.recoveryOn, isFalse);
    expect(fit.passOn, isFalse);
    expect(fit.showMiniBody, isFalse);
    expect(fit.showRecommended, isFalse);
    expect(fit.stepsOn, isFalse);
    expect(fit.askCheckIn, isFalse);
    expect(fit.voiceCoach, isFalse);
  });

  testWidgets('with switches on the photo step is still offered', (tester) async {
    GymMin.setAll(true);
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const GymManeApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text(titleCase(t.next)));
    await tester.pumpAndSettle();
    expect(find.text(t.onbStep(1, 6).toUpperCase()), findsOneWidget);
    await tester.tap(find.text(titleCase(t.next)));
    await tester.pumpAndSettle();
    expect(find.text(t.onbPhotoTitle), findsOneWidget);
    expect(find.text(titleCase(t.onbPhotoLater)), findsOneWidget);
    expect(find.text(t.onbStep(2, 6).toUpperCase()), findsOneWidget);
    fit.onboarded = true;
    fit.persistNow();
  });

  group('sleep and energy check-in', () {
    test('is off in a fresh state', () {
      expect(FitState().askCheckIn, isFalse);
    });

    test('is off after loading saved data that has no key for it', () async {
      fit.askCheckIn = true;
      final saved = jsonDecode(jsonEncode(fit.toJson())) as Map<String, dynamic>..remove('checkIn');
      await Store.instance.save(saved);
      fit.loadFromStore();
      expect(fit.askCheckIn, isFalse);
    });

    for (final on in [true, false]) {
      test('survives save and load when ${on ? 'on' : 'off'}', () async {
        fit.askCheckIn = on;
        await Store.instance.save(jsonDecode(jsonEncode(fit.toJson())) as Map<String, dynamic>);
        fit.askCheckIn = !on;
        fit.loadFromStore();
        expect(fit.askCheckIn, on);
      });
    }
  });
}
