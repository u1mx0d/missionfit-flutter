import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/data/db/database.dart';
import 'package:missionfit/data/food/food_queries.dart';
import 'package:missionfit/data/food/food_repository.dart';
import 'package:missionfit/data/sync/outbox.dart';
import 'package:missionfit/domain/food.dart';
import 'package:missionfit/domain/nutrition.dart';

const uid = '00000000-0000-0000-0000-000000000001';

void main() {
  late AppDatabase db;
  late OutboxRepository outbox;
  late FoodRepository repo;
  late FoodQueries queries;
  late DateTime now;
  late int ids;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    outbox = OutboxRepository(db);
    now = DateTime.utc(2026, 11, 28, 12, 30);
    ids = 0;
    repo = FoodRepository(db, outbox, userId: uid, clock: () => now, newId: () => 'id-${++ids}');
    queries = FoodQueries(db, clock: () => now);
  });
  tearDown(() => db.close());

  Future<FoodItem> seedCatalogChicken() async {
    await db
        .into(db.foods)
        .insert(
          FoodsCompanion.insert(
            id: 'f-chicken',
            slug: 'tavuk',
            nameTr: 'Tavuk Göğsü',
            category: 'protein',
            kcalPer100g: 165,
            proteinPer100g: 31,
            carbPer100g: 0,
            fatPer100g: 3.6,
            defaultServingGrams: 150,
            servingLabel: '1 porsiyon (150 g)',
            source: 'seed',
            createdAt: '2026-01-01T00:00:00Z',
          ),
        );
    return const FoodItem(
      foodId: 'f-chicken',
      name: 'Tavuk Göğsü',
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
  }

  group('add', () {
    test('katalog yemeği ekler ve outbox\'a food_entries.upsert yazar', () async {
      final chicken = await seedCatalogChicken();
      final loggedAt = DateTime.utc(2026, 11, 28, 9, 15);

      final added = await repo.add(
        date: '2026-11-28',
        meal: Meal.lunch,
        loggedAt: loggedAt,
        item: chicken,
        name: chicken.name,
        amount: 1,
        unit: AmountUnit.serving,
        grams: 150,
        kcal: 247.5,
        protein: 46.5,
        carb: 0,
        fat: 5.4,
      );

      expect(added.id, 'id-1');
      expect(added.date, '2026-11-28');
      expect(added.meal, Meal.lunch);
      expect(added.foodId, 'f-chicken');
      expect(added.grams, 150);
      expect(added.kcal, 247.5);
      expect(added.protein, 46.5);
      expect(added.fat, 5.4);
      expect(added.manualKcal, isFalse);

      final row = await db.select(db.foodEntries).getSingle();
      expect(row.meal, 'lunch');
      expect(row.unit, 'serving');

      final ops = await outbox.pending();
      expect(ops, hasLength(1));
      expect(ops.single.type, 'food_entries.upsert');
      expect(ops.single.key, 'food_entries:id-1');
      final p = ops.single.payload;
      expect(p['id'], 'id-1');
      expect(p['user_id'], uid);
      expect(p['local_date'], '2026-11-28');
      expect(p['meal'], 'lunch');
      expect(p['food_id'], 'f-chicken');
      expect(p['custom_food_id'], isNull);
      expect(p['amount'], 1);
      expect(p['unit'], 'serving');
      expect(p['grams'], 150);
      expect(p['kcal'], 247.5);
      expect(p['protein'], 46.5);
      expect(p['carb'], 0);
      expect(p['fat'], 5.4);
      expect(p['is_manual_override'], false);
      expect(p['logged_at'], '2026-11-28T09:15:00.000Z');
      expect(p.containsKey('updated_at'), isFalse);
      expect(p.containsKey('created_at'), isFalse);
    });

    test('kcal elle düzeltilirse is_manual_override true yazılır', () async {
      final chicken = await seedCatalogChicken();
      final added = await repo.add(
        date: '2026-11-28',
        meal: Meal.dinner,
        loggedAt: now,
        item: chicken,
        name: chicken.name,
        amount: 100,
        unit: AmountUnit.g,
        grams: 100,
        kcal: 210,
        protein: 31,
        carb: 0,
        fat: 3.6,
        manualKcal: true,
      );

      expect(added.kcal, 210);
      expect(added.protein, 31);
      expect(added.manualKcal, isTrue);
      final op = (await outbox.pending()).single;
      expect(op.payload['is_manual_override'], true);
    });
  });

  group('update', () {
    test('saat düzenlemesi aynı günde kalır (local_date değişmez)', () async {
      final entry = await repo.add(
        date: '2026-11-27',
        meal: Meal.dinner,
        loggedAt: DateTime.utc(2026, 11, 27, 20, 0),
        name: 'Çorba',
        amount: 250,
        unit: AmountUnit.g,
        grams: 250,
        kcal: 180,
        protein: 6,
        carb: 22,
        fat: 7,
      );

      // Saat UTC+3'te gece yarısına yakın bile olsa local_date korunur.
      final updatedTime = DateTime.utc(2026, 11, 27, 23, 55);
      await repo.update(entry.copyWith(loggedAt: updatedTime));

      final row = await db.select(db.foodEntries).getSingle();
      expect(row.localDate, '2026-11-27');
      expect(row.loggedAt, '2026-11-27T23:55:00.000Z');
      final op = (await outbox.pending()).single;
      expect(op.payload['local_date'], '2026-11-27');
      expect(op.payload['logged_at'], '2026-11-27T23:55:00.000Z');
    });

    test('elle kayıtta grams değişirse kcal ve makrolar orantılı ölçeklenir', () async {
      final entry = await repo.add(
        date: '2026-11-28',
        meal: Meal.lunch,
        loggedAt: now,
        name: 'Ev Yemeği',
        amount: 100,
        unit: AmountUnit.g,
        grams: 100,
        kcal: 200,
        protein: 10,
        carb: 20,
        fat: 5,
      );

      await repo.update(entry.copyWith(amount: 150, grams: 150));

      final row = await db.select(db.foodEntries).getSingle();
      expect(row.grams, 150);
      expect(row.kcal, 300);
      expect(row.protein, 15);
      expect(row.carb, 30);
      expect(row.fat, 7.5);
    });

    test('katalog yemeğinde miktar değişirse foodEntryCalc ile yeniden hesaplanır', () async {
      final chicken = await seedCatalogChicken();
      final entry = await repo.add(
        date: '2026-11-28',
        meal: Meal.lunch,
        loggedAt: now,
        item: chicken,
        name: chicken.name,
        amount: 100,
        unit: AmountUnit.g,
        grams: 100,
        kcal: 165,
        protein: 31,
        carb: 0,
        fat: 3.6,
      );

      await repo.update(entry.copyWith(amount: 200, grams: 200));

      final row = await db.select(db.foodEntries).getSingle();
      expect(row.grams, 200);
      expect(row.kcal, 330);
      expect(row.protein, 62);
      expect(row.fat, 7.2);
    });
  });

  group('delete ve restore', () {
    test('delete outbox\'a delete yazar, restore aynı id ile upsert olarak geri getirir', () async {
      final entry = await repo.add(
        date: '2026-11-28',
        meal: Meal.breakfast,
        loggedAt: now,
        name: 'Peynir',
        amount: 50,
        unit: AmountUnit.g,
        grams: 50,
        kcal: 140,
        protein: 9,
        carb: 1,
        fat: 11,
      );

      await repo.delete(entry.id);
      expect(await db.select(db.foodEntries).get(), isEmpty);
      var ops = await outbox.pending();
      expect(ops, hasLength(1));
      expect(ops.single.type, 'food_entries.delete');
      expect(ops.single.key, 'food_entries:${entry.id}');
      expect(ops.single.payload, {'id': entry.id});

      await repo.restore(entry);
      final dayItems = await queries.watchDay(uid, '2026-11-28').first;
      expect(dayItems, [entry]);
      ops = await outbox.pending();
      expect(ops, hasLength(1));
      expect(ops.single.type, 'food_entries.upsert');
      expect(ops.single.key, 'food_entries:${entry.id}');
      expect(ops.single.payload['id'], entry.id);
    });
  });

  group('copyMeal', () {
    test('önceki günün öğünündeki 2 kalemi yeni kimliklerle bugüne kopyalar', () async {
      final chicken = await seedCatalogChicken();
      await repo.add(
        date: '2026-11-27',
        meal: Meal.breakfast,
        loggedAt: DateTime.utc(2026, 11, 27, 8, 0),
        item: chicken,
        name: chicken.name,
        amount: 100,
        unit: AmountUnit.g,
        grams: 100,
        kcal: 165,
        protein: 31,
        carb: 0,
        fat: 3.6,
      );
      await repo.add(
        date: '2026-11-27',
        meal: Meal.breakfast,
        loggedAt: DateTime.utc(2026, 11, 27, 8, 5),
        name: 'Zeytin',
        amount: 30,
        unit: AmountUnit.g,
        grams: 30,
        kcal: 45,
        protein: 0.3,
        carb: 1.5,
        fat: 4.5,
      );
      await repo.add(
        date: '2026-11-27',
        meal: Meal.lunch,
        loggedAt: DateTime.utc(2026, 11, 27, 13, 0),
        name: 'Pilav',
        amount: 150,
        unit: AmountUnit.g,
        grams: 150,
        kcal: 195,
        protein: 4,
        carb: 42,
        fat: 0.5,
      );

      final at = DateTime.utc(2026, 11, 28, 8, 30);
      final count = await repo.copyMeal(
        from: '2026-11-27',
        to: '2026-11-28',
        meal: Meal.breakfast,
        at: at,
      );

      expect(count, 2);
      final todayBreakfast = await queries.mealOn(uid, '2026-11-28', Meal.breakfast);
      expect(todayBreakfast, hasLength(2));
      expect(todayBreakfast.map((e) => e.name), ['Tavuk Göğsü', 'Zeytin']);
      expect(todayBreakfast.every((e) => e.loggedAt == at && e.date == '2026-11-28'), isTrue);
      expect(todayBreakfast[0].foodId, 'f-chicken');
      expect(todayBreakfast[0].id, isNot('id-1'));

      final ops = await outbox.pending();
      expect(ops.where((o) => o.type == 'food_entries.upsert'), hasLength(5));

      expect(
        await repo.copyMeal(from: '2026-11-26', to: '2026-11-28', meal: Meal.breakfast, at: at),
        0,
      );
    });
  });

  group('saveCustom', () {
    test('100 g\'a çevirip custom_foods ve outbox\'a yazar', () async {
      final item = await repo.saveCustom(
        name: 'Ev Granola',
        grams: 50,
        kcal: 220,
        protein: 5,
        carb: 30,
        fat: 8,
      );

      expect(item, isNotNull);
      expect(item!.customFoodId, 'id-1');
      expect(item.name, 'Ev Granola');
      expect(item.per100.kcalPer100g, 440);
      expect(item.per100.proteinPer100g, 10);
      expect(item.per100.carbPer100g, 60);
      expect(item.per100.fatPer100g, 16);
      expect(item.servingGrams, 50);
      expect(item.servingLabel, '50 g');

      final row = await db.select(db.customFoods).getSingle();
      expect(row.kcalPer100g, 440);
      expect(row.defaultServingGrams, 50);

      final ops = await outbox.pending();
      expect(ops, hasLength(1));
      expect(ops.single.type, 'custom_foods.upsert');
      expect(ops.single.key, 'custom_foods:id-1');
      expect(ops.single.payload['kcal_per_100g'], 440);
      expect(ops.single.payload['protein_per_100g'], 10);
      expect(ops.single.payload['carb_per_100g'], 60);
      expect(ops.single.payload['fat_per_100g'], 16);
      expect(ops.single.payload['default_serving_grams'], 50);
    });

    test('kcal/100g > 950 veya makro/100g > 100 ise null döner, yazmaz', () async {
      // 10 g / 200 kcal -> 2000 kcal/100g > 950
      final tooCaloric = await repo.saveCustom(name: 'Şekerleme', grams: 10, kcal: 200);
      expect(tooCaloric, isNull);

      // 10 g / 12 g protein -> 120 g/100g > 100
      final tooProtein = await repo.saveCustom(name: 'Toz', grams: 10, kcal: 50, protein: 12);
      expect(tooProtein, isNull);

      expect(await db.select(db.customFoods).get(), isEmpty);
      expect(await outbox.pending(), isEmpty);

      // Tam sınırda (950 kcal/100g ve 100 g/100g) kabul edilir.
      final boundary = await repo.saveCustom(name: 'Saf Yağ', grams: 10, kcal: 95, fat: 10);
      expect(boundary, isNotNull);
      expect(boundary!.per100.kcalPer100g, 950);
      expect(boundary.per100.fatPer100g, 100);
    });
  });
}
