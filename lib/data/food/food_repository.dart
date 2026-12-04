import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/dates.dart';
import '../../domain/food.dart';
import '../../domain/js_math.dart';
import '../../domain/nutrition.dart';
import '../db/database.dart';
import '../sync/outbox.dart';
import '../sync/outbox_queue.dart';
import 'food_queries.dart';

String _iso(DateTime t) => t.toUtc().toIso8601String();
DateTime _parse(String s) => DateTime.parse(s).toUtc();
double _round1(double v) => jsRound(v * 10) / 10;

Meal _meal(String s) => Meal.values.firstWhere((m) => m.name == s, orElse: () => Meal.snack);

AmountUnit _unit(String s) =>
    AmountUnit.values.firstWhere((u) => u.name == s, orElse: () => AmountUnit.g);

/// Yemek yazımı: yerel drift satırı + aynı transaction'da outbox işlemi.
class FoodRepository {
  FoodRepository(
    this._db,
    this._outbox, {
    this._userId,
    DateTime Function()? clock,
    String Function()? newId,
  }) : _clock = clock ?? DateTime.now,
       _newId = newId ?? const Uuid().v4;

  static const maxCustomKcalPer100g = 950.0;
  static const maxCustomMacroPer100g = 100.0;

  final AppDatabase _db;
  final OutboxRepository _outbox;
  final String? _userId;
  final DateTime Function() _clock;
  final String Function() _newId;
  int _counter = 0;

  String get _requireUserId {
    final uid = _userId;
    if (uid == null) throw StateError('Oturum yok');
    return uid;
  }

  Future<void> _enqueue(String table, String id, String action, Map<String, Object?> payload) {
    final now = _clock();
    return _outbox.enqueue(
      OutboxOp(
        opId: '$table-$id-${now.microsecondsSinceEpoch}-${_counter++}',
        key: '$table:$id',
        type: '$table.$action',
        payload: payload,
        attempts: 0,
        createdAt: now.millisecondsSinceEpoch,
      ),
    );
  }

  // `created_at`/`updated_at` sunucuda damgalanır; yüke girmez.
  Map<String, Object?> _entryPayload(FoodEntry r) => {
    'id': r.id,
    'user_id': r.userId,
    'local_date': r.localDate,
    'meal': r.meal,
    'food_id': r.foodId,
    'custom_food_id': r.customFoodId,
    'name': r.name,
    'amount': r.amount,
    'unit': r.unit,
    'grams': r.grams,
    'kcal': r.kcal,
    'protein': r.protein,
    'carb': r.carb,
    'fat': r.fat,
    'is_manual_override': r.isManualOverride,
    'logged_at': r.loggedAt,
  };

  Map<String, Object?> _customFoodPayload(CustomFood r) => {
    'id': r.id,
    'user_id': r.userId,
    'name_tr': r.nameTr,
    'category': r.category,
    'kcal_per_100g': r.kcalPer100g,
    'protein_per_100g': r.proteinPer100g,
    'carb_per_100g': r.carbPer100g,
    'fat_per_100g': r.fatPer100g,
    'default_serving_grams': r.defaultServingGrams,
    'serving_label': r.servingLabel,
  };

  Map<String, Object?> _favoritePayload(FavoriteFood r) => {
    'id': r.id,
    'user_id': r.userId,
    'food_id': r.foodId,
    'custom_food_id': r.customFoodId,
  };

  Future<void> _writeEntry(FoodEntry row) async {
    await _db.into(_db.foodEntries).insertOnConflictUpdate(row);
    await _enqueue('food_entries', row.id, 'upsert', _entryPayload(row));
  }

  LoggedFood _toLogged(FoodEntry r) => LoggedFood(
    id: r.id,
    date: r.localDate,
    meal: _meal(r.meal),
    name: r.name,
    foodId: r.foodId,
    customFoodId: r.customFoodId,
    amount: r.amount,
    unit: _unit(r.unit),
    grams: r.grams,
    kcal: r.kcal,
    protein: r.protein,
    carb: r.carb,
    fat: r.fat,
    manualKcal: r.isManualOverride,
    loggedAt: _parse(r.loggedAt),
  );

  void _validateManual({
    required double amount,
    required double grams,
    required double kcal,
    required double protein,
    required double carb,
    required double fat,
  }) {
    if (!amount.isFinite || amount <= 0) {
      throw ArgumentError.value(amount, 'amount', 'Pozitif olmalı');
    }
    if (!grams.isFinite || grams <= 0 || grams > maxEntryGrams) {
      throw ArgumentError.value(grams, 'grams', '0–$maxEntryGrams arası olmalı');
    }
    if (!kcal.isFinite || kcal < 0 || kcal > maxManualKcal) {
      throw ArgumentError.value(kcal, 'kcal', '0–$maxManualKcal arası olmalı');
    }
    for (final (label, v) in [('protein', protein), ('carb', carb), ('fat', fat)]) {
      if (!v.isFinite || v < 0) throw ArgumentError.value(v, label, 'Negatif olamaz');
    }
  }

  Future<FoodNutrients?> _nutrientsFor({String? foodId, String? customFoodId}) async {
    if (foodId != null) {
      final f = await (_db.select(_db.foods)..where((t) => t.id.equals(foodId))).getSingleOrNull();
      if (f == null) return null;
      return FoodNutrients(
        kcalPer100g: f.kcalPer100g,
        proteinPer100g: f.proteinPer100g,
        carbPer100g: f.carbPer100g,
        fatPer100g: f.fatPer100g,
        defaultServingGrams: f.defaultServingGrams,
      );
    }
    if (customFoodId != null) {
      final c = await (_db.select(
        _db.customFoods,
      )..where((t) => t.id.equals(customFoodId))).getSingleOrNull();
      if (c == null) return null;
      return FoodNutrients(
        kcalPer100g: c.kcalPer100g,
        proteinPer100g: c.proteinPer100g,
        carbPer100g: c.carbPer100g,
        fatPer100g: c.fatPer100g,
        defaultServingGrams: c.defaultServingGrams,
      );
    }
    return null;
  }

  /// Yemek kaydı ekler. [item] varsa değerler `foodEntryCalc` ile hesaplanır; yoksa elle giriş
  /// değerleri doğrulanıp 1 ondalığa yuvarlanır.
  Future<LoggedFood> add({
    required LocalDate date,
    required Meal meal,
    required DateTime loggedAt,
    FoodItem? item,
    required String name,
    required double amount,
    required AmountUnit unit,
    required double grams,
    required double kcal,
    required double protein,
    required double carb,
    required double fat,
    bool manualKcal = false,
  }) {
    final userId = _requireUserId;
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError.value(name, 'name', 'Boş olamaz');

    final double finalGrams;
    final double finalKcal;
    final double finalProtein;
    final double finalCarb;
    final double finalFat;
    final bool finalManual;

    if (item != null) {
      final calc = foodEntryCalc(item.per100, amount, unit, manualKcal: manualKcal ? kcal : null);
      switch (calc) {
        case FoodCalcOk(:final values):
          finalGrams = values.grams;
          finalKcal = values.kcal;
          finalProtein = values.protein;
          finalCarb = values.carb;
          finalFat = values.fat;
          finalManual = values.isManualOverride;
        case FoodCalcFailed(:final error):
          throw ArgumentError('Geçersiz yemek miktarı: $error');
      }
    } else {
      final roundedGrams = _round1(grams);
      _validateManual(
        amount: amount,
        grams: roundedGrams,
        kcal: kcal,
        protein: protein,
        carb: carb,
        fat: fat,
      );
      finalGrams = roundedGrams;
      finalKcal = _round1(kcal);
      finalProtein = _round1(protein);
      finalCarb = _round1(carb);
      finalFat = _round1(fat);
      finalManual = manualKcal;
    }

    return _db.transaction(() async {
      final nowIso = _iso(_clock());
      final row = FoodEntry(
        id: _newId(),
        userId: userId,
        localDate: date,
        meal: meal.name,
        foodId: item?.foodId,
        customFoodId: item?.customFoodId,
        name: trimmed,
        amount: amount,
        unit: unit.name,
        grams: finalGrams,
        kcal: finalKcal,
        protein: finalProtein,
        carb: finalCarb,
        fat: finalFat,
        isManualOverride: finalManual,
        loggedAt: _iso(loggedAt),
        createdAt: nowIso,
        updatedAt: nowIso,
      );
      await _writeEntry(row);
      return _toLogged(row);
    });
  }

  /// Kaydı günceller; `localDate` değiştirilmez. Elle kayıtta `grams` değişir ve kcal/makrolar
  /// aynı bırakılmışsa yeni gramajla orantılı ölçeklenir.
  Future<void> update(LoggedFood e) => _db.transaction(() async {
    final old = await (_db.select(
      _db.foodEntries,
    )..where((t) => t.id.equals(e.id))).getSingleOrNull();
    if (old == null) throw StateError('Yemek kaydı bulunamadı: ${e.id}');

    var grams = _round1(e.grams);
    var kcal = _round1(e.kcal);
    var protein = _round1(e.protein);
    var carb = _round1(e.carb);
    var fat = _round1(e.fat);
    var manualKcal = e.manualKcal;

    if (e.foodId != null || e.customFoodId != null) {
      final per100 = await _nutrientsFor(foodId: e.foodId, customFoodId: e.customFoodId);
      if (per100 != null) {
        final calc = foodEntryCalc(
          per100,
          e.amount,
          e.unit,
          manualKcal: e.manualKcal ? e.kcal : null,
        );
        switch (calc) {
          case FoodCalcOk(:final values):
            grams = values.grams;
            kcal = values.kcal;
            protein = values.protein;
            carb = values.carb;
            fat = values.fat;
            manualKcal = values.isManualOverride;
          case FoodCalcFailed(:final error):
            throw ArgumentError('Geçersiz yemek miktarı: $error');
        }
      } else {
        _validateManual(
          amount: e.amount,
          grams: grams,
          kcal: kcal,
          protein: protein,
          carb: carb,
          fat: fat,
        );
      }
    } else {
      _validateManual(
        amount: e.amount,
        grams: grams,
        kcal: kcal,
        protein: protein,
        carb: carb,
        fat: fat,
      );
      if (grams != old.grams && old.grams > 0) {
        final ratio = grams / old.grams;
        if (e.kcal == old.kcal) kcal = _round1(old.kcal * ratio);
        if (e.protein == old.protein) protein = _round1(old.protein * ratio);
        if (e.carb == old.carb) carb = _round1(old.carb * ratio);
        if (e.fat == old.fat) fat = _round1(old.fat * ratio);
      }
    }

    final trimmed = e.name.trim();
    final row = old.copyWith(
      localDate: e.date,
      meal: e.meal.name,
      foodId: Value(e.foodId),
      customFoodId: Value(e.customFoodId),
      name: trimmed.isEmpty ? old.name : trimmed,
      amount: e.amount,
      unit: e.unit.name,
      grams: grams,
      kcal: kcal,
      protein: protein,
      carb: carb,
      fat: fat,
      isManualOverride: manualKcal,
      loggedAt: _iso(e.loggedAt),
      updatedAt: _iso(_clock()),
    );
    await _writeEntry(row);
  });

  /// Kaydı yerelden siler ve outbox'a `food_entries.delete` yazar.
  Future<void> delete(String id) => _db.transaction(() async {
    await (_db.delete(_db.foodEntries)..where((t) => t.id.equals(id))).go();
    await _enqueue('food_entries', id, 'delete', {'id': id});
  });

  /// Silinen kaydı aynı kimlikle geri yükler ve outbox'ta tek `upsert` durumuna getirir.
  Future<void> restore(LoggedFood e) => _db.transaction(() async {
    final userId = _requireUserId;
    final nowIso = _iso(_clock());
    final row = FoodEntry(
      id: e.id,
      userId: userId,
      localDate: e.date,
      meal: e.meal.name,
      foodId: e.foodId,
      customFoodId: e.customFoodId,
      name: e.name,
      amount: e.amount,
      unit: e.unit.name,
      grams: e.grams,
      kcal: e.kcal,
      protein: e.protein,
      carb: e.carb,
      fat: e.fat,
      isManualOverride: e.manualKcal,
      loggedAt: _iso(e.loggedAt),
      createdAt: nowIso,
      updatedAt: nowIso,
    );
    await _writeEntry(row);
  });

  /// [from] günündeki [meal] öğününün tüm kalemlerini [to] gününe [at] zamanıyla kopyalar.
  Future<List<LoggedFood>> copyMeal({
    required LocalDate from,
    required LocalDate to,
    required Meal meal,
    required DateTime at,
  }) => _db.transaction(() async {
    final userId = _requireUserId;
    final rows =
        await (_db.select(_db.foodEntries)
              ..where(
                (r) =>
                    r.userId.equals(userId) & r.localDate.equals(from) & r.meal.equals(meal.name),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.loggedAt), (r) => OrderingTerm.asc(r.id)]))
            .get();
    if (rows.isEmpty) return const [];

    final nowIso = _iso(_clock());
    final atIso = _iso(at);
    final copied = <LoggedFood>[];
    for (final r in rows) {
      final row = FoodEntry(
        id: _newId(),
        userId: userId,
        localDate: to,
        meal: meal.name,
        foodId: r.foodId,
        customFoodId: r.customFoodId,
        name: r.name,
        amount: r.amount,
        unit: r.unit,
        grams: r.grams,
        kcal: r.kcal,
        protein: r.protein,
        carb: r.carb,
        fat: r.fat,
        isManualOverride: r.isManualOverride,
        loggedAt: atIso,
        createdAt: nowIso,
        updatedAt: nowIso,
      );
      await _writeEntry(row);
      copied.add(_toLogged(row));
    }
    return copied;
  });

  /// Elle girilen yemeği 100 g'a çevirerek `custom_foods`'a kaydeder.
  /// Sınırları (`kcal/100g > 950` ya da `makro/100g > 100`) aşarsa yazmaz ve `null` döner.
  Future<FoodItem?> saveCustom({
    required String name,
    required double grams,
    required double kcal,
    double protein = 0,
    double carb = 0,
    double fat = 0,
  }) async {
    final userId = _requireUserId;
    final trimmed = name.trim();
    if (trimmed.isEmpty ||
        !grams.isFinite ||
        grams <= 0 ||
        !kcal.isFinite ||
        kcal < 0 ||
        !protein.isFinite ||
        protein < 0 ||
        !carb.isFinite ||
        carb < 0 ||
        !fat.isFinite ||
        fat < 0) {
      return null;
    }

    final factor = 100 / grams;
    final kcal100 = _round1(kcal * factor);
    final protein100 = _round1(protein * factor);
    final carb100 = _round1(carb * factor);
    final fat100 = _round1(fat * factor);
    if (kcal100 > maxCustomKcalPer100g ||
        protein100 > maxCustomMacroPer100g ||
        carb100 > maxCustomMacroPer100g ||
        fat100 > maxCustomMacroPer100g) {
      return null;
    }

    final servingGrams = _round1(grams);
    if (servingGrams <= 0) return null;
    final servingLabel = servingGrams == servingGrams.roundToDouble()
        ? '${servingGrams.toInt()} g'
        : '$servingGrams g';

    return _db.transaction(() async {
      final nowIso = _iso(_clock());
      final row = CustomFood(
        id: _newId(),
        userId: userId,
        nameTr: trimmed,
        category: 'other',
        kcalPer100g: kcal100,
        proteinPer100g: protein100,
        carbPer100g: carb100,
        fatPer100g: fat100,
        defaultServingGrams: servingGrams,
        servingLabel: servingLabel,
        createdAt: nowIso,
        updatedAt: nowIso,
      );
      await _db.into(_db.customFoods).insertOnConflictUpdate(row);
      await _enqueue('custom_foods', row.id, 'upsert', _customFoodPayload(row));
      return FoodItem(
        customFoodId: row.id,
        name: row.nameTr,
        per100: FoodNutrients(
          kcalPer100g: row.kcalPer100g,
          proteinPer100g: row.proteinPer100g,
          carbPer100g: row.carbPer100g,
          fatPer100g: row.fatPer100g,
          defaultServingGrams: row.defaultServingGrams,
        ),
        servingGrams: row.defaultServingGrams,
        servingLabel: row.servingLabel,
      );
    });
  }

  /// Yemeği favorilere ekler veya favorilerden çıkarır (`favorite_foods` + outbox).
  /// Zaten istenen durumdaysa hiçbir şey yapmaz.
  Future<void> setFavorite(FoodItem item, {required bool favorite}) => _db.transaction(() async {
    final userId = _requireUserId;
    final foodId = item.foodId;
    final customFoodId = item.customFoodId;
    if ((foodId == null) == (customFoodId == null)) {
      throw ArgumentError('Favori için foodId veya customFoodId tek başına dolu olmalı');
    }

    final existing =
        await (_db.select(_db.favoriteFoods)
              ..where((t) {
                final byUser = t.userId.equals(userId);
                if (foodId != null) return byUser & t.foodId.equals(foodId);
                return byUser & t.customFoodId.equals(customFoodId!);
              })
              ..limit(1))
            .getSingleOrNull();

    if (favorite) {
      if (existing != null) return;
      final nowIso = _iso(_clock());
      final favId = const Uuid().v5(
        Namespace.url.value,
        'missionfit:fav:$userId:${foodId ?? 'c:$customFoodId'}',
      );
      final row = FavoriteFood(
        id: favId,
        userId: userId,
        foodId: foodId,
        customFoodId: customFoodId,
        createdAt: nowIso,
        updatedAt: nowIso,
      );
      await _db.into(_db.favoriteFoods).insertOnConflictUpdate(row);
      await _enqueue('favorite_foods', row.id, 'upsert', _favoritePayload(row));
      return;
    }

    if (existing == null) return;
    await (_db.delete(_db.favoriteFoods)..where((t) => t.id.equals(existing.id))).go();
    await _enqueue('favorite_foods', existing.id, 'delete', {'id': existing.id});
  });
}
