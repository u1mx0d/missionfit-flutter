import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tip_providers.dart';
import '../../app/workout_providers.dart';
import '../../domain/nutrition.dart';
import '../../domain/today_tip.dart';
import '../../domain/turkish_text.dart';
import '../components/dot_grid.dart';
import '../components/mf_card.dart';
import '../theme/mf_theme.dart';
import '../training/start_workout_screen.dart' show startOrResume;

/// Bugün ekranında kalori bloğunun altında gösterilen günlük akıllı öneri kartı.
/// Öneri `null` iken yer kaplamaz.
class TodayTipCard extends ConsumerStatefulWidget {
  const TodayTipCard({super.key, required this.onAddMeal});

  final ValueChanged<Meal> onAddMeal;

  @override
  ConsumerState<TodayTipCard> createState() => _TodayTipCardState();
}

class _TodayTipCardState extends ConsumerState<TodayTipCard> {
  bool _busy = false;

  Future<void> _handleAction(TodayTip tip) async {
    switch (tip.action) {
      case TipNone():
        return;
      case TipAddFood(:final meal):
        widget.onAddMeal(meal);
        return;
      case TipOpenTraining():
        GoRouter.maybeOf(context)?.go('/antrenman');
        return;
      case TipStartWorkout(:final slugs):
        if (_busy) return;
        setState(() => _busy = true);
        try {
          final Map<String, String> bySlug;
          try {
            bySlug = await ref.read(workoutQueriesProvider).exerciseIdsBySlugs(slugs);
          } catch (e) {
            debugPrint('Öneri hareketleri yüklenemedi: $e');
            if (!mounted) return;
            ScaffoldMessenger.maybeOf(
              context,
            )?.showSnackBar(const SnackBar(content: Text('Antrenman başlatılamadı. Tekrar dene.')));
            return;
          }
          if (!mounted) return;
          final ids = [
            for (final s in slugs)
              if (bySlug[s] != null) bySlug[s]!,
          ];
          if (ids.isEmpty) {
            GoRouter.maybeOf(context)?.go('/antrenman');
            return;
          }
          await startOrResume(
            context,
            ref,
            () => ref.read(planForExercisesProvider)(ids),
            name: tip.title,
          );
        } finally {
          if (mounted) setState(() => _busy = false);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tip = ref.watch(todayTipProvider);
    if (tip == null) return const SizedBox.shrink();

    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final hasAction = tip.actionLabel != null && tip.action is! TipNone;

    return MfCard(
      key: const Key('today-tip-card'),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: '${tip.title}. ${tip.body}',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  mono ? turkishUpper('Bugün için') : 'Bugün için',
                  style: TextStyle(
                    color: t.textMuted,
                    fontSize: mono ? 12 : 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: mono ? 1.6 : 0.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tip.title,
                  style: TextStyle(
                    color: t.text,
                    fontFamily: t.displayFont,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  tip.body,
                  style: TextStyle(color: t.text.withValues(alpha: 0.8), fontSize: 15, height: 1.4),
                ),
              ],
            ),
          ),
          if (hasAction) ...[
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                key: const Key('today-tip-action'),
                onPressed: _busy ? null : () => unawaited(_handleAction(tip)),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  shape: const StadiumBorder(),
                  side: BorderSide(color: t.border),
                  foregroundColor: t.text,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                child: Text(tip.actionLabel!),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
