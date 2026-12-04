import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/food_providers.dart';
import '../../app/profile_controller.dart';
import '../../app/task_providers.dart';
import '../../app/today_provider.dart';
import '../../app/workout_providers.dart';
import '../../domain/date_labels.dart';
import '../../domain/dates.dart';
import '../../domain/greeting.dart';
import '../../domain/macro_targets.dart';
import '../../domain/nutrition.dart';
import '../../domain/tasks.dart';
import '../../domain/turkish_text.dart';
import '../calories/calorie_summary.dart';
import '../components/dot_grid.dart';
import '../components/mf_card.dart';
import '../theme/mf_theme.dart';

/// Bugün sekmesi: selamlama, tarih, Kalori özet kartı ve Görevler ilerleme satırı.
class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final profile = ref.watch(profileProvider).value;
    final year = int.parse(today.date.substring(0, 4));
    final target = effectiveCalorieTarget(profile, year);
    final macroTargets = ref.watch(macroTargetsProvider);
    final foodsAsync = ref.watch(dayFoodsProvider(today.date));
    final foods = foodsAsync.value ?? const <LoggedFood>[];
    final entries = [
      for (final f in foods)
        NutritionEntry(meal: f.meal, kcal: f.kcal, protein: f.protein, carb: f.carb, fat: f.fat),
    ];
    final summary = dailyNutritionSummary(entries, target);
    final burnedKcal = ref.watch(burnedKcalProvider(today.date)).value ?? 0.0;
    final tasksAsync = ref.watch(tasksProvider);
    final completionsAsync = ref.watch(taskCompletionsProvider);
    final tasksLoading =
        (tasksAsync.isLoading && !tasksAsync.hasValue) ||
        (completionsAsync.isLoading && !completionsAsync.hasValue);
    final tasksHasError =
        !tasksLoading &&
        ((tasksAsync.hasError && !tasksAsync.hasValue) ||
            (completionsAsync.hasError && !completionsAsync.hasValue));
    final tasks = tasksAsync.value ?? const <TaskItem>[];
    final completions = completionsAsync.value ?? const <TaskCompletion>[];
    final todayTasks = tasksForDate(
      [for (final item in tasks) item.def],
      completions,
      today.date,
      (today: today.date, minutes: today.minutes),
    );
    final scheduledTasks = todayTasks.length;
    final doneTasks = todayTasks.where((o) => o.completed).length;
    final t = mf(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              children: [
                Text(
                  greetingFor(today.minutes),
                  style: Theme.of(context).textTheme.headlineMedium
                      ?.copyWith(fontFamily: t.displayFont, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  formatTurkishDate(today.date),
                  style: TextStyle(color: t.textMuted, fontSize: 16),
                ),
                const SizedBox(height: 20),
                _TodayCalorieCard(
                  todayDate: today.date,
                  foodsAsync: foodsAsync,
                  summary: summary,
                  macroTargets: macroTargets,
                  burnedKcal: burnedKcal,
                  hasEntries: foods.isNotEmpty,
                  onTap: () {
                    ref.read(selectedFoodDateProvider.notifier).select(today.date);
                    GoRouter.maybeOf(context)?.go('/kalori');
                  },
                  onRetry: () => ref.invalidate(dayFoodsProvider(today.date)),
                  onSetTarget: () => GoRouter.maybeOf(context)?.push('/profil/vucut'),
                ),
                const SizedBox(height: 12),
                _TodayTasksRow(
                  loading: tasksLoading,
                  hasError: tasksHasError,
                  done: doneTasks,
                  scheduled: scheduledTasks,
                  onTap: () => GoRouter.maybeOf(context)?.go('/gorevler'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TodayCalorieCard extends StatelessWidget {
  const _TodayCalorieCard({
    required this.todayDate,
    required this.foodsAsync,
    required this.summary,
    required this.macroTargets,
    required this.burnedKcal,
    required this.hasEntries,
    required this.onTap,
    required this.onRetry,
    required this.onSetTarget,
  });

  final LocalDate todayDate;
  final AsyncValue<List<LoggedFood>> foodsAsync;
  final DailyNutritionSummary summary;
  final MacroTargets macroTargets;
  final double burnedKcal;
  final bool hasEntries;
  final VoidCallback onTap;
  final VoidCallback onRetry;
  final VoidCallback onSetTarget;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final header = Row(
      children: [
        Expanded(
          child: Text(
            mono ? turkishUpper('Kalori') : 'Kalori',
            style: TextStyle(
              color: t.textMuted,
              fontSize: mono ? 12 : 13,
              fontWeight: FontWeight.w600,
              letterSpacing: mono ? 1.6 : 0.2,
            ),
          ),
        ),
        Icon(Icons.chevron_right_rounded, size: 20, color: t.textMuted),
      ],
    );

    final Widget content;
    if (foodsAsync.isLoading && !foodsAsync.hasValue) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(child: CircularProgressIndicator()),
          ),
        ],
      );
    } else if (foodsAsync.hasError && !foodsAsync.hasValue) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  'Günlük kalori verileri yüklenemedi.',
                  style: TextStyle(color: t.textMuted, fontSize: 14),
                ),
              ),
              TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: t.text,
                ),
                child: const Text('Tekrar dene'),
              ),
            ],
          ),
        ],
      );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 10),
          CalorieSummary(
            selectedDate: todayDate,
            today: todayDate,
            summary: summary,
            macroTargets: macroTargets,
            burnedKcal: burnedKcal,
            hasEntries: hasEntries,
            showMacros: false,
            onSetTarget: onSetTarget,
          ),
        ],
      );
    }

    return MfCard(
      key: const Key('today-calorie-card'),
      padding: EdgeInsets.zero,
      child: Semantics(
        button: true,
        label: 'Kalori sekmesini aç',
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(t.radius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const Key('today-calorie-card-tap'),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(padding: const EdgeInsets.all(16), child: content),
            ),
          ),
        ),
      ),
    );
  }
}

class _TodayTasksRow extends StatelessWidget {
  const _TodayTasksRow({
    required this.loading,
    required this.hasError,
    required this.done,
    required this.scheduled,
    required this.onTap,
  });

  final bool loading;
  final bool hasError;
  final int done;
  final int scheduled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final allDone = !loading && !hasError && scheduled > 0 && done == scheduled;
    final String semanticLabel;
    if (loading || hasError) {
      semanticLabel = 'Görevler sekmesini aç';
    } else if (scheduled > 0) {
      semanticLabel = 'Görevler $done/$scheduled, Görevler sekmesini aç';
    } else {
      semanticLabel = 'Görevler, görev ekle, Görevler sekmesini aç';
    }

    final Widget body;
    if (loading || hasError) {
      body = Text(
        'Görevler',
        style: TextStyle(color: t.text, fontSize: 15, fontWeight: FontWeight.w600),
      );
    } else if (scheduled > 0) {
      body = Text(
        'Görevler $done/$scheduled',
        style: TextStyle(color: t.text, fontSize: 15, fontWeight: FontWeight.w600),
      );
    } else {
      body = Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 2,
        children: [
          Text(
            'Görevler',
            style: TextStyle(color: t.text, fontSize: 15, fontWeight: FontWeight.w600),
          ),
          Text(
            'Görev ekle',
            style: TextStyle(color: t.accent, fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ],
      );
    }

    return MfCard(
      key: const Key('today-tasks'),
      padding: EdgeInsets.zero,
      child: Semantics(
        button: true,
        label: semanticLabel,
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(t.radius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Icon(
                      allDone ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded,
                      size: 20,
                      color: allDone ? t.accent : t.textMuted,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: body),
                    const SizedBox(width: 8),
                    Icon(Icons.chevron_right_rounded, size: 20, color: t.textMuted),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
