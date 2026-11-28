import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/food_providers.dart';
import '../../app/profile_controller.dart';
import '../../app/today_provider.dart';
import '../../domain/calories.dart';
import '../../domain/nutrition.dart';
import '../../domain/week.dart';
import '../components/dot_grid.dart';
import 'calorie_summary.dart';
import 'date_strip.dart';
import 'meal_flow.dart';

int? _effectiveCalorieTarget(Profile? profile, int currentYear) {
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

/// Kalori sekmesi ana ekranı: tarih şeridi, konuşan cümle, üç sütun özet,
/// makro satırı ve akış grafiği / öğün blokları.
class CaloriesScreen extends ConsumerWidget {
  const CaloriesScreen({
    super.key,
    this.showCalendar,
    this.onAdd,
    this.onEditEntry,
    this.onSetTarget,
  });

  /// Görev 6 takvim penceresi callback'i.
  final VoidCallback? showCalendar;

  /// Görev 5 yemek ekleme ekranı callback'i.
  final ValueChanged<Meal>? onAdd;

  /// Görev 5 kayıt düzenleme ekranı callback'i.
  final ValueChanged<LoggedFood>? onEditEntry;

  /// Hedef eksikliğinde Profil > Vücut ve hedef ekranına yönlendirme.
  final VoidCallback? onSetTarget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final selectedDate = ref.watch(selectedFoodDateProvider);
    final profile = ref.watch(profileProvider).value;
    final weekStartsOn = profile?.weekStartsOn ?? WeekStartsOn.monday;
    final timeZone = profile?.timezone ?? defaultTimeZone;
    final year = int.parse(today.date.substring(0, 4));
    final target = _effectiveCalorieTarget(profile, year);
    final macroTargets = ref.watch(macroTargetsProvider);
    final foodsAsync = ref.watch(dayFoodsProvider(selectedDate));

    final foods = foodsAsync.value ?? const <LoggedFood>[];
    final entries = [
      for (final f in foods)
        NutritionEntry(meal: f.meal, kcal: f.kcal, protein: f.protein, carb: f.carb, fat: f.fat),
    ];
    final summary = dailyNutritionSummary(entries, target);
    // Antrenmanda yakılan günlük kcal sağlayıcısı henüz yok; spec §1.2 gereği 0 geçilir.
    const burnedKcal = 0.0;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 12, 10, 24),
              children: [
                DateStrip(
                  selectedDate: selectedDate,
                  today: today.date,
                  weekStartsOn: weekStartsOn,
                  target: target,
                  onSelectDate: (d) => ref.read(selectedFoodDateProvider.notifier).select(d),
                  onShowCalendar: showCalendar,
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (foodsAsync.isLoading && !foodsAsync.hasValue)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 32),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (foodsAsync.hasError && !foodsAsync.hasValue)
                        _RetryLine(
                          text: 'Günlük kayıtlar yüklenemedi.',
                          onRetry: () => ref.invalidate(dayFoodsProvider(selectedDate)),
                        )
                      else ...[
                        CalorieSummary(
                          selectedDate: selectedDate,
                          today: today.date,
                          summary: summary,
                          macroTargets: macroTargets,
                          burnedKcal: burnedKcal,
                          hasEntries: foods.isNotEmpty,
                          onSetTarget: () {
                            if (onSetTarget != null) {
                              onSetTarget!();
                            } else {
                              GoRouter.maybeOf(context)?.push('/profil/vucut');
                            }
                          },
                        ),
                        const SizedBox(height: 20),
                        MealFlow(
                          foods: foods,
                          target: target,
                          consumedKcal: summary.totals.kcal,
                          minutesOfDay: today.minutes,
                          timeZone: timeZone,
                          onAddMeal: onAdd,
                          onEditEntry: onEditEntry,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RetryLine extends StatelessWidget {
  const _RetryLine({required this.text, required this.onRetry});
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(text, style: TextStyle(color: t.textMuted, fontSize: 14)),
        ),
        TextButton(
          onPressed: onRetry,
          style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: t.text),
          child: const Text('Tekrar dene'),
        ),
      ],
    );
  }
}
