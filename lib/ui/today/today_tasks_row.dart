import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/task_providers.dart';
import '../../app/today_provider.dart';
import '../../domain/dates.dart';
import '../../domain/tasks.dart';
import '../../domain/turkish_text.dart';
import '../components/dot_grid.dart';
import '../components/mf_card.dart';
import '../theme/mf_theme.dart';

/// Bugün ekranı görevler satırı: "x / y", ince ilerleme çubuğu ve sıradaki görev.
class TodayTasksRow extends ConsumerWidget {
  const TodayTasksRow({super.key});

  String _subtitle(List<TaskOccurrence> todayTasks, int nowMinutes, int done, int scheduled) {
    final upcoming = nextUp(todayTasks, nowMinutes);
    if (upcoming != null) {
      return 'Sıradaki: ${formatMinutesAsTime(upcoming.minutes!)} · ${upcoming.title}';
    }
    if (done == scheduled) return 'Bugünkü görevler tamam';
    for (final occ in todayTasks) {
      if (occ.completed) continue;
      if (occ.minutes != null) {
        return 'Sıradaki: ${formatMinutesAsTime(occ.minutes!)} · ${occ.title}';
      }
      return 'Sıradaki: ${occ.title}';
    }
    return 'Bugünkü görevler tamam';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final today = ref.watch(todayProvider);
    final tasksAsync = ref.watch(tasksProvider);
    final completionsAsync = ref.watch(taskCompletionsProvider);

    final loading =
        (tasksAsync.isLoading && !tasksAsync.hasValue) ||
        (completionsAsync.isLoading && !completionsAsync.hasValue);
    final hasError =
        !loading &&
        ((tasksAsync.hasError && !tasksAsync.hasValue) ||
            (completionsAsync.hasError && !completionsAsync.hasValue));

    void openTasks() => GoRouter.maybeOf(context)?.go('/gorevler');

    if (loading) {
      return _TasksCardShell(
        semanticLabel: 'Görevler yükleniyor, Görevler sekmesini aç',
        onTap: openTasks,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TasksHeader(mono: mono, trailing: null),
            const SizedBox(height: 10),
            Container(
              height: 22,
              decoration: BoxDecoration(
                color: t.surfaceMuted,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ],
        ),
      );
    }

    if (hasError) {
      return MfCard(
        key: const Key('today-tasks'),
        padding: EdgeInsets.zero,
        child: Semantics(
          button: true,
          label: 'Görevler sekmesini aç',
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(t.radius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: openTasks,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _TasksHeader(mono: mono, trailing: null),
                      const SizedBox(height: 8),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              'Görevler yüklenemedi.',
                              style: TextStyle(color: t.textMuted, fontSize: 14),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              ref.invalidate(tasksProvider);
                              ref.invalidate(taskCompletionsProvider);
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

    final tasks = tasksAsync.value ?? const <TaskItem>[];
    final completions = completionsAsync.value ?? const <TaskCompletion>[];
    final todayTasks = tasksForDate(
      [for (final item in tasks) item.def],
      completions,
      today.date,
      (today: today.date, minutes: today.minutes),
    );
    final scheduled = todayTasks.length;
    final done = todayTasks.where((o) => o.completed).length;

    if (scheduled == 0) {
      return _TasksCardShell(
        semanticLabel: 'Görevler, görev ekle, Görevler sekmesini aç',
        onTap: openTasks,
        child: Row(
          children: [
            Expanded(
              child: Wrap(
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
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, size: 20, color: t.textMuted),
          ],
        ),
      );
    }

    final ratio = (done / scheduled).clamp(0.0, 1.0);
    final subtitle = _subtitle(todayTasks, today.minutes, done, scheduled);
    final allDone = done == scheduled;

    return _TasksCardShell(
      semanticLabel: 'Görevler $done / $scheduled, $subtitle, Görevler sekmesini aç',
      onTap: openTasks,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TasksHeader(mono: mono, trailing: '$done / $scheduled'),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(2.5),
            child: SizedBox(
              height: 5,
              child: Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: t.border)),
                  Positioned.fill(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: ratio,
                        heightFactor: 1,
                        child: ColoredBox(color: t.accent),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            subtitle,
            style: TextStyle(
              color: allDone ? t.accent : t.textMuted,
              fontSize: 14,
              fontWeight: allDone ? FontWeight.w500 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _TasksCardShell extends StatelessWidget {
  const _TasksCardShell({required this.semanticLabel, required this.onTap, required this.child});

  final String semanticLabel;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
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
              child: Padding(padding: const EdgeInsets.all(16), child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _TasksHeader extends StatelessWidget {
  const _TasksHeader({required this.mono, required this.trailing});

  final bool mono;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            mono ? turkishUpper('Görevler') : 'Görevler',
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
            style: TextStyle(color: t.text, fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 2),
        ],
        Icon(Icons.chevron_right_rounded, size: 20, color: t.textMuted),
      ],
    );
  }
}
