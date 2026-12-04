import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/task_providers.dart' show AutoProgress, TaskItem, autoKindForSlug;
import '../../domain/dates.dart';
import '../../domain/tasks.dart';
import '../components/dot_grid.dart';
import '../theme/mf_theme.dart';

const _weekdayShort = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];

/// Tekrar kuralının Türkçe kısa etiketi (`her gün`, `Pzt Çar Cum`, `bir kez`).
String formatRepeatRule(RepeatRule rule) => switch (rule) {
  Daily() => 'her gün',
  Once() => 'bir kez',
  Weekly(:final days) => () {
    final sorted = [...days]..sort();
    return [
      for (final d in sorted)
        if (d >= 1 && d <= 7) _weekdayShort[d - 1],
    ].join(' ');
  }(),
};

/// Görev satırı alt metni: `"09:00 · her gün"`, `"Pzt Çar Cum"`, `"bir kez"` + varsa `" · gecikti"`.
String formatTaskMeta(TaskDef def, {required bool overdue}) {
  final repeatLabel = formatRepeatRule(def.repeatRule);
  final minutes = parseLocalTime(def.time);
  final base = minutes != null ? '${formatMinutesAsTime(minutes)} · $repeatLabel' : repeatLabel;
  return overdue ? '$base · gecikti' : base;
}

/// Görevler sekmesindeki tek bir görev satırı: onay dairesi, başlık, otomatik ilerleme,
/// meta satırı ve son 7 gün şeridi.
class TaskRow extends StatelessWidget {
  const TaskRow({
    super.key,
    required this.item,
    required this.occurrence,
    required this.last7Days,
    required this.onTap,
    required this.onLongPress,
    this.autoProgress,
  });

  final TaskItem item;
  final TaskOccurrence occurrence;

  /// En eskiden bugüne 7 günlük durum (`null` = planlı değildi, `bool` = yapıldı mı).
  final List<bool?> last7Days;
  final AutoProgress? autoProgress;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final largeText = MediaQuery.textScalerOf(context).scale(16) / 16 > 1.3;
    final isAuto = autoKindForSlug(item.defaultSlug) != null;
    final completed = occurrence.completed;
    final meta = formatTaskMeta(item.def, overdue: occurrence.overdue);
    final doneInLast7 = last7Days.where((d) => d == true).length;
    final statusWord = completed ? 'tamamlandı' : 'tamamlanmadı';
    final autoSuffix = isAuto ? ', otomatik tamamlanır' : '';
    final semanticLabel =
        '${item.def.title}, $meta, son 7 günde $doneInLast7, $statusWord$autoSuffix';

    final titleWidget = Text(
      item.def.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: completed ? t.textMuted : t.text,
        fontSize: 16,
        fontWeight: FontWeight.w500,
        decoration: completed ? TextDecoration.lineThrough : null,
        decorationColor: t.textMuted,
      ),
    );

    final autoBadge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        mono ? 'OTOMATİK' : 'Otomatik',
        style: TextStyle(color: t.textMuted, fontSize: 12, fontWeight: FontWeight.w500),
      ),
    );

    final progress = autoProgress;
    final showProgressBar = progress != null && progress.target != null && progress.target! > 0;
    final ratio = showProgressBar
        ? ((progress.value ?? 0) / progress.target!).clamp(0.0, 1.0)
        : 0.0;

    final strip = ExcludeSemantics(
      child: _SevenDayStrip(days: last7Days, todayCompleted: completed),
    );

    return Semantics(
      button: true,
      checked: completed,
      label: semanticLabel,
      onTap: onTap,
      onLongPress: onLongPress,
      excludeSemantics: true,
      child: Material(
        color: t.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: t.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  _CompletionCircle(
                    completed: completed,
                    isAuto: isAuto,
                    reduceMotion: reduceMotion,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isAuto && largeText) ...[
                          titleWidget,
                          const SizedBox(height: 4),
                          Align(alignment: Alignment.centerLeft, child: autoBadge),
                        ] else if (isAuto)
                          Row(
                            children: [
                              Flexible(child: titleWidget),
                              const SizedBox(width: 8),
                              autoBadge,
                            ],
                          )
                        else
                          titleWidget,
                        if (showProgressBar) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(2),
                                  child: SizedBox(
                                    height: 4,
                                    child: Stack(
                                      children: [
                                        Positioned.fill(child: ColoredBox(color: t.surfaceMuted)),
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
                              ),
                              if (progress.label != null) ...[
                                const SizedBox(width: 8),
                                Text(
                                  progress.label!,
                                  style: TextStyle(color: t.textMuted, fontSize: 12),
                                ),
                              ],
                            ],
                          ),
                        ],
                        const SizedBox(height: 6),
                        if (largeText) ...[
                          Text(meta, style: TextStyle(color: t.textMuted, fontSize: 12)),
                          const SizedBox(height: 6),
                          strip,
                        ] else
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  meta,
                                  style: TextStyle(color: t.textMuted, fontSize: 12),
                                ),
                              ),
                              const SizedBox(width: 8),
                              strip,
                            ],
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompletionCircle extends StatelessWidget {
  const _CompletionCircle({
    required this.completed,
    required this.isAuto,
    required this.reduceMotion,
  });

  final bool completed;
  final bool isAuto;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    const size = 26.0;
    final duration = reduceMotion ? Duration.zero : const Duration(milliseconds: 150);

    if (completed) {
      return AnimatedContainer(
        duration: duration,
        width: size,
        height: size,
        decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
        child: Icon(Icons.check_rounded, size: 16, color: t.onAccent),
      );
    }

    if (isAuto) {
      return CustomPaint(
        size: const Size(size, size),
        painter: _DashedCirclePainter(color: t.textMuted, strokeWidth: 2),
      );
    }

    return AnimatedContainer(
      duration: duration,
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: t.textMuted, width: 2),
      ),
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  const _DashedCirclePainter({required this.color, this.strokeWidth = 2});

  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final deflated = (Offset.zero & size).deflate(strokeWidth / 2);
    const segments = 8;
    const sweep = (2 * math.pi) / segments;
    const dash = sweep * 0.52;
    for (var i = 0; i < segments; i++) {
      canvas.drawArc(deflated, i * sweep, dash, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedCirclePainter old) =>
      old.color != color || old.strokeWidth != strokeWidth;
}

class _SevenDayStrip extends StatelessWidget {
  const _SevenDayStrip({required this.days, required this.todayCompleted});

  final List<bool?> days;
  final bool todayCompleted;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final count = days.length;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) const SizedBox(width: 3),
          _daySquare(t, days[i], isToday: i == count - 1),
        ],
      ],
    );
  }

  Widget _daySquare(MfTheme t, bool? done, {required bool isToday}) {
    if (isToday) {
      return Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: todayCompleted ? t.accent : null,
          border: todayCompleted ? null : Border.all(color: t.accent, width: 1.5),
          borderRadius: BorderRadius.circular(2),
        ),
      );
    }

    final Color color;
    if (done == true) {
      color = t.text;
    } else if (done == false) {
      color = t.border;
    } else {
      color = t.surfaceMuted;
    }

    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
    );
  }
}
