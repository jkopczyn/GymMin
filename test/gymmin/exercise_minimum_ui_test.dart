import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/screens/exercise_detail_screen.dart';
import 'package:gymmane/screens/places_screen.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'switches.dart';

Widget _host(Widget Function() screen) => MaterialApp(
      theme: AppTheme.dark,
      home: AnimatedBuilder(
        animation: fit,
        builder: (_, _) => Scaffold(body: screen()),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  switchesOffInEachTest();

  late String place;
  late String dl;

  // Some screens animate without end, so pump a fixed time instead of settling.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tapVisible(WidgetTester tester, Finder f) async {
    await settle(tester);
    await tester.ensureVisible(f);
    await settle(tester);
    await tester.tap(f);
    await settle(tester);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    setAppLanguage('en');
    fit.resetAllData();
    fit.onboarded = true;
    fit.setUnits('lb');
    dl = fit.matchExerciseByName('Barbell Deadlift')!.id;
    place = fit.addPlace('Home', equipment: {'Barbell'});
    fit.setActivePlace(place);
    fit.setPlaceBar(place, fit.fromDisplayWeight(45));
    fit.setPlatePairs(place, fit.fromDisplayWeight(10), 1);
  });

  tearDown(() => fit.persistNow());

  testWidgets('one tap on the exercise row follows the place floor minimum', (tester) async {
    fit.setPlaceFloorMin(place, fit.fromDisplayWeight(65));
    fit.openExercise(dl);
    await tester.pumpWidget(_host(ExerciseDetailScreen.new));
    await tapVisible(tester, find.text(t.exerciseSettings));
    await tapVisible(tester, find.text(t.exerciseMinimumUseFloor));
    expect(fit.usesFloorMin(dl), isTrue);
    expect(find.text(t.exerciseMinimumFloor), findsOneWidget);
    expect(double.parse(fit.weightValue(fit.minimumKgFor(dl)!)), 65);
    await tapVisible(tester, find.text(t.exerciseMinimumFloor));
    expect(fit.usesFloorMin(dl), isFalse);
    expect(fit.minimumKgFor(dl), isNull);
  });

  testWidgets('the plates sheet sets the floor minimum with the stepper', (tester) async {
    fit.goPlaces();
    await tester.pumpWidget(_host(PlacesScreen.new));
    await tapVisible(tester, find.text(t.placePlates));
    // The row label is shown in title case.
    expect(find.text('Floor minimum'), findsOneWidget);
    expect(find.text(t.floorMinimumHint), findsOneWidget);
    expect(fit.places.single.floorMin, isNull);
    // The second stepper in the sheet, after the bar weight.
    await tapVisible(tester, find.text('+').at(1));
    expect(double.parse(fit.weightValue(fit.places.single.floorMin!)), greaterThan(45));
  });
}
