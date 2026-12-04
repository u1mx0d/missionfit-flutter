import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/food/food_queries.dart';
import '../data/food/food_repository.dart';
import '../domain/calories.dart';
import '../domain/dates.dart';
import '../domain/macro_targets.dart';
import 'profile_controller.dart';
import 'providers.dart';
import 'today_provider.dart';

// UI katmanı veri katmanını içe aktaramaz; sorgu ve depo modelleri buradan açılır.
export '../data/food/food_queries.dart'
    show FoodItem, FoodQueries, LoggedFood, Portion, RecentFood, defaultPortion;
export '../data/food/food_repository.dart' show FoodRepository;

final foodQueriesProvider = Provider<FoodQueries>(
  (ref) => FoodQueries(ref.watch(databaseProvider), clock: ref.watch(clockProvider)),
);

final foodRepositoryProvider = Provider<FoodRepository>(
  (ref) => FoodRepository(
    ref.watch(databaseProvider),
    ref.watch(outboxProvider),
    userId: ref.watch(signedInUserIdProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Kalori sekmesinde seçili takvim günü; varsayılan profil saat diliminde bugün.
class SelectedFoodDate extends Notifier<LocalDate> {
  @override
  LocalDate build() => ref.watch(todayProvider.select((t) => t.date));

  void select(LocalDate date) => state = date;
}

final selectedFoodDateProvider = NotifierProvider<SelectedFoodDate, LocalDate>(
  SelectedFoodDate.new,
);

/// Seçili günün yemek kayıtları (`loggedAt` sırasıyla).
final dayFoodsProvider = StreamProvider.autoDispose.family<List<LoggedFood>, LocalDate>((
  ref,
  date,
) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return Stream.value(const []);
  return ref.watch(foodQueriesProvider).watchDay(userId, date);
});

/// `[weekStart, weekStart + 6]` haftasındaki günlerin toplam kalorileri.
final weekKcalProvider = StreamProvider.autoDispose.family<Map<LocalDate, double>, LocalDate>((
  ref,
  weekStart,
) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return Stream.value(const {});
  return ref.watch(foodQueriesProvider).watchKcalByDay(userId, weekStart, addDays(weekStart, 6));
});

/// `monthStart` tarihinin bulunduğu aydaki (`[1, aySonu]`) günlerin toplam kalorileri.
final monthKcalProvider = FutureProvider.autoDispose.family<Map<LocalDate, double>, LocalDate>((
  ref,
  monthStart,
) async {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return const {};
  final year = int.parse(monthStart.substring(0, 4));
  final month = int.parse(monthStart.substring(5, 7));
  final from = formatLocalDate(year, month, 1);
  final lastDay = DateTime.utc(year, month + 1, 0).day;
  final to = formatLocalDate(year, month, lastDay);
  return ref.watch(foodQueriesProvider).kcalByDay(userId, from, to);
});

/// Son 30 günde yenilen yemekler (tekil, en son yenen üstte). Yazımlardan sonra yenilenir.
final recentFoodsProvider = FutureProvider<List<RecentFood>>((ref) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return const [];
  return ref.watch(foodQueriesProvider).recents(userId);
});

String? _favoriteKey(FoodItem? item) {
  if (item == null) return null;
  if (item.foodId != null) return item.foodId;
  if (item.customFoodId != null) return 'c:${item.customFoodId}';
  return null;
}

/// Kullanıcının favori yemekleri (ad sırasıyla). `setFavorite` sonrasında yenilenir.
final favoriteFoodsProvider = FutureProvider<List<RecentFood>>((ref) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return const [];
  return ref.watch(foodQueriesProvider).favorites(userId);
});

/// Yemeğin kullanıcının favorilerinde olup olmadığı (`key`: `foodId ?? 'c:$customFoodId'`).
final isFavoriteProvider = FutureProvider.autoDispose.family<bool, String>((ref, key) async {
  final favorites = await ref.watch(favoriteFoodsProvider.future);
  return favorites.any((r) => _favoriteKey(r.item) == key);
});

/// Katalog ve kişisel yemeklerde Türkçe karakter duyarsız arama.
final foodSearchProvider = FutureProvider.autoDispose.family<List<FoodItem>, String>((ref, query) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return const [];
  return ref.watch(foodQueriesProvider).search(userId, query);
});

/// Belirli bir kategorideki katalog ve kullanıcının kişisel yemekleri.
final foodsByCategoryProvider = FutureProvider.autoDispose.family<List<FoodItem>, String>((
  ref,
  category,
) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return const [];
  return ref.watch(foodQueriesProvider).byCategory(userId, category);
});

/// Profilin etkin günlük kalori hedefi (elle girilmişse onu, değilse otomatik hedefi döner).
int? effectiveCalorieTarget(Profile? profile, int currentYear) {
  if (profile == null) return null;
  if (profile.calorieTargetIsManual) return profile.calorieTarget;
  return calorieTargetForProfile(
        ProfileForTarget(
          sex: profile.sex,
          birthYear: profile.birthYear,
          heightCm: profile.heightCm,
          weightKg: profile.weightKg,
          activityLevel: profile.activityLevel,
          goal: profile.goal,
        ),
        currentYear,
      )?.target ??
      profile.calorieTarget;
}

/// Etkin günlük makro hedefleri (gram): profil elle değerleri kural tabanlı otomatik hedefin
/// alan bazında üzerine yazılır.
final macroTargetsProvider = Provider<MacroTargets>((ref) {
  final profile = ref.watch(profileProvider).value;
  if (profile == null) return (protein: null, carb: null, fat: null);
  final year = int.parse(ref.watch(todayProvider.select((t) => t.date)).substring(0, 4));
  final auto = autoMacroTargets(
    weightKg: profile.weightKg,
    calorieTarget: effectiveCalorieTarget(profile, year),
    losing: profile.goal == Goal.lose,
  );
  return effectiveMacroTargets(
    auto,
    protein: profile.proteinTargetG,
    carb: profile.carbTargetG,
    fat: profile.fatTargetG,
  );
});
