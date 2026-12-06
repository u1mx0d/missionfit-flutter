import 'package:drift/drift.dart';

import '../../domain/dates.dart';
import '../../domain/food.dart';
import '../../domain/nutrition.dart';
import '../../domain/turkish_text.dart';
import '../db/database.dart';

DateTime _utc(String s) => DateTime.parse(s).toUtc();

Meal _meal(String s) => Meal.values.firstWhere((m) => m.name == s, orElse: () => Meal.snack);

AmountUnit _unit(String s) =>
    AmountUnit.values.firstWhere((u) => u.name == s, orElse: () => AmountUnit.g);

const _keep = Object();

/// Katalog (`foods`) ya da kişisel (`custom_foods`) yemek seçeneği.
class FoodItem {
  const FoodItem({
    this.foodId,
    this.customFoodId,
    required this.name,
    required this.per100,
    required this.servingGrams,
    required this.servingLabel,
  });

  final String? foodId;
  final String? customFoodId;
  final String name;
  final FoodNutrients per100;
  final double servingGrams;
  final String servingLabel;
}

/// Bir yemek satırı ya da varsayılan seçim için miktar + birim ikilisi.
typedef Portion = ({double amount, AmountUnit unit});

/// Yemeğin varsayılan miktarı: porsiyon gramı tanımlıysa 1 porsiyon, yoksa 100 g.
Portion defaultPortion(FoodItem item) => item.per100.defaultServingGrams > 0
    ? (amount: 1.0, unit: AmountUnit.serving)
    : (amount: 100.0, unit: AmountUnit.g);

/// Günlüğe eklenmiş tek yemek kaydı (`food_entries`).
class LoggedFood {
  const LoggedFood({
    required this.id,
    required this.date,
    required this.meal,
    required this.name,
    this.foodId,
    this.customFoodId,
    required this.amount,
    required this.unit,
    required this.grams,
    required this.kcal,
    required this.protein,
    required this.carb,
    required this.fat,
    this.manualKcal = false,
    required this.loggedAt,
  });

  final String id;
  final LocalDate date;
  final Meal meal;
  final String name;
  final String? foodId;
  final String? customFoodId;
  final double amount;
  final AmountUnit unit;
  final double grams;
  final double kcal;
  final double protein;
  final double carb;
  final double fat;
  final bool manualKcal;
  final DateTime loggedAt;

  LoggedFood copyWith({
    LocalDate? date,
    Meal? meal,
    String? name,
    Object? foodId = _keep,
    Object? customFoodId = _keep,
    double? amount,
    AmountUnit? unit,
    double? grams,
    double? kcal,
    double? protein,
    double? carb,
    double? fat,
    bool? manualKcal,
    DateTime? loggedAt,
  }) => LoggedFood(
    id: id,
    date: date ?? this.date,
    meal: meal ?? this.meal,
    name: name ?? this.name,
    foodId: identical(foodId, _keep) ? this.foodId : foodId as String?,
    customFoodId: identical(customFoodId, _keep) ? this.customFoodId : customFoodId as String?,
    amount: amount ?? this.amount,
    unit: unit ?? this.unit,
    grams: grams ?? this.grams,
    kcal: kcal ?? this.kcal,
    protein: protein ?? this.protein,
    carb: carb ?? this.carb,
    fat: fat ?? this.fat,
    manualKcal: manualKcal ?? this.manualKcal,
    loggedAt: loggedAt ?? this.loggedAt,
  );

  @override
  bool operator ==(Object other) =>
      other is LoggedFood &&
      other.id == id &&
      other.date == date &&
      other.meal == meal &&
      other.name == name &&
      other.foodId == foodId &&
      other.customFoodId == customFoodId &&
      other.amount == amount &&
      other.unit == unit &&
      other.grams == grams &&
      other.kcal == kcal &&
      other.protein == protein &&
      other.carb == carb &&
      other.fat == fat &&
      other.manualKcal == manualKcal &&
      other.loggedAt == loggedAt;

  @override
  int get hashCode => Object.hash(
    id,
    date,
    meal,
    name,
    foodId,
    customFoodId,
    amount,
    unit,
    grams,
    kcal,
    protein,
    carb,
    fat,
    manualKcal,
    loggedAt,
  );
}

/// Son yedikler listesi için tekilleştirilmiş yemek özeti.
class RecentFood {
  const RecentFood({
    this.item,
    required this.name,
    required this.amount,
    required this.unit,
    required this.kcal,
    required this.lastAt,
  });

  final FoodItem? item;
  final String name;
  final double amount;
  final AmountUnit unit;
  final double kcal;
  final DateTime lastAt;
}

/// Kalori sekmesinin okuma sorguları (yazım: `FoodRepository`).
class FoodQueries {
  FoodQueries(this._db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  LoggedFood _logged(FoodEntry r) => LoggedFood(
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
    loggedAt: _utc(r.loggedAt),
  );

  List<LoggedFood> _mapSortedDay(List<FoodEntry> rows) {
    final list = [for (final r in rows) _logged(r)];
    list.sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
    return list;
  }

  FoodItem _fromCatalog(Food f) => FoodItem(
    foodId: f.id,
    name: f.nameTr,
    per100: FoodNutrients(
      kcalPer100g: f.kcalPer100g,
      proteinPer100g: f.proteinPer100g,
      carbPer100g: f.carbPer100g,
      fatPer100g: f.fatPer100g,
      defaultServingGrams: f.defaultServingGrams,
    ),
    servingGrams: f.defaultServingGrams,
    servingLabel: f.servingLabel,
  );

  FoodItem _fromCustom(CustomFood c) => FoodItem(
    customFoodId: c.id,
    name: c.nameTr,
    per100: FoodNutrients(
      kcalPer100g: c.kcalPer100g,
      proteinPer100g: c.proteinPer100g,
      carbPer100g: c.carbPer100g,
      fatPer100g: c.fatPer100g,
      defaultServingGrams: c.defaultServingGrams,
    ),
    servingGrams: c.defaultServingGrams,
    servingLabel: c.servingLabel,
  );

  /// Seçili günün kayıtlarını `loggedAt` sırasıyla izler.
  Stream<List<LoggedFood>> watchDay(String userId, LocalDate date) =>
      (_db.select(_db.foodEntries)
            ..where((r) => r.userId.equals(userId) & r.localDate.equals(date))
            ..orderBy([
              (r) => OrderingTerm.asc(r.loggedAt),
              (r) => OrderingTerm.asc(r.createdAt),
              (r) => OrderingTerm.asc(r.id),
            ]))
          .watch()
          .map(_mapSortedDay);

  Selectable<TypedResult> _kcalByDayQuery(
    String userId,
    LocalDate from,
    LocalDate to,
    Expression<double> totalCol,
  ) => _db.selectOnly(_db.foodEntries)
    ..addColumns([_db.foodEntries.localDate, totalCol])
    ..where(
      _db.foodEntries.userId.equals(userId) &
          _db.foodEntries.localDate.isBiggerOrEqualValue(from) &
          _db.foodEntries.localDate.isSmallerOrEqualValue(to),
    )
    ..groupBy([_db.foodEntries.localDate]);

  Map<LocalDate, double> _kcalMap(List<TypedResult> rows, Expression<double> totalCol) => {
    for (final r in rows) r.read(_db.foodEntries.localDate)!: r.read(totalCol) ?? 0.0,
  };

  /// `[from, to]` aralığında kaydı olan günlerin toplam kalorileri.
  Future<Map<LocalDate, double>> kcalByDay(String userId, LocalDate from, LocalDate to) async {
    final total = _db.foodEntries.kcal.sum();
    final rows = await _kcalByDayQuery(userId, from, to, total).get();
    return _kcalMap(rows, total);
  }

  /// `[from, to]` aralığında gün bazında toplam kalorileri izler.
  Stream<Map<LocalDate, double>> watchKcalByDay(String userId, LocalDate from, LocalDate to) {
    final total = _db.foodEntries.kcal.sum();
    return _kcalByDayQuery(userId, from, to, total).watch().map((rows) => _kcalMap(rows, total));
  }

  String _recentKey(FoodEntry r) {
    if (r.foodId != null) return 'food:${r.foodId}';
    if (r.customFoodId != null) return 'custom:${r.customFoodId}';
    return 'manual:${turkishKey(r.name)}';
  }

  /// Son [days] gün kayıtlardan yemek başına tekil, en son yenen üstte en çok [limit] öğe.
  Future<List<RecentFood>> recents(String userId, {int days = 30, int limit = 15}) async {
    if (days <= 0 || limit <= 0) return const [];
    final cutoff = _clock().toUtc().subtract(Duration(days: days));
    final rows =
        await (_db.select(_db.foodEntries)
              ..where((r) => r.userId.equals(userId))
              ..orderBy([(r) => OrderingTerm.desc(r.loggedAt)]))
            .get();

    final candidates = <({FoodEntry row, DateTime at})>[];
    for (final r in rows) {
      final at = _utc(r.loggedAt);
      if (!at.isBefore(cutoff)) candidates.add((row: r, at: at));
    }
    candidates.sort((a, b) {
      final byAt = b.at.compareTo(a.at);
      if (byAt != 0) return byAt;
      final byCreated = b.row.createdAt.compareTo(a.row.createdAt);
      if (byCreated != 0) return byCreated;
      return b.row.id.compareTo(a.row.id);
    });

    final picked = <({FoodEntry row, DateTime at})>[];
    final seen = <String>{};
    for (final c in candidates) {
      if (!seen.add(_recentKey(c.row))) continue;
      picked.add(c);
      if (picked.length >= limit) break;
    }
    if (picked.isEmpty) return const [];

    final foodIds = {for (final p in picked) ?p.row.foodId};
    final customIds = {for (final p in picked) ?p.row.customFoodId};
    final foods = foodIds.isEmpty
        ? const <String, FoodItem>{}
        : {
            for (final f in await (_db.select(_db.foods)..where((t) => t.id.isIn(foodIds))).get())
              f.id: _fromCatalog(f),
          };
    final customRows = customIds.isEmpty
        ? const <CustomFood>[]
        : await (_db.select(_db.customFoods)..where((t) => t.id.isIn(customIds))).get();
    final customs = {for (final c in customRows) c.id: _fromCustom(c)};

    return [
      for (final p in picked)
        RecentFood(
          item: p.row.foodId != null
              ? foods[p.row.foodId!]
              : (p.row.customFoodId != null ? customs[p.row.customFoodId!] : null),
          name: p.row.name,
          amount: p.row.amount,
          unit: _unit(p.row.unit),
          kcal: p.row.kcal,
          lastAt: p.at,
        ),
    ];
  }

  /// Belirli bir gün ve öğünün kayıtları (`loggedAt` sırasıyla).
  Future<List<LoggedFood>> mealOn(String userId, LocalDate date, Meal meal) async {
    final rows =
        await (_db.select(_db.foodEntries)
              ..where(
                (r) =>
                    r.userId.equals(userId) & r.localDate.equals(date) & r.meal.equals(meal.name),
              )
              ..orderBy([
                (r) => OrderingTerm.asc(r.loggedAt),
                (r) => OrderingTerm.asc(r.createdAt),
                (r) => OrderingTerm.asc(r.id),
              ]))
            .get();
    return _mapSortedDay(rows);
  }

  /// Katalog ve kullanıcının kişisel yemeklerinde `turkishKey` ile arama (kişisel yemekler önde).
  Future<List<FoodItem>> search(String userId, String query, {int limit = 30}) async {
    if (limit <= 0) return const [];
    final key = turkishKey(query);
    final customRows = await (_db.select(
      _db.customFoods,
    )..where((r) => r.userId.equals(userId))).get();
    final catalogRows = await _db.select(_db.foods).get();

    int compareNames(String a, String b) {
      final ka = turkishKey(a);
      final kb = turkishKey(b);
      if (key.isNotEmpty) {
        final sa = ka.startsWith(key);
        final sb = kb.startsWith(key);
        if (sa != sb) return sa ? -1 : 1;
      }
      return ka.compareTo(kb);
    }

    final customs = [
      for (final c in customRows)
        if (key.isEmpty || turkishKey(c.nameTr).contains(key)) _fromCustom(c),
    ]..sort((a, b) => compareNames(a.name, b.name));

    final foods = [
      for (final f in catalogRows)
        if (key.isEmpty || turkishKey(f.nameTr).contains(key)) _fromCatalog(f),
    ]..sort((a, b) => compareNames(a.name, b.name));

    return [...customs, ...foods].take(limit).toList();
  }

  /// Belirli bir kategorideki katalog ve kullanıcının kişisel yemeklerini ad sırasıyla döner
  /// (kişisel yemekler önde; kişisel yemeklerin varsayılan kategorisi `other`).
  Future<List<FoodItem>> byCategory(String userId, String category) async {
    final customRows = await (_db.select(
      _db.customFoods,
    )..where((r) => r.userId.equals(userId) & r.category.equals(category))).get();
    final catalogRows = await (_db.select(
      _db.foods,
    )..where((r) => r.category.equals(category))).get();

    int byName(FoodItem a, FoodItem b) => turkishKey(a.name).compareTo(turkishKey(b.name));

    final customs = [for (final c in customRows) _fromCustom(c)]..sort(byName);
    final foods = [for (final f in catalogRows) _fromCatalog(f)]..sort(byName);
    return [...customs, ...foods];
  }

  /// Kullanıcının favori yemeklerini Türkçe ad sırasıyla döner.
  ///
  /// Miktar ve kalori için yemeğin son kaydı varsa onun değerini, yoksa [defaultPortion]
  /// hesabını kullanır; `lastAt` son kayıt zamanı ya da favori eklenme (`created_at`) zamanıdır.
  Future<List<RecentFood>> favorites(String userId) async {
    final favRows = await (_db.select(
      _db.favoriteFoods,
    )..where((r) => r.userId.equals(userId))).get();
    if (favRows.isEmpty) return const [];

    final foodIds = {for (final f in favRows) ?f.foodId};
    final customIds = {for (final f in favRows) ?f.customFoodId};
    if (foodIds.isEmpty && customIds.isEmpty) return const [];

    final foods = foodIds.isEmpty
        ? const <String, FoodItem>{}
        : {
            for (final f in await (_db.select(_db.foods)..where((t) => t.id.isIn(foodIds))).get())
              f.id: _fromCatalog(f),
          };
    final customRows = customIds.isEmpty
        ? const <CustomFood>[]
        : await (_db.select(_db.customFoods)..where((t) => t.id.isIn(customIds))).get();
    final customs = {for (final c in customRows) c.id: _fromCustom(c)};

    final entryRows =
        await (_db.select(_db.foodEntries)..where((r) {
              final byUser = r.userId.equals(userId);
              if (foodIds.isNotEmpty && customIds.isNotEmpty) {
                return byUser & (r.foodId.isIn(foodIds) | r.customFoodId.isIn(customIds));
              }
              if (foodIds.isNotEmpty) return byUser & r.foodId.isIn(foodIds);
              return byUser & r.customFoodId.isIn(customIds);
            }))
            .get();

    // Son kaydı seçerken `recents` ile aynı zaman + bağ kırma sırasını uygula.
    final sortedEntries = [for (final r in entryRows) (row: r, at: _utc(r.loggedAt))]
      ..sort((a, b) {
        final byAt = b.at.compareTo(a.at);
        if (byAt != 0) return byAt;
        final byCreated = b.row.createdAt.compareTo(a.row.createdAt);
        if (byCreated != 0) return byCreated;
        return b.row.id.compareTo(a.row.id);
      });

    final latestByKey = <String, ({FoodEntry row, DateTime at})>{};
    for (final e in sortedEntries) {
      latestByKey.putIfAbsent(_recentKey(e.row), () => e);
    }

    final seenKeys = <String>{};
    final result = <RecentFood>[];
    for (final fav in favRows) {
      final String? key;
      final FoodItem? item;
      if (fav.foodId != null) {
        key = 'food:${fav.foodId}';
        item = foods[fav.foodId!];
      } else if (fav.customFoodId != null) {
        key = 'custom:${fav.customFoodId}';
        item = customs[fav.customFoodId!];
      } else {
        continue;
      }
      if (item == null || !seenKeys.add(key)) continue;

      final latest = latestByKey[key];
      if (latest != null) {
        result.add(
          RecentFood(
            item: item,
            name: item.name,
            amount: latest.row.amount,
            unit: _unit(latest.row.unit),
            kcal: latest.row.kcal,
            lastAt: latest.at,
          ),
        );
      } else {
        final portion = defaultPortion(item);
        final calc = foodEntryCalc(item.per100, portion.amount, portion.unit);
        final kcal = calc is FoodCalcOk ? calc.values.kcal : item.per100.kcalPer100g;
        result.add(
          RecentFood(
            item: item,
            name: item.name,
            amount: portion.amount,
            unit: portion.unit,
            kcal: kcal,
            lastAt: _utc(fav.createdAt),
          ),
        );
      }
    }

    result.sort((a, b) => turkishKey(a.name).compareTo(turkishKey(b.name)));
    return result;
  }

  /// Yemeğin kullanıcının favorilerinde olup olmadığını döner.
  Future<bool> isFavorite(String userId, FoodItem item) async {
    final foodId = item.foodId;
    final customFoodId = item.customFoodId;
    if ((foodId == null) == (customFoodId == null)) return false;
    final row =
        await (_db.select(_db.favoriteFoods)
              ..where((t) {
                final byUser = t.userId.equals(userId);
                if (foodId != null) return byUser & t.foodId.equals(foodId);
                return byUser & t.customFoodId.equals(customFoodId!);
              })
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  /// `[from, to]` aralığında kaydı olan günlerin toplam kalori ve protein değerleri.
  Future<Map<LocalDate, ({double kcal, double protein})>> nutritionByDay(
    String userId,
    LocalDate from,
    LocalDate to,
  ) async {
    final totalKcal = _db.foodEntries.kcal.sum();
    final totalProtein = _db.foodEntries.protein.sum();
    final rows =
        await (_db.selectOnly(_db.foodEntries)
              ..addColumns([_db.foodEntries.localDate, totalKcal, totalProtein])
              ..where(
                _db.foodEntries.userId.equals(userId) &
                    _db.foodEntries.localDate.isBiggerOrEqualValue(from) &
                    _db.foodEntries.localDate.isSmallerOrEqualValue(to),
              )
              ..groupBy([_db.foodEntries.localDate]))
            .get();
    return {
      for (final r in rows)
        r.read(_db.foodEntries.localDate)!: (
          kcal: r.read(totalKcal) ?? 0.0,
          protein: r.read(totalProtein) ?? 0.0,
        ),
    };
  }

  /// Yemek kayıtları tablosu her değiştiğinde bir olay yayar.
  Stream<void> watchFoodDataChanges() =>
      _db.tableUpdates(TableUpdateQuery.onAllTables([_db.foodEntries]));
}
