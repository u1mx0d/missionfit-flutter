import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/food_providers.dart';
import '../../app/profile_controller.dart';
import '../../app/today_provider.dart';
import '../../app/workout_providers.dart';
import '../../domain/nutrition.dart';
import '../../domain/week.dart';
import '../components/dot_grid.dart';
import 'add_food_sheet.dart';
import 'calendar_sheet.dart';
import 'calorie_summary.dart';
import 'date_strip.dart';
import 'food_amount_screen.dart';
import 'manual_food_screen.dart';
import 'meal_flow.dart';

/// Kalori sekmesi ana ekranı: tarih şeridi, konuşan cümle, üç sütun özet,
/// makro satırı ve akış grafiği / öğün blokları.
class CaloriesScreen extends ConsumerStatefulWidget {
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
  ConsumerState<CaloriesScreen> createState() => _CaloriesScreenState();
}

class _CaloriesScreenState extends ConsumerState<CaloriesScreen> {
  final ScrollController _scrollController = ScrollController();
  Meal? _selectedMeal;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<FoodAmountResult?> _pushAmount(BuildContext context, FoodAmountArgs args) {
    final router = GoRouter.maybeOf(context);
    if (router != null) return router.push<FoodAmountResult>('/kalori/miktar', extra: args);
    return Navigator.of(context).push<FoodAmountResult>(
      MaterialPageRoute<FoodAmountResult>(builder: (_) => FoodAmountScreen(args: args)),
    );
  }

  Future<void> _pushManual(BuildContext context, ManualFoodArgs args) async {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      await router.push<void>('/kalori/elle', extra: args);
    } else {
      await Navigator.of(context)
          .push<void>(MaterialPageRoute<void>(builder: (_) => ManualFoodScreen(args: args)));
    }
  }

  Future<void> _openAdd(BuildContext context, Meal meal) async {
    final action = await showAddFoodSheet(context, meal: meal);
    if (action == null || !context.mounted) return;
    switch (action) {
      case AddFoodLogged():
        return;
      case AddFoodOpenAmount(
        :final item,
        :final amount,
        :final unit,
        :final meal,
        :final date,
        :final loggedAt,
      ):
        await _pushAmount(
          context,
          FoodAmountArgs.add(
            item: item,
            meal: meal,
            date: date,
            loggedAt: loggedAt,
            initialAmount: amount,
            initialUnit: unit,
          ),
        );
      case AddFoodOpenManual(
        :final meal,
        :final date,
        :final loggedAt,
        :final initialName,
        :final initialGrams,
        :final initialKcal,
      ):
        await _pushManual(
          context,
          ManualFoodArgs(
            meal: meal,
            date: date,
            loggedAt: loggedAt,
            initialName: initialName,
            initialGrams: initialGrams,
            initialKcal: initialKcal,
          ),
        );
    }
  }

  Future<void> _openEdit(BuildContext context, LoggedFood entry) async {
    final result = await _pushAmount(context, FoodAmountArgs.edit(entry: entry));
    if (!context.mounted || result is! FoodAmountDeleted) return;
    final deleted = result.entry;
    final repo = ref.read(foodRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final bottomGap = MediaQuery.paddingOf(context).bottom + 12;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${deleted.name} silindi.'),
          duration: const Duration(seconds: 5),
          persist: false,
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(16, 0, 16, bottomGap),
          action: SnackBarAction(
            label: 'Geri al',
            onPressed: () => unawaited(
              repo.restore(deleted).then(
                (_) {
                  if (context.mounted) ref.invalidate(recentFoodsProvider);
                },
                onError: (_) => messenger.showSnackBar(
                  const SnackBar(content: Text('İşlem yapılamadı. Tekrar dene.')),
                ),
              ),
            ),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(selectedFoodDateProvider, (prev, next) {
      if (prev != next && _selectedMeal != null) setState(() => _selectedMeal = null);
    });

    final today = ref.watch(todayProvider);
    final selectedDate = ref.watch(selectedFoodDateProvider);
    final profile = ref.watch(profileProvider).value;
    final weekStartsOn = profile?.weekStartsOn ?? WeekStartsOn.monday;
    final timeZone = profile?.timezone ?? defaultTimeZone;
    final year = int.parse(today.date.substring(0, 4));
    final target = effectiveCalorieTarget(profile, year);
    final macroTargets = ref.watch(macroTargetsProvider);
    final foodsAsync = ref.watch(dayFoodsProvider(selectedDate));

    final foods = foodsAsync.value ?? const <LoggedFood>[];
    final entries = [
      for (final f in foods)
        NutritionEntry(meal: f.meal, kcal: f.kcal, protein: f.protein, carb: f.carb, fat: f.fat),
    ];
    final summary = dailyNutritionSummary(entries, target);
    final burnedKcal = ref.watch(burnedKcalProvider(selectedDate)).value ?? 0.0;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(10, 12, 10, 24),
              children: [
                DateStrip(
                  selectedDate: selectedDate,
                  today: today.date,
                  weekStartsOn: weekStartsOn,
                  target: target,
                  onSelectDate: (d) => ref.read(selectedFoodDateProvider.notifier).select(d),
                  onShowCalendar:
                      widget.showCalendar ?? () => unawaited(showCalendarSheet(context)),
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
                          showSentence: false,
                          onSetTarget: () {
                            if (widget.onSetTarget != null) {
                              widget.onSetTarget!();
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
                          isToday: selectedDate == today.date,
                          selectedMeal: _selectedMeal,
                          onSelectMeal: (meal) => setState(() {
                            _selectedMeal = _selectedMeal == meal ? null : meal;
                          }),
                          onAddMeal: (meal) => widget.onAdd != null
                              ? widget.onAdd!(meal)
                              : unawaited(_openAdd(context, meal)),
                          onEditEntry: (entry) => widget.onEditEntry != null
                              ? widget.onEditEntry!(entry)
                              : unawaited(_openEdit(context, entry)),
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
