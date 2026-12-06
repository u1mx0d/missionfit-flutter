import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/data/db/database.dart';
import 'package:missionfit/data/food/food_queries.dart';
import 'package:missionfit/domain/food.dart';
import 'package:missionfit/domain/nutrition.dart';

const uid = 'u1';
const ts = '2026-11-28T00:00:00Z';

void main() {
  late AppDatabase db;
  late FoodQueries q;
  late DateTime now;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    now = DateTime.utc(2026, 11, 28, 12);
    q = FoodQueries(db, clock: () => now);
  });
  tearDown(() => db.close());

  Future<void> seedCatalog(
    String id,
    String name, {
    String category = 'protein',
    double kcal = 165,
    double protein = 31,
    double carb = 0,
    double fat = 3.6,
    double servingGrams = 150,
    String servingLabel = '1 porsiyon (150 g)',
  }) => db
      .into(db.foods)
      .insert(
        FoodsCompanion.insert(
          id: id,
          slug: id,
          nameTr: name,
          category: category,
          kcalPer100g: kcal,
          proteinPer100g: protein,
          carbPer100g: carb,
          fatPer100g: fat,
          defaultServingGrams: servingGrams,
          servingLabel: servingLabel,
          source: 'seed',
          createdAt: ts,
        ),
      );

  Future<void> seedCustom(
    String id,
    String name, {
    String userId = uid,
    String category = 'other',
    double kcal = 200,
    double protein = 10,
    double carb = 20,
    double fat = 8,
    double servingGrams = 100,
    String servingLabel = '100 g',
  }) => db
      .into(db.customFoods)
      .insert(
        CustomFoodsCompanion.insert(
          id: id,
          userId: userId,
          nameTr: name,
          category: Value(category),
          kcalPer100g: kcal,
          proteinPer100g: Value(protein),
          carbPer100g: Value(carb),
          fatPer100g: Value(fat),
          defaultServingGrams: Value(servingGrams),
          servingLabel: Value(servingLabel),
          createdAt: ts,
          updatedAt: ts,
        ),
      );

  Future<void> seedEntry(
    String id,
    String date,
    Meal meal,
    String name, {
    String userId = uid,
    String? foodId,
    String? customFoodId,
    double amount = 100,
    AmountUnit unit = AmountUnit.g,
    double grams = 100,
    double kcal = 150,
    double protein = 10,
    double carb = 15,
    double fat = 5,
    bool manual = false,
    required String loggedAt,
  }) => db
      .into(db.foodEntries)
      .insert(
        FoodEntriesCompanion.insert(
          id: id,
          userId: userId,
          localDate: date,
          meal: meal.name,
          foodId: Value(foodId),
          customFoodId: Value(customFoodId),
          name: name,
          amount: amount,
          unit: unit.name,
          grams: grams,
          kcal: kcal,
          protein: Value(protein),
          carb: Value(carb),
          fat: Value(fat),
          isManualOverride: Value(manual),
          loggedAt: loggedAt,
          createdAt: ts,
          updatedAt: ts,
        ),
      );

  group('watchDay', () {
    test('kayıtları loggedAt sırasıyla döndürür, diğer gün ve kullanıcıları hariç tutar', () async {
      await seedEntry('e2', '2026-11-28', Meal.lunch, 'Pilav', loggedAt: '2026-11-28T13:00:00Z');
      await seedEntry(
        'e1',
        '2026-11-28',
        Meal.breakfast,
        'Yulaf',
        loggedAt: '2026-11-28T08:30:00+00:00',
      );
      await seedEntry(
        'e_other_day',
        '2026-11-27',
        Meal.dinner,
        'Dün',
        loggedAt: '2026-11-27T19:00:00Z',
      );
      await seedEntry(
        'e_other_user',
        '2026-11-28',
        Meal.breakfast,
        'Başkası',
        userId: 'u2',
        loggedAt: '2026-11-28T07:00:00Z',
      );

      final list = await q.watchDay(uid, '2026-11-28').first;
      expect(list.map((e) => e.id), ['e1', 'e2']);
      expect(list.first.meal, Meal.breakfast);
      expect(list.first.loggedAt, DateTime.utc(2026, 11, 28, 8, 30));
      expect(list.first.loggedAt.isUtc, isTrue);
    });

    test('yeni kayıt eklenince akış yeniden yayar', () async {
      final stream = q.watchDay(uid, '2026-11-28').map((l) => l.length);
      final expectation = expectLater(stream, emitsInOrder([0, 1]));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await seedEntry(
        'e1',
        '2026-11-28',
        Meal.breakfast,
        'Yumurta',
        loggedAt: '2026-11-28T08:00:00Z',
      );
      await expectation;
    });
  });

  group('kcalByDay', () {
    test('aralıktaki günlerin toplam kalorisini döner, kayıtsız günler hariç', () async {
      await seedEntry(
        'a1',
        '2026-11-25',
        Meal.breakfast,
        'Yulaf',
        kcal: 300,
        loggedAt: '2026-11-25T08:00:00Z',
      );
      await seedEntry(
        'a2',
        '2026-11-25',
        Meal.lunch,
        'Tavuk',
        kcal: 450.5,
        loggedAt: '2026-11-25T12:00:00Z',
      );
      await seedEntry(
        'b1',
        '2026-11-27',
        Meal.dinner,
        'Balık',
        kcal: 500,
        loggedAt: '2026-11-27T19:00:00Z',
      );
      await seedEntry(
        'out_before',
        '2026-11-23',
        Meal.dinner,
        'Eski',
        kcal: 900,
        loggedAt: '2026-11-23T19:00:00Z',
      );
      await seedEntry(
        'out_user',
        '2026-11-25',
        Meal.dinner,
        'Başkası',
        userId: 'u2',
        kcal: 999,
        loggedAt: '2026-11-25T19:00:00Z',
      );

      final map = await q.kcalByDay(uid, '2026-11-24', '2026-11-28');
      expect(map, {'2026-11-25': 750.5, '2026-11-27': 500.0});
      expect(map.containsKey('2026-11-26'), isFalse);

      final watched = await q.watchKcalByDay(uid, '2026-11-24', '2026-11-28').first;
      expect(watched, {'2026-11-25': 750.5, '2026-11-27': 500.0});
    });
  });

  group('recents', () {
    test('yemek başına tekil, en son yenen üstte, son miktar ve kcal korunur', () async {
      await seedCatalog('f1', 'Tavuk Göğsü');
      await seedCustom('c1', 'Ev Köftesi');

      // f1 iki kez yendi: sonuncuda 1.5 serving, 371.3 kcal
      await seedEntry(
        'r1',
        '2026-11-20',
        Meal.lunch,
        'Tavuk Göğsü',
        foodId: 'f1',
        amount: 100,
        unit: AmountUnit.g,
        kcal: 165,
        loggedAt: '2026-11-20T12:00:00Z',
      );
      await seedEntry(
        'r2',
        '2026-11-27',
        Meal.dinner,
        'Tavuk Göğsü',
        foodId: 'f1',
        amount: 1.5,
        unit: AmountUnit.serving,
        grams: 225,
        kcal: 371.3,
        loggedAt: '2026-11-27T19:00:00Z',
      );
      // c1 bir kez yendi
      await seedEntry(
        'r3',
        '2026-11-28',
        Meal.lunch,
        'Ev Köftesi',
        customFoodId: 'c1',
        amount: 150,
        unit: AmountUnit.g,
        grams: 150,
        kcal: 300,
        loggedAt: '2026-11-28T10:00:00Z',
      );
      // elle giriş: büyük/küçük harf farkıyla iki kez girildi
      await seedEntry(
        'r4',
        '2026-11-21',
        Meal.snack,
        'badem',
        amount: 20,
        unit: AmountUnit.g,
        grams: 20,
        kcal: 115,
        loggedAt: '2026-11-21T15:00:00Z',
      );
      await seedEntry(
        'r5',
        '2026-11-26',
        Meal.snack,
        'Badem',
        amount: 30,
        unit: AmountUnit.g,
        grams: 30,
        kcal: 175,
        loggedAt: '2026-11-26T16:00:00Z',
      );
      // 30 günden eski kayıt hariç
      await seedEntry(
        'r_old',
        '2026-10-20',
        Meal.breakfast,
        'Eski Yemek',
        amount: 100,
        unit: AmountUnit.g,
        grams: 100,
        kcal: 200,
        loggedAt: '2026-10-20T08:00:00Z',
      );

      final list = await q.recents(uid);
      expect(list, hasLength(3));
      expect(list[0].name, 'Ev Köftesi');
      expect(list[0].item?.customFoodId, 'c1');
      expect(list[0].amount, 150);
      expect(list[0].kcal, 300);

      expect(list[1].name, 'Tavuk Göğsü');
      expect(list[1].item?.foodId, 'f1');
      expect(list[1].amount, 1.5);
      expect(list[1].unit, AmountUnit.serving);
      expect(list[1].kcal, 371.3);
      expect(list[1].lastAt, DateTime.utc(2026, 11, 27, 19));

      expect(list[2].name, 'Badem');
      expect(list[2].item, isNull);
      expect(list[2].amount, 30);
      expect(list[2].kcal, 175);
    });

    test('en çok limit kadar döner', () async {
      for (var i = 1; i <= 20; i++) {
        final day = i.toString().padLeft(2, '0');
        await seedEntry(
          'm$i',
          '2026-11-$day',
          Meal.snack,
          'Yemek $i',
          loggedAt: '2026-11-${day}T12:00:00Z',
        );
      }
      final list = await q.recents(uid);
      expect(list, hasLength(15));
      expect(list.first.name, 'Yemek 20');
      expect(list.last.name, 'Yemek 6');
    });
  });

  group('mealOn', () {
    test('yalnızca ilgili gün ve öğünü loggedAt sırasıyla döndürür', () async {
      await seedEntry('m2', '2026-11-28', Meal.lunch, 'Pilav', loggedAt: '2026-11-28T13:10:00Z');
      await seedEntry('m1', '2026-11-28', Meal.lunch, 'Tavuk', loggedAt: '2026-11-28T13:00:00Z');
      await seedEntry(
        'other_meal',
        '2026-11-28',
        Meal.dinner,
        'Akşam',
        loggedAt: '2026-11-28T19:00:00Z',
      );
      await seedEntry(
        'other_day',
        '2026-11-27',
        Meal.lunch,
        'Dün',
        loggedAt: '2026-11-27T13:00:00Z',
      );

      final res = await q.mealOn(uid, '2026-11-28', Meal.lunch);
      expect(res.map((e) => e.id), ['m1', 'm2']);
    });
  });

  group('search', () {
    test(
      'Türkçe büyük/küçük harf ve aksan duyarsız arar, başka kullanıcının kişiselini hariç tutar',
      () async {
        await seedCatalog('f1', 'Tavuk Göğsü');
        await seedCatalog('f2', 'Kırmızı Mercimek');
        await seedCustom('c1', 'Tavuklu Pilav', userId: uid);
        await seedCustom('c2', 'Tavuk Çorbası', userId: 'u2');

        final lower = await q.search(uid, 'tavuk');
        final upper = await q.search(uid, 'TAVUK');
        final folded = await q.search(uid, 'gogsu');
        final turkish = await q.search(uid, 'KIRMIZI');
        final none = await q.search(uid, 'balık');

        expect(lower.map((e) => e.name), ['Tavuklu Pilav', 'Tavuk Göğsü']);
        expect(upper.map((e) => e.name), ['Tavuklu Pilav', 'Tavuk Göğsü']);
        expect(folded.map((e) => e.name), ['Tavuk Göğsü']);
        expect(turkish.map((e) => e.name), ['Kırmızı Mercimek']);
        expect(none, isEmpty);
        expect((await q.search(uid, ' ', limit: 2)), hasLength(2));
      },
    );
  });

  group('byCategory', () {
    test('kategorideki yemekleri kişisel önde Türkçe ad sırasıyla döner', () async {
      await seedCatalog('f_fish_1', 'Somon', category: 'fish');
      await seedCatalog('f_fish_2', 'Çipura', category: 'fish');
      await seedCatalog('f_meat', 'Bonfile', category: 'meat');
      await seedCustom('c_fish', 'Ev Yapımı Levrek', userId: uid, category: 'fish');
      await seedCustom('c_other_default', 'Özel Sos', userId: uid);
      await seedCustom('c_u2', 'Başkasının Balığı', userId: 'u2', category: 'fish');

      final fish = await q.byCategory(uid, 'fish');
      expect(fish.map((e) => e.name), ['Ev Yapımı Levrek', 'Çipura', 'Somon']);
      expect(fish.first.customFoodId, 'c_fish');

      final other = await q.byCategory(uid, 'other');
      expect(other.map((e) => e.name), ['Özel Sos']);

      expect(await q.byCategory(uid, 'soup'), isEmpty);
    });
  });

  Future<void> seedFavorite(
    String id, {
    String userId = uid,
    String? foodId,
    String? customFoodId,
    String createdAt = ts,
  }) => db
      .into(db.favoriteFoods)
      .insert(
        FavoriteFoodsCompanion.insert(
          id: id,
          userId: userId,
          foodId: Value(foodId),
          customFoodId: Value(customFoodId),
          createdAt: createdAt,
          updatedAt: createdAt,
        ),
      );

  group('favorites', () {
    test('favorites returns last logged amount', () async {
      await seedCatalog(
        'f1',
        'Tavuk Göğsü',
        kcal: 165,
        servingGrams: 150,
        servingLabel: '1 porsiyon (150 g)',
      );
      await seedCatalog(
        'f2',
        'Mercimek Çorbası',
        kcal: 60,
        servingGrams: 250,
        servingLabel: '1 kase (250 g)',
      );
      await seedCatalog('f3', 'Yulaf', kcal: 389, servingGrams: 0, servingLabel: '');

      // f1 için iki kayıt: son kayıt 80 g.
      await seedEntry(
        'e1',
        '2026-11-20',
        Meal.lunch,
        'Tavuk Göğsü',
        foodId: 'f1',
        amount: 1,
        unit: AmountUnit.serving,
        grams: 150,
        kcal: 247.5,
        loggedAt: '2026-11-20T12:00:00Z',
      );
      await seedEntry(
        'e2',
        '2026-11-27',
        Meal.dinner,
        'Tavuk Göğsü',
        foodId: 'f1',
        amount: 80,
        unit: AmountUnit.g,
        grams: 80,
        kcal: 132,
        loggedAt: '2026-11-27T19:00:00Z',
      );

      await seedFavorite('fav1', foodId: 'f1', createdAt: '2026-11-25T10:00:00Z');
      await seedFavorite('fav2', foodId: 'f2', createdAt: '2026-11-25T11:00:00Z');
      await seedFavorite('fav3', foodId: 'f3', createdAt: '2026-11-25T12:00:00Z');

      final list = await q.favorites(uid);
      expect(list.map((e) => e.name), ['Mercimek Çorbası', 'Tavuk Göğsü', 'Yulaf']);

      // Kaydı olmayan porsiyonlu favori -> (1, serving) + defaultPortion kalorisi.
      expect(list[0].item?.foodId, 'f2');
      expect(list[0].amount, 1);
      expect(list[0].unit, AmountUnit.serving);
      expect(list[0].kcal, 150);
      expect(list[0].lastAt, DateTime.utc(2026, 11, 25, 11));

      // 80 g kaydı olan favori -> son kaydın miktarı ve tarihi.
      expect(list[1].item?.foodId, 'f1');
      expect(list[1].amount, 80);
      expect(list[1].unit, AmountUnit.g);
      expect(list[1].kcal, 132);
      expect(list[1].lastAt, DateTime.utc(2026, 11, 27, 19));

      // Kaydı ve porsiyonu olmayan favori -> (100, g).
      expect(list[2].item?.foodId, 'f3');
      expect(list[2].amount, 100);
      expect(list[2].unit, AmountUnit.g);
      expect(list[2].kcal, 389);
      expect(list[2].lastAt, DateTime.utc(2026, 11, 25, 12));
    });

    test('favorites works for custom foods', () async {
      await seedCustom(
        'c1',
        'Ev Köftesi',
        kcal: 250,
        servingGrams: 120,
        servingLabel: '1 porsiyon (120 g)',
      );
      await seedCustom('c2', 'Özel Salata', kcal: 80, servingGrams: 200, servingLabel: '1 kase');
      await seedCustom('c_other', 'Başkasının Yemeği', userId: 'u2');

      await seedEntry(
        'ec1',
        '2026-11-26',
        Meal.lunch,
        'Ev Köftesi',
        customFoodId: 'c1',
        amount: 2,
        unit: AmountUnit.serving,
        grams: 240,
        kcal: 600,
        loggedAt: '2026-11-26T13:00:00Z',
      );

      await seedFavorite('fav_c1', customFoodId: 'c1', createdAt: '2026-11-25T09:00:00Z');
      await seedFavorite('fav_c2', customFoodId: 'c2', createdAt: '2026-11-25T09:30:00Z');
      await seedFavorite('fav_u2', userId: 'u2', customFoodId: 'c_other');

      final list = await q.favorites(uid);
      expect(list.map((e) => e.name), ['Ev Köftesi', 'Özel Salata']);
      expect(list[0].item?.customFoodId, 'c1');
      expect(list[0].amount, 2);
      expect(list[0].unit, AmountUnit.serving);
      expect(list[0].kcal, 600);
      expect(list[0].lastAt, DateTime.utc(2026, 11, 26, 13));

      expect(list[1].item?.customFoodId, 'c2');
      expect(list[1].amount, 1);
      expect(list[1].unit, AmountUnit.serving);
      expect(list[1].kcal, 160);
      expect(list[1].lastAt, DateTime.utc(2026, 11, 25, 9, 30));
    });

    test('favorites sorts by Turkish name and isFavorite checks user scope', () async {
      await seedCatalog('f_s', 'Süt');
      await seedCatalog('f_sh', 'Şeftali');
      await seedCatalog('f_c', 'Çilek');
      await seedCustom('c_i', 'İncir');

      await seedFavorite('fav_s', foodId: 'f_s');
      await seedFavorite('fav_sh', foodId: 'f_sh');
      await seedFavorite('fav_c', foodId: 'f_c');
      await seedFavorite('fav_other', userId: 'u2', customFoodId: 'c_i');

      final list = await q.favorites(uid);
      expect(list.map((e) => e.name), ['Çilek', 'Şeftali', 'Süt']);

      const sutItem = FoodItem(
        foodId: 'f_s',
        name: 'Süt',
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
      const incirItem = FoodItem(
        customFoodId: 'c_i',
        name: 'İncir',
        per100: FoodNutrients(
          kcalPer100g: 200,
          proteinPer100g: 10,
          carbPer100g: 20,
          fatPer100g: 8,
          defaultServingGrams: 100,
        ),
        servingGrams: 100,
        servingLabel: '100 g',
      );

      expect(await q.isFavorite(uid, sutItem), isTrue);
      expect(await q.isFavorite(uid, incirItem), isFalse);
      expect(await q.isFavorite('u2', incirItem), isTrue);
    });
  });

  group('nutritionByDay', () {
    test('nutritionByDay sums kcal and protein', () async {
      await seedEntry(
        'n1',
        '2026-11-25',
        Meal.breakfast,
        'Yulaf',
        kcal: 300,
        protein: 12.5,
        loggedAt: '2026-11-25T08:00:00Z',
      );
      await seedEntry(
        'n2',
        '2026-11-25',
        Meal.lunch,
        'Tavuk',
        kcal: 450.5,
        protein: 40.0,
        loggedAt: '2026-11-25T12:00:00Z',
      );
      await seedEntry(
        'n3',
        '2026-11-27',
        Meal.dinner,
        'Balık',
        kcal: 500,
        protein: 35.0,
        loggedAt: '2026-11-27T19:00:00Z',
      );
      // Aralık dışı ve başka kullanıcı kayıtları dahil edilmemeli.
      await seedEntry(
        'out_before',
        '2026-11-23',
        Meal.dinner,
        'Eski',
        kcal: 900,
        protein: 50,
        loggedAt: '2026-11-23T19:00:00Z',
      );
      await seedEntry(
        'out_after',
        '2026-11-29',
        Meal.dinner,
        'Sonra',
        kcal: 700,
        protein: 30,
        loggedAt: '2026-11-29T19:00:00Z',
      );
      await seedEntry(
        'out_user',
        '2026-11-25',
        Meal.dinner,
        'Başkası',
        userId: 'u2',
        kcal: 999,
        protein: 80,
        loggedAt: '2026-11-25T19:00:00Z',
      );

      final map = await q.nutritionByDay(uid, '2026-11-24', '2026-11-28');
      expect(map, {
        '2026-11-25': (kcal: 750.5, protein: 52.5),
        '2026-11-27': (kcal: 500.0, protein: 35.0),
      });
      expect(map.containsKey('2026-11-26'), isFalse);
    });
  });

  group('watchFoodDataChanges', () {
    test('yemek kaydı değişince akış bildirir', () async {
      var hits = 0;
      final sub = q.watchFoodDataChanges().listen((_) => hits++);
      await pumpEventQueue();
      await seedEntry(
        'w1',
        '2026-11-28',
        Meal.breakfast,
        'Yumurta',
        loggedAt: '2026-11-28T08:00:00Z',
      );
      await pumpEventQueue();
      await sub.cancel();
      expect(hits, greaterThanOrEqualTo(1));
    });
  });
}
