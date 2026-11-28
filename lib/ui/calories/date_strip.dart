import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/food_providers.dart';
import '../../domain/date_labels.dart';
import '../../domain/dates.dart';
import '../../domain/format.dart';
import '../../domain/week.dart';
import '../components/dot_grid.dart';
import '../theme/mf_theme.dart';

const _shortWeekdays = ['Pt', 'Sa', 'Ça', 'Pe', 'Cu', 'Ct', 'Pz'];

/// Kalori sekmesi üst tarih şeridi: 7 günlük mini gidişat çubukları, yatay hafta kaydırma,
/// "Takvim" ve bugün değilken "Bugün" düğmeleri.
class DateStrip extends ConsumerStatefulWidget {
  const DateStrip({
    super.key,
    required this.selectedDate,
    required this.today,
    required this.weekStartsOn,
    required this.target,
    required this.onSelectDate,
    this.onShowCalendar,
  });

  final LocalDate selectedDate;
  final LocalDate today;
  final WeekStartsOn weekStartsOn;
  final int? target;
  final ValueChanged<LocalDate> onSelectDate;
  final VoidCallback? onShowCalendar;

  @override
  ConsumerState<DateStrip> createState() => _DateStripState();
}

class _DateStripState extends ConsumerState<DateStrip> {
  late PageController _pageController;
  late LocalDate _currentWeekStart;

  int _weekOffsetFor(LocalDate date) {
    final start = weekStartOf(date, widget.weekStartsOn);
    final diff = diffDays(start, _currentWeekStart) ~/ 7;
    return diff < 0 ? 0 : diff;
  }

  @override
  void initState() {
    super.initState();
    _currentWeekStart = weekStartOf(widget.today, widget.weekStartsOn);
    _pageController = PageController(initialPage: _weekOffsetFor(widget.selectedDate));
  }

  @override
  void didUpdateWidget(DateStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextCurrentWeek = weekStartOf(widget.today, widget.weekStartsOn);
    final weekBasisChanged =
        nextCurrentWeek != _currentWeekStart || oldWidget.weekStartsOn != widget.weekStartsOn;
    _currentWeekStart = nextCurrentWeek;

    if (weekBasisChanged || oldWidget.selectedDate != widget.selectedDate) {
      final page = _weekOffsetFor(widget.selectedDate);
      if (_pageController.hasClients && _pageController.page?.round() != page) {
        if (MediaQuery.disableAnimationsOf(context)) {
          _pageController.jumpToPage(page);
        } else {
          _pageController.animateToPage(
            page,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          );
        }
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final isToday = widget.selectedDate == widget.today;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  formatTurkishDate(widget.selectedDate),
                  style: TextStyle(
                    color: t.textMuted,
                    fontSize: mono ? 13 : 14,
                    fontWeight: FontWeight.w500,
                    letterSpacing: mono ? 0.3 : 0,
                  ),
                ),
              ),
              if (!isToday)
                TextButton(
                  key: const Key('today-button'),
                  onPressed: () => widget.onSelectDate(widget.today),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: t.accent,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('Bugün', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              TextButton.icon(
                key: const Key('calendar-button'),
                onPressed: () => widget.onShowCalendar?.call(),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: t.text,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: const Text('Takvim', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          // Gün etiketi ve rakamı yazı boyutuyla büyür; şerit taşmasın diye yükseklik ona göre.
          height: _stripHeight(MediaQuery.textScalerOf(context)),
          child: PageView.builder(
            key: const Key('date-strip-pager'),
            controller: _pageController,
            reverse: true,
            itemBuilder: (context, index) {
              final weekStart = addDays(_currentWeekStart, -7 * index);
              return _WeekRow(
                weekStart: weekStart,
                selectedDate: widget.selectedDate,
                today: widget.today,
                weekStartsOn: widget.weekStartsOn,
                target: widget.target,
                onSelectDate: widget.onSelectDate,
              );
            },
          ),
        ),
      ],
    );
  }
}

class _WeekRow extends ConsumerWidget {
  const _WeekRow({
    required this.weekStart,
    required this.selectedDate,
    required this.today,
    required this.weekStartsOn,
    required this.target,
    required this.onSelectDate,
  });

  final LocalDate weekStart;
  final LocalDate selectedDate;
  final LocalDate today;
  final WeekStartsOn weekStartsOn;
  final int? target;
  final ValueChanged<LocalDate> onSelectDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final weekKcal = ref.watch(weekKcalProvider(weekStart)).value ?? const <LocalDate, double>{};
    final window = weekWindowForDate(weekStart, weekStartsOn);

    return Row(
      children: [
        for (final day in window.days)
          Expanded(
            child: _DayCell(
              key: Key('date-cell-$day'),
              day: day,
              kcal: weekKcal[day] ?? 0,
              target: target,
              isSelected: day == selectedDate,
              isToday: day == today,
              isFuture: day.compareTo(today) > 0,
              onTap: day.compareTo(today) > 0 ? null : () => onSelectDate(day),
            ),
          ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    super.key,
    required this.day,
    required this.kcal,
    required this.target,
    required this.isSelected,
    required this.isToday,
    required this.isFuture,
    required this.onTap,
  });

  final LocalDate day;
  final double kcal;
  final int? target;
  final bool isSelected;
  final bool isToday;
  final bool isFuture;
  final VoidCallback? onTap;

  double _barHeight() {
    if (isFuture || kcal <= 0) return 2;
    final t = target;
    if (t == null || t <= 0) return 14;
    final ratio = (kcal / t).clamp(0.0, 1.15);
    return (ratio / 1.15 * 30).clamp(3.0, 30.0);
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final hasEntries = !isFuture && kcal > 0;
    final validTarget = target != null && target! > 0 ? target! : null;
    final isOver = hasEntries && validTarget != null && kcal > validTarget;

    final Color barColor;
    if (isFuture) {
      barColor = t.textMuted.withValues(alpha: 0.25);
    } else if (isOver) {
      barColor = t.accent;
    } else if (isSelected) {
      barColor = t.text;
    } else if (hasEntries) {
      barColor = t.textMuted;
    } else {
      barColor = t.border;
    }

    final weekdayLabel = _shortWeekdays[isoWeekday(day) - 1];
    final dayNum = int.parse(day.substring(8, 10)).toString();
    final semanticLabel = isFuture
        ? '${formatTurkishDate(day)}, gelecek gün, seçilemez'
        : '${formatTurkishDate(day)}, ${formatInt(kcal)} kilokalori';

    return Semantics(
      button: !isFuture,
      enabled: !isFuture,
      selected: isSelected,
      label: semanticLabel,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Opacity(
            opacity: isFuture ? 0.42 : 1,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  weekdayLabel,
                  style: TextStyle(
                    color: isSelected ? t.text : t.textMuted,
                    fontSize: 10,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 30,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      key: Key('date-bar-$day'),
                      width: 5,
                      height: _barHeight(),
                      decoration: BoxDecoration(
                        color: barColor,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Container(
                  width: _dayCircle(MediaQuery.textScalerOf(context)),
                  height: _dayCircle(MediaQuery.textScalerOf(context)),
                  alignment: Alignment.center,
                  decoration: isSelected
                      ? BoxDecoration(color: t.accent, shape: BoxShape.circle)
                      : null,
                  child: Text(
                    dayNum,
                    style: TextStyle(
                      color: isSelected ? t.onAccent : (isToday ? t.text : t.textMuted),
                      fontSize: 12,
                      fontWeight: isSelected || isToday ? FontWeight.w700 : FontWeight.w500,
                    ),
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

/// Gün dairesi: en az 24, büyük yazıda rakamı kesmeyecek kadar.
double _dayCircle(TextScaler ts) => math.max(24, ts.scale(12) * 1.7);

/// Şerit yüksekliği: etiket + 4 + çubuk alanı 30 + 5 + gün dairesi + pay.
double _stripHeight(TextScaler ts) => ts.scale(10) * 1.4 + 4 + 30 + 5 + _dayCircle(ts) + 8;
