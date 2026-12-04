import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/food_providers.dart';
import '../../app/profile_controller.dart';
import '../../app/today_provider.dart';
import '../../domain/date_labels.dart';
import '../../domain/dates.dart';
import '../../domain/week.dart';
import '../components/dot_grid.dart';
import '../theme/mf_theme.dart';

const _monthNames = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];

const _shortWeekdays = ['Pt', 'Sa', 'Ça', 'Pe', 'Cu', 'Ct', 'Pz'];

LocalDate _monthStartOf(LocalDate date) => '${date.substring(0, 7)}-01';

LocalDate _shiftMonth(LocalDate monthStart, int delta) {
  final year = int.parse(monthStart.substring(0, 4));
  final month = int.parse(monthStart.substring(5, 7));
  final total = year * 12 + (month - 1) + delta;
  return formatLocalDate(total ~/ 12, total % 12 + 1, 1);
}

/// Alttan açılan aylık takvim penceresi: geçmiş bir günü seçer (`selectedFoodDateProvider`).
Future<LocalDate?> showCalendarSheet(BuildContext context) {
  return showModalBottomSheet<LocalDate>(
    context: context,
    // Kök navigatörde: kabuğun yüzen alt barı pencereyi örtmesin.
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: mf(context).surface,
    builder: (_) => const CalendarSheet(),
  );
}

/// Aylık takvim görünümü: ay değiştirme, hafta başlangıcı, kayıtlı gün noktaları ve tarih seçimi.
class CalendarSheet extends ConsumerStatefulWidget {
  const CalendarSheet({super.key});

  @override
  ConsumerState<CalendarSheet> createState() => _CalendarSheetState();
}

class _CalendarSheetState extends ConsumerState<CalendarSheet> {
  late LocalDate _displayedMonth;

  @override
  void initState() {
    super.initState();
    final today = ref.read(todayProvider).date;
    final selected = ref.read(selectedFoodDateProvider);
    final initial = selected.compareTo(today) > 0 ? today : selected;
    _displayedMonth = _monthStartOf(initial);
  }

  void _selectDay(LocalDate day) {
    ref.read(selectedFoodDateProvider.notifier).select(day);
    Navigator.of(context).pop(day);
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final today = ref.watch(todayProvider).date;
    final selectedDate = ref.watch(selectedFoodDateProvider);
    final weekStartsOn = ref.watch(profileProvider).value?.weekStartsOn ?? WeekStartsOn.monday;
    final currentMonth = _monthStartOf(today);
    final canGoNext = _displayedMonth.compareTo(currentMonth) < 0;
    final monthKcal =
        ref.watch(monthKcalProvider(_displayedMonth)).value ?? const <LocalDate, double>{};

    final year = int.parse(_displayedMonth.substring(0, 4));
    final month = int.parse(_displayedMonth.substring(5, 7));
    final daysInMonth = DateTime.utc(year, month + 1, 0).day;
    final firstIso = isoWeekday(_displayedMonth);
    final startIso = weekStartsOn == WeekStartsOn.monday ? 1 : 7;
    final leadingEmpty = (firstIso - startIso + 7) % 7;
    final rowCount = (leadingEmpty + daysInMonth + 6) ~/ 7;
    final weekdays = weekStartsOn == WeekStartsOn.sunday
        ? [_shortWeekdays.last, ..._shortWeekdays.take(6)]
        : _shortWeekdays;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    IconButton(
                      key: const Key('calendar-prev-month'),
                      onPressed: () =>
                          setState(() => _displayedMonth = _shiftMonth(_displayedMonth, -1)),
                      tooltip: 'Önceki ay',
                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                      icon: Icon(Icons.chevron_left, color: t.text),
                    ),
                    Expanded(
                      child: Text(
                        '${_monthNames[month - 1]} $year',
                        key: const Key('calendar-month-title'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: t.text,
                          fontFamily: t.displayFont,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('calendar-next-month'),
                      onPressed: canGoNext
                          ? () => setState(() => _displayedMonth = _shiftMonth(_displayedMonth, 1))
                          : null,
                      tooltip: 'Sonraki ay',
                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                      icon: Icon(
                        Icons.chevron_right,
                        color: canGoNext ? t.text : t.textMuted.withValues(alpha: 0.35),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var i = 0; i < weekdays.length; i++)
                    Expanded(
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            weekdays[i],
                            key: Key('calendar-weekday-$i'),
                            style: TextStyle(
                              color: t.textMuted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              for (var r = 0; r < rowCount; r++)
                Row(
                  children: [
                    for (var c = 0; c < 7; c++)
                      _buildGridCell(
                        cellIndex: r * 7 + c,
                        leadingEmpty: leadingEmpty,
                        daysInMonth: daysInMonth,
                        year: year,
                        month: month,
                        today: today,
                        selectedDate: selectedDate,
                        monthKcal: monthKcal,
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGridCell({
    required int cellIndex,
    required int leadingEmpty,
    required int daysInMonth,
    required int year,
    required int month,
    required LocalDate today,
    required LocalDate selectedDate,
    required Map<LocalDate, double> monthKcal,
  }) {
    final dayNumber = cellIndex - leadingEmpty + 1;
    if (dayNumber < 1 || dayNumber > daysInMonth) {
      return const Expanded(child: SizedBox(height: 48));
    }
    final day = formatLocalDate(year, month, dayNumber);
    final isFuture = day.compareTo(today) > 0;
    final hasEntries = !isFuture && (monthKcal[day] ?? 0) > 0;
    return Expanded(
      child: _CalendarDayCell(
        day: day,
        dayNumber: dayNumber,
        isSelected: day == selectedDate,
        isToday: day == today,
        isFuture: isFuture,
        hasEntries: hasEntries,
        onTap: isFuture ? null : () => _selectDay(day),
      ),
    );
  }
}

class _CalendarDayCell extends StatelessWidget {
  const _CalendarDayCell({
    required this.day,
    required this.dayNumber,
    required this.isSelected,
    required this.isToday,
    required this.isFuture,
    required this.hasEntries,
    required this.onTap,
  });

  final LocalDate day;
  final int dayNumber;
  final bool isSelected;
  final bool isToday;
  final bool isFuture;
  final bool hasEntries;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final ts = MediaQuery.textScalerOf(context);
    final circleSize = math.max(32.0, ts.scale(14) * 1.5);
    final cellHeight = math.max(48.0, circleSize + 14);

    final Color textColor;
    if (isSelected) {
      textColor = t.onAccent;
    } else if (isFuture) {
      textColor = t.textMuted;
    } else {
      textColor = t.text;
    }

    final semanticLabel = isFuture
        ? '${formatTurkishDate(day)}, gelecek gün, seçilemez'
        : hasEntries
        ? '${formatTurkishDate(day)}, kayıt var'
        : formatTurkishDate(day);

    return Semantics(
      button: !isFuture,
      enabled: !isFuture,
      selected: isSelected,
      label: semanticLabel,
      excludeSemantics: true,
      child: InkWell(
        key: Key('calendar-day-$day'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: 48, minHeight: cellHeight),
          child: Opacity(
            opacity: isFuture ? 0.42 : 1,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  key: Key('calendar-circle-$day'),
                  width: circleSize,
                  height: circleSize,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isSelected ? t.accent : null,
                    border: isToday && !isSelected ? Border.all(color: t.accent, width: 1.5) : null,
                    shape: BoxShape.circle,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$dayNumber',
                      style: TextStyle(
                        color: textColor,
                        fontFamily: t.numberFont,
                        fontSize: 14,
                        fontWeight: isSelected || isToday
                            ? (mono ? FontWeight.w900 : FontWeight.w700)
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                SizedBox(
                  height: 5,
                  child: hasEntries
                      ? Container(
                          key: Key('calendar-dot-$day'),
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
