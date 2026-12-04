import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/food_providers.dart';
import 'package:missionfit/domain/food.dart';
import 'package:missionfit/ui/calories/food_row.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';

const _chickenItem = FoodItem(
  foodId: 'f-chicken',
  name: 'Tavuk göğsü',
  per100: FoodNutrients(
    kcalPer100g: 165,
    proteinPer100g: 31,
    carbPer100g: 0,
    fatPer100g: 3.6,
    defaultServingGrams: 150,
  ),
  servingGrams: 150,
  servingLabel: '1 porsiyon (150 g)',
);

const _oatsNoServing = FoodItem(
  foodId: 'f-oats',
  name: 'Yulaf',
  per100: FoodNutrients(
    kcalPer100g: 389,
    proteinPer100g: 17,
    carbPer100g: 66,
    fatPer100g: 7,
    defaultServingGrams: 0,
  ),
  servingGrams: 0,
  servingLabel: '',
);

Widget _wrap(Widget child, MfTheme theme) {
  return MaterialApp(
    theme: buildThemeData(theme),
    home: Scaffold(body: child),
  );
}

void main() {
  test('defaultPortion uses 1 serving when serving grams exist', () {
    expect(defaultPortion(_chickenItem), (amount: 1.0, unit: AmountUnit.serving));
  });

  test('defaultPortion uses 100 g without serving', () {
    expect(defaultPortion(_oatsNoServing), (amount: 100.0, unit: AmountUnit.g));
  });

  test('portionLabel prefers serving label for one serving', () {
    expect(portionLabel(_chickenItem, 1, AmountUnit.serving), '1 porsiyon (150 g)');
    expect(portionLabel(_chickenItem, 2, AmountUnit.serving), '2 porsiyon');
    expect(portionLabel(_chickenItem, 80, AmountUnit.g), '80 g');
    expect(portionLabel(null, 1, AmountUnit.piece), '1 adet');
  });

  testWidgets('FoodRow shows check when justAdded', (t) async {
    final theme = MfTheme.build(ThemeFamily.mono, Brightness.dark, AccentColor.kirmizi);

    await t.pumpWidget(
      _wrap(
        FoodRow(
          rowKey: const Key('row'),
          addKey: const Key('add'),
          title: 'Tavuk göğsü',
          subtitle: '1 porsiyon (150 g) · 248 kcal',
          quickAddLabel: 'Tavuk göğsü hızlı ekle',
          busy: false,
          justAdded: true,
          onTap: () {},
          onQuickAdd: () {},
        ),
        theme,
      ),
    );

    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.byIcon(Icons.add), findsNothing);
    expect(find.bySemanticsLabel('Eklendi'), findsOneWidget);

    final checkIcon = t.widget<Icon>(find.byIcon(Icons.check));
    expect(checkIcon.color, theme.onAccent);

    await t.pumpWidget(
      _wrap(
        FoodRow(
          rowKey: const Key('row'),
          addKey: const Key('add'),
          title: 'Tavuk göğsü',
          subtitle: '1 porsiyon (150 g) · 248 kcal',
          quickAddLabel: 'Tavuk göğsü hızlı ekle',
          busy: false,
          justAdded: false,
          onTap: () {},
          onQuickAdd: () {},
        ),
        theme,
      ),
    );

    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.byIcon(Icons.check), findsNothing);
  });

  testWidgets('FoodRow long press calls onLongPress', (t) async {
    final theme = MfTheme.build(ThemeFamily.mono, Brightness.dark, AccentColor.kirmizi);
    var longPressed = false;

    await t.pumpWidget(
      _wrap(
        FoodRow(
          rowKey: const Key('row'),
          addKey: const Key('add'),
          title: 'Tavuk göğsü',
          subtitle: '1 porsiyon (150 g) · 248 kcal',
          quickAddLabel: 'Tavuk göğsü hızlı ekle',
          busy: false,
          justAdded: false,
          onTap: () {},
          onQuickAdd: () {},
          onLongPress: () => longPressed = true,
        ),
        theme,
      ),
    );

    await t.longPress(find.byKey(const Key('row')));
    await t.pumpAndSettle();

    expect(longPressed, isTrue);
  });
}
