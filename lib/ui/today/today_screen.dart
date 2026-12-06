import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/food_providers.dart';
import '../../app/profile_controller.dart';
import '../../app/tip_providers.dart';
import '../../app/today_provider.dart';
import '../../domain/date_labels.dart';
import '../../domain/greeting.dart';
import '../../domain/nutrition.dart';
import '../calories/add_food_sheet.dart';
import '../components/dot_grid.dart';
import 'gidisat_header.dart';
import 'today_calorie_block.dart';
import 'today_goal_card.dart';
import 'today_rank_badge.dart';
import 'today_rank_card.dart';
import 'today_tasks_row.dart';
import 'today_tip_card.dart';
import 'today_weight_card.dart';
import 'today_workout_row.dart';

/// Bugün sekmesi: selamlama, tarih, kalori bloğu, antrenman ve görev özet satırları.
class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  Future<void> _openAddMeal(BuildContext context, WidgetRef ref, Meal meal) async {
    final todayDate = ref.read(todayProvider).date;
    ref.read(selectedFoodDateProvider.notifier).select(todayDate);
    final session = await showAddFoodSheet(context, meal: meal);
    if (!context.mounted || session.added.isEmpty) return;
    final repo = ref.read(foodRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final bottomGap = MediaQuery.paddingOf(context).bottom + 12;
    final n = session.added.length;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${mealDative[session.meal]} $n yemek eklendi.'),
          duration: const Duration(seconds: 5),
          persist: false,
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(16, 0, 16, bottomGap),
          action: SnackBarAction(
            label: 'Geri al',
            onPressed: () => unawaited(
              _undoAdded(repo, session.added).then((_) {
                if (context.mounted) ref.invalidate(recentFoodsProvider);
              }),
            ),
          ),
        ),
      );
  }

  Future<void> _undoAdded(FoodRepository repo, List<LoggedFood> added) async {
    for (final entry in added) {
      try {
        await repo.delete(entry.id);
      } catch (_) {
        // Zaten silinmiş kayıtların hatası diğer silmeleri durdurmaz.
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final displayName = ref.watch(profileProvider.select((p) => p.value?.displayName))?.trim();
    final greetingBase = greetingFor(today.minutes);
    final greeting = displayName != null && displayName.isNotEmpty
        ? '$greetingBase, $displayName'
        : greetingBase;
    final t = mf(context);
    final hasTip = ref.watch(todayTipProvider.select((tip) => tip != null));

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          greeting,
                          style: TextStyle(
                            color: t.text,
                            fontFamily: t.displayFont,
                            fontSize: 27,
                            fontWeight: FontWeight.w700,
                            height: 1.15,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const TodayRankBadge(),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  formatTurkishDate(today.date),
                  style: TextStyle(color: t.textMuted, fontSize: 15),
                ),
                const SizedBox(height: 18),
                TodayCalorieBlock(
                  onOpenCalories: () {
                    ref.read(selectedFoodDateProvider.notifier).select(today.date);
                    GoRouter.maybeOf(context)?.go('/kalori');
                  },
                  onAddMeal: (meal) => unawaited(_openAddMeal(context, ref, meal)),
                  onSetTarget: () => GoRouter.maybeOf(context)?.push('/profil/vucut'),
                ),
                if (hasTip) ...[
                  const SizedBox(height: 12),
                  TodayTipCard(onAddMeal: (meal) => unawaited(_openAddMeal(context, ref, meal))),
                ],
                const SizedBox(height: 14),
                const TodayWorkoutRow(),
                const SizedBox(height: 14),
                const TodayTasksRow(),
                const SizedBox(height: 18),
                const GidisatHeader(),
                const SizedBox(height: 12),
                const TodayRankCard(),
                const SizedBox(height: 12),
                const TodayWeightCard(),
                const SizedBox(height: 12),
                const TodayGoalCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
