import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/active_workout_controller.dart';
import '../../app/profile_controller.dart';
import '../../app/today_provider.dart';
import '../../app/workout_providers.dart';
import '../../domain/active_workout.dart';
import '../../domain/calorie_ring.dart';
import '../../domain/dates.dart';
import '../../domain/turkish_text.dart';
import '../../domain/week.dart';
import '../../domain/workout_kcal.dart';
import '../components/dot_grid.dart';
import '../components/mf_card.dart';
import '../theme/mf_theme.dart';
import '../training/stale_workout.dart';

const _shortWeekdays = ['Pt', 'Sa', 'Ça', 'Pe', 'Cu', 'Ct', 'Pz'];

/// Bugün ekranı antrenman satırı: aktif antrenman özeti ya da haftanın 7 günü + son antrenman.
class TodayWorkoutRow extends ConsumerWidget {
  const TodayWorkoutRow({super.key});

  Future<void> _resumeActive(BuildContext context, WidgetRef ref, ActiveWorkout active) async {
    final outcome = await resolveStaleWorkout(context, ref, active);
    if (outcome == StaleOutcome.fresh && context.mounted) {
      GoRouter.maybeOf(context)?.go('/antrenman/odak');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final active = ref.watch(activeWorkoutControllerProvider).value;

    if (active != null) {
      final now = ref.read(clockProvider)();
      // Dakika tick'lerinde de yenilensin diye todayProvider izlenir.
      ref.watch(todayProvider);
      final minutes = elapsedSeconds(active.startedAt, now) ~/ 60;
      final exId = active.currentExerciseId;
      final exName = exId == null ? null : ref.watch(exerciseInfoProvider(exId)).value?.nameTr;
      final activeLine = exName == null
          ? 'Antrenman sürüyor · $minutes dk'
          : 'Antrenman sürüyor · $minutes dk · $exName';

      return _WorkoutCardShell(
        semanticLabel: '$activeLine, antrenmana dön',
        onTap: () => unawaited(_resumeActive(context, ref, active)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _WorkoutHeader(mono: mono, trailing: null),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.play_circle_filled_rounded, size: 20, color: t.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    activeLine,
                    style: TextStyle(color: t.text, fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final today = ref.watch(todayProvider);
    final weekStartsOn =
        ref.watch(profileProvider.select((p) => p.value?.weekStartsOn)) ?? WeekStartsOn.monday;
    final weeklyAsync = ref.watch(weeklyWorkoutsProvider);
    final lastAsync = ref.watch(lastWorkoutProvider);

    final loading =
        (weeklyAsync.isLoading && !weeklyAsync.hasValue) ||
        (lastAsync.isLoading && !lastAsync.hasValue);
    final hasError =
        !loading &&
        ((weeklyAsync.hasError && !weeklyAsync.hasValue) ||
            (lastAsync.hasError && !lastAsync.hasValue));

    final weekly = weeklyAsync.value ?? WeeklyWorkouts.empty;
    final last = lastAsync.value;
    final window = weekWindowForDate(today.date, weekStartsOn);

    void openTraining() => GoRouter.maybeOf(context)?.go('/antrenman');

    if (loading) {
      return _WorkoutCardShell(
        semanticLabel: 'Antrenman verileri yükleniyor, Antrenman sekmesini aç',
        onTap: openTraining,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _WorkoutHeader(mono: mono, trailing: null),
            const SizedBox(height: 12),
            Container(
              height: 44,
              decoration: BoxDecoration(
                color: t.surfaceMuted,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ],
        ),
      );
    }

    if (hasError) {
      return MfCard(
        key: const Key('today-workout'),
        padding: EdgeInsets.zero,
        child: Semantics(
          button: true,
          label: 'Antrenman sekmesini aç',
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(t.radius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: openTraining,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _WorkoutHeader(mono: mono, trailing: null),
                      const SizedBox(height: 8),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              'Antrenman verileri yüklenemedi.',
                              style: TextStyle(color: t.textMuted, fontSize: 14),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              ref.invalidate(weeklyWorkoutsProvider);
                              ref.invalidate(lastWorkoutProvider);
                            },
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              foregroundColor: t.text,
                            ),
                            child: const Text('Tekrar dene'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final bottomText = last == null
        ? 'Henüz antrenman yok. İlkini başlat.'
        : lastWorkoutLine(
            date: last.date,
            today: today.date,
            name: last.name,
            minutes: last.minutes,
            records: last.records,
          );

    return _WorkoutCardShell(
      semanticLabel:
          'Antrenman, Bu hafta ${weekly.sessionCount}, $bottomText, Antrenman sekmesini aç',
      onTap: openTraining,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WorkoutHeader(mono: mono, trailing: 'Bu hafta ${weekly.sessionCount}'),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final day in window.days)
                Expanded(
                  child: _WeekDayDot(
                    day: day,
                    trained: weekly.trainedDates.contains(day),
                    isToday: day == today.date,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            bottomText,
            style: TextStyle(
              color: last == null ? t.textMuted : t.text,
              fontSize: 14,
              fontWeight: last == null ? FontWeight.w400 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkoutCardShell extends StatelessWidget {
  const _WorkoutCardShell({required this.semanticLabel, required this.onTap, required this.child});

  final String semanticLabel;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return MfCard(
      key: const Key('today-workout'),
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
              child: Padding(padding: const EdgeInsets.all(16), child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkoutHeader extends StatelessWidget {
  const _WorkoutHeader({required this.mono, required this.trailing});

  final bool mono;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            mono ? turkishUpper('Antrenman') : 'Antrenman',
            style: TextStyle(
              color: t.textMuted,
              fontSize: mono ? 12 : 13,
              fontWeight: FontWeight.w600,
              letterSpacing: mono ? 1.6 : 0.2,
            ),
          ),
        ),
        if (trailing != null) ...[
          Text(
            trailing!,
            style: TextStyle(color: t.textMuted, fontSize: 13, fontWeight: FontWeight.w500),
          ),
          const SizedBox(width: 2),
        ],
        Icon(Icons.chevron_right_rounded, size: 20, color: t.textMuted),
      ],
    );
  }
}

class _WeekDayDot extends StatelessWidget {
  const _WeekDayDot({required this.day, required this.trained, required this.isToday});

  final LocalDate day;
  final bool trained;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final label = _shortWeekdays[isoWeekday(day) - 1];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: trained ? t.accent : Colors.transparent,
            border: trained
                ? null
                : Border.all(color: isToday ? t.accent : t.border, width: isToday ? 2.0 : 1.5),
          ),
          child: trained ? Icon(Icons.check_rounded, size: 16, color: t.onAccent) : null,
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: isToday ? t.text : t.textMuted,
            fontSize: 12,
            fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
      ],
    );
  }
}
