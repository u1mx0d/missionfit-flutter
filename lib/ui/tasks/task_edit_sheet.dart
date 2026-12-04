import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/profile_controller.dart';
import '../../app/task_providers.dart';
import '../../app/today_provider.dart';
import '../../domain/date_labels.dart';
import '../../domain/dates.dart';
import '../../domain/notification_settings.dart';
import '../../domain/tasks.dart';
import '../../domain/turkish_text.dart';
import '../components/dot_grid.dart';
import '../components/mf_button.dart';
import '../theme/mf_theme.dart';

const _weekdayShort = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
const _weekdayFull = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];

enum _RepeatKind { daily, weekly, once }

sealed class _TaskEditResult {
  const _TaskEditResult();
}

final class _TaskSaved extends _TaskEditResult {
  const _TaskSaved();
}

final class _TaskDeleted extends _TaskEditResult {
  const _TaskDeleted({required this.item, required this.completions, required this.repo});

  final TaskItem item;
  final List<TaskCompletion> completions;
  final TaskRepository repo;
}

bool _sameSet(Set<int> a, Set<int> b) => a.length == b.length && a.containsAll(b);

/// Görev ekleme / düzenleme alt penceresi (`useRootNavigator: true`, `isScrollControlled`).
Future<void> showTaskEditSheet(BuildContext context, {TaskItem? existing}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final bottomGap = MediaQuery.paddingOf(context).bottom + 12;

  final result = await showModalBottomSheet<_TaskEditResult>(
    context: context,
    // Kök navigatörde: kabuğun yüzen alt barı pencereyi örtmesin.
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: mf(context).surface,
    builder: (_) => _TaskEditSheet(existing: existing),
  );

  if (result is _TaskDeleted && messenger != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Görev silindi.'),
          duration: const Duration(seconds: 5),
          persist: false,
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(16, 0, 16, bottomGap),
          action: SnackBarAction(
            label: 'Geri al',
            onPressed: () => unawaited(
              result.repo.restore(result.item, result.completions).catchError((_) {
                messenger.showSnackBar(
                  const SnackBar(content: Text('İşlem yapılamadı. Tekrar dene.')),
                );
              }),
            ),
          ),
        ),
      );
  }
}

class _TaskEditSheet extends ConsumerStatefulWidget {
  const _TaskEditSheet({this.existing});

  final TaskItem? existing;

  @override
  ConsumerState<_TaskEditSheet> createState() => _TaskEditSheetState();
}

class _TaskEditSheetState extends ConsumerState<_TaskEditSheet> {
  late final LocalDate _today = ref.read(todayProvider).date;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _noteCtrl;

  late final String _initialTitle;
  late final String _initialNote;
  late final String? _initialTime;
  late final _RepeatKind _initialRepeatKind;
  late final Set<int> _initialWeeklyDays;
  late final LocalDate _initialOnceDate;

  String? _time;
  late _RepeatKind _repeatKind;
  late Set<int> _weeklyDays;
  late LocalDate _onceDate;
  DefaultTaskOption? _selectedSuggestion;

  bool _busy = false;
  bool _allowPop = false;
  bool _confirmingDiscard = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing == null) {
      _initialTitle = '';
      _initialNote = '';
      _initialTime = null;
      _initialRepeatKind = _RepeatKind.daily;
      _initialWeeklyDays = const {};
      _initialOnceDate = _today;
    } else {
      _initialTitle = existing.def.title.trim();
      _initialNote = (existing.note ?? '').trim();
      final mins = parseLocalTime(existing.def.time);
      _initialTime = mins == null ? null : formatMinutesAsTime(mins);
      switch (existing.def.repeatRule) {
        case Daily():
          _initialRepeatKind = _RepeatKind.daily;
          _initialWeeklyDays = const {};
          _initialOnceDate = _today;
        case Weekly(:final days):
          _initialRepeatKind = _RepeatKind.weekly;
          _initialWeeklyDays = {
            for (final d in days)
              if (d >= 1 && d <= 7) d,
          };
          _initialOnceDate = _today;
        case Once():
          _initialRepeatKind = _RepeatKind.once;
          _initialWeeklyDays = const {};
          _initialOnceDate = isLocalDate(existing.def.startDate) ? existing.def.startDate : _today;
      }
    }

    _titleCtrl = TextEditingController(text: _initialTitle);
    _noteCtrl = TextEditingController(text: _initialNote);
    _time = _initialTime;
    _repeatKind = _initialRepeatKind;
    _weeklyDays = Set<int>.from(_initialWeeklyDays);
    _onceDate = _initialOnceDate;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  bool get _hasChanges {
    if (_titleCtrl.text.trim() != _initialTitle) return true;
    if (_noteCtrl.text.trim() != _initialNote) return true;
    if (_time != _initialTime) return true;
    if (_repeatKind != _initialRepeatKind) return true;
    if (_repeatKind == _RepeatKind.weekly && !_sameSet(_weeklyDays, _initialWeeklyDays)) {
      return true;
    }
    if (_repeatKind == _RepeatKind.once && _onceDate != _initialOnceDate) return true;
    return false;
  }

  bool get _canSave {
    if (_busy) return false;
    if (_titleCtrl.text.trim().isEmpty) return false;
    if (_repeatKind == _RepeatKind.weekly && _weeklyDays.isEmpty) return false;
    return true;
  }

  void _applySuggestion(DefaultTaskOption option) {
    setState(() {
      _selectedSuggestion = option;
      _titleCtrl.value = TextEditingValue(
        text: option.titleTr,
        selection: TextSelection.collapsed(offset: option.titleTr.length),
      );
      final mins = parseLocalTime(option.suggestedTime);
      _time = mins == null ? null : formatMinutesAsTime(mins);
      switch (option.repeatRule) {
        case Daily():
          _repeatKind = _RepeatKind.daily;
        case Weekly(:final days):
          _repeatKind = _RepeatKind.weekly;
          _weeklyDays = {
            for (final d in days)
              if (d >= 1 && d <= 7) d,
          };
        case Once():
          _repeatKind = _RepeatKind.once;
          _onceDate = _today;
      }
    });
  }

  void _selectRepeatKind(_RepeatKind kind) {
    if (_busy || _repeatKind == kind) return;
    setState(() => _repeatKind = kind);
  }

  void _toggleWeekday(int day) {
    if (_busy) return;
    setState(() {
      if (_weeklyDays.contains(day)) {
        _weeklyDays.remove(day);
      } else {
        _weeklyDays.add(day);
      }
    });
  }

  Future<void> _pickDate() async {
    if (_busy) return;
    final y = int.parse(_onceDate.substring(0, 4));
    final m = int.parse(_onceDate.substring(5, 7));
    final d = int.parse(_onceDate.substring(8, 10));
    final todayYear = int.parse(_today.substring(0, 4));
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(y, m, d),
      firstDate: DateTime(todayYear - 1, 1, 1),
      lastDate: DateTime(todayYear + 5, 12, 31),
      cancelText: 'İptal',
      confirmText: 'Tamam',
      helpText: 'Tarih seç',
    );
    if (picked == null || !mounted) return;
    setState(() => _onceDate = formatLocalDate(picked.year, picked.month, picked.day));
  }

  Future<void> _pickTime() async {
    if (_busy) return;
    final initialMinutes = parseLocalTime(_time);
    final picked = await showTimePicker(
      context: context,
      initialTime: initialMinutes != null
          ? TimeOfDay(hour: initialMinutes ~/ 60, minute: initialMinutes % 60)
          : const TimeOfDay(hour: 9, minute: 0),
      cancelText: 'İptal',
      confirmText: 'Tamam',
      helpText: 'Saat seç',
      builder: (ctx, child) =>
          MediaQuery(data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (picked == null || !mounted) return;
    setState(() => _time = formatMinutesAsTime(picked.hour * 60 + picked.minute));
  }

  Future<List<TaskCompletion>> _completionsForTask(String taskId) async {
    final userId = ref.read(signedInUserIdProvider);
    if (userId != null) {
      try {
        final all = await ref
            .read(taskQueriesProvider)
            .watchCompletions(userId, const LocalDateRange('0000-01-01', '9999-12-31'))
            .first;
        return [
          for (final c in all)
            if (c.taskId == taskId) c,
        ];
      } catch (_) {
        // Sorgu sağlayıcısı yoksa akıştaki mevcut tamamlamalar kullanılır.
      }
    }
    final cached = ref.read(taskCompletionsProvider).value ?? const <TaskCompletion>[];
    return [
      for (final c in cached)
        if (c.taskId == taskId) c,
    ];
  }

  Future<void> _save() async {
    if (!_canSave) return;
    final title = _titleCtrl.text.trim();
    final rawNote = _noteCtrl.text.trim();
    final note = rawNote.isEmpty ? null : rawNote;
    final repeat = switch (_repeatKind) {
      _RepeatKind.daily => const Daily(),
      _RepeatKind.weekly => Weekly(_weeklyDays.toList()..sort()),
      _RepeatKind.once => const Once(),
    };

    setState(() => _busy = true);
    final repo = ref.read(taskRepositoryProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final existing = widget.existing;
    try {
      if (existing == null) {
        final selected = _selectedSuggestion;
        final defaultTaskId = selected != null && title == selected.titleTr.trim()
            ? selected.id
            : null;
        await repo.create(
          title: title,
          note: note,
          time: _time,
          repeat: repeat,
          startDate: _repeatKind == _RepeatKind.once ? _onceDate : _today,
          defaultTaskId: defaultTaskId,
        );
      } else {
        await repo.update(
          existing,
          title: title,
          note: note,
          time: _time,
          repeat: repeat,
          startDate: _repeatKind == _RepeatKind.once ? _onceDate : existing.def.startDate,
        );
      }
      if (_time != null) {
        try {
          await ref.read(taskRemindersProvider).ensureTaskPermission();
        } catch (_) {
          // İzin isteme hatası kaydedilen görevi bozmaz.
        }
      }
      if (!mounted) return;
      setState(() => _allowPop = true);
      Navigator.of(context).pop(const _TaskSaved());
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        messenger?.showSnackBar(const SnackBar(content: Text('Görev kaydedilemedi. Tekrar dene.')));
      }
    }
  }

  Future<void> _toggleActive() async {
    final existing = widget.existing;
    if (_busy || existing == null) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref
          .read(taskRepositoryProvider)
          .setActive(existing.def.id, active: !existing.def.isActive);
      if (!mounted) return;
      setState(() => _allowPop = true);
      Navigator.of(context).pop(const _TaskSaved());
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        messenger?.showSnackBar(const SnackBar(content: Text('İşlem yapılamadı. Tekrar dene.')));
      }
    }
  }

  Future<void> _delete() async {
    final existing = widget.existing;
    if (_busy || existing == null) return;
    setState(() => _busy = true);
    final repo = ref.read(taskRepositoryProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final completions = await _completionsForTask(existing.def.id);
      await repo.delete(existing.def.id);
      if (!mounted) return;
      setState(() => _allowPop = true);
      Navigator.of(context).pop(_TaskDeleted(item: existing, completions: completions, repo: repo));
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        messenger?.showSnackBar(const SnackBar(content: Text('Görev silinemedi. Tekrar dene.')));
      }
    }
  }

  Future<void> _confirmDiscard() async {
    if (_confirmingDiscard || !mounted) return;
    _confirmingDiscard = true;
    final t = mf(context);
    final discard = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: t.surface,
        title: Text(
          'Değişiklikler kaydedilmesin mi?',
          style: TextStyle(
            color: t.text,
            fontFamily: t.displayFont,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: t.textMuted,
            ),
            child: const Text('Vazgeç', style: TextStyle(fontSize: 14)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: t.danger),
            child: const Text(
              'Kaydetme',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
    _confirmingDiscard = false;
    if (discard == true && mounted) {
      setState(() => _allowPop = true);
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final largeText = MediaQuery.textScalerOf(context).scale(16) / 16 > 1.3;
    final media = MediaQuery.of(context);
    final availableHeight = math.max(
      240.0,
      media.size.height - media.viewInsets.bottom - media.padding.top,
    );

    final leadMinutes =
        ref.watch(profileProvider.select((p) => p.value?.notificationSettings.taskLeadMinutes)) ??
        defaultNotificationSettings.taskLeadMinutes;
    final suggestions = _isEdit
        ? const <DefaultTaskOption>[]
        : (ref.watch(defaultTasksProvider).value ?? const <DefaultTaskOption>[]);

    final headerTitle = _isEdit ? 'Görevi düzenle' : 'Yeni görev';
    final labelStyle = TextStyle(
      color: t.textMuted,
      fontSize: 12,
      fontWeight: FontWeight.w600,
      letterSpacing: mono ? 1.5 : 0.2,
    );

    return PopScope(
      canPop: _allowPop || !_hasChanges || _busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmDiscard());
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: availableHeight * 0.92),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          mono ? turkishUpper(headerTitle) : headerTitle,
                          style: TextStyle(
                            color: t.text,
                            fontFamily: t.displayFont,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: mono ? 1.8 : 0,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        key: const Key('task-sheet-close'),
                        tooltip: 'Kapat',
                        onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
                        style: IconButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          backgroundColor: t.surfaceMuted,
                          foregroundColor: t.text,
                          shape: const CircleBorder(),
                        ),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                  if (suggestions.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < suggestions.length; i++) ...[
                            if (i > 0) const SizedBox(width: 8),
                            _SuggestionChip(
                              option: suggestions[i],
                              selected: _selectedSuggestion?.id == suggestions[i].id,
                              onTap: () => _applySuggestion(suggestions[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text(mono ? turkishUpper('Görev adı') : 'Görev adı', style: labelStyle),
                  const SizedBox(height: 6),
                  TextField(
                    key: const Key('task-title-field'),
                    controller: _titleCtrl,
                    enabled: !_busy,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(color: t.text, fontSize: 16),
                    decoration: InputDecoration(
                      hintText: 'Örn. Vitamin al',
                      hintStyle: TextStyle(color: t.textMuted, fontSize: 15),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    mono ? turkishUpper('Neden? · isteğe bağlı') : 'Neden? · isteğe bağlı',
                    style: labelStyle,
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    key: const Key('task-note-field'),
                    controller: _noteCtrl,
                    enabled: !_busy,
                    minLines: 1,
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(color: t.text, fontSize: 16),
                    decoration: InputDecoration(
                      hintText: 'Örn. Kışın enerjim düşmesin',
                      hintStyle: TextStyle(color: t.textMuted, fontSize: 15),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Bildirimde ve düzenlemede hatırlatılır.',
                    style: TextStyle(color: t.textMuted, fontSize: 12),
                  ),
                  const SizedBox(height: 16),
                  Text(mono ? turkishUpper('Tekrar') : 'Tekrar', style: labelStyle),
                  const SizedBox(height: 8),
                  _RepeatSelector(selected: _repeatKind, onSelect: _selectRepeatKind),
                  if (_repeatKind == _RepeatKind.weekly) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (var day = 1; day <= 7; day++)
                          _WeekdayChip(
                            day: day,
                            selected: _weeklyDays.contains(day),
                            onTap: () => _toggleWeekday(day),
                          ),
                      ],
                    ),
                    if (_weeklyDays.isEmpty) ...[
                      const SizedBox(height: 6),
                      Text('En az 1 gün seç.', style: TextStyle(color: t.textMuted, fontSize: 12)),
                    ],
                  ] else if (_repeatKind == _RepeatKind.once) ...[
                    const SizedBox(height: 10),
                    _DateRow(date: _onceDate, onTap: _pickDate),
                  ],
                  const SizedBox(height: 16),
                  _TimeRow(
                    time: _time,
                    leadMinutes: leadMinutes,
                    largeText: largeText,
                    onPick: _pickTime,
                    onClear: _time == null || _busy ? null : () => setState(() => _time = null),
                  ),
                  const SizedBox(height: 20),
                  MfButton(
                    key: const Key('task-save'),
                    label: 'Kaydet',
                    loading: _busy,
                    onPressed: _canSave ? _save : null,
                  ),
                  if (_isEdit) ...[
                    const SizedBox(height: 16),
                    Divider(height: 1, color: t.border),
                    const SizedBox(height: 16),
                    MfButton(
                      key: const Key('task-toggle-active'),
                      label: widget.existing!.def.isActive ? 'Durdur' : 'Devam ettir',
                      secondary: true,
                      onPressed: _busy ? null : _toggleActive,
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      key: const Key('task-delete'),
                      onPressed: _busy ? null : _delete,
                      style: TextButton.styleFrom(
                        foregroundColor: t.danger,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: const Text(
                        'Sil',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SuggestionChip extends StatelessWidget {
  const _SuggestionChip({required this.option, required this.selected, required this.onTap});

  final DefaultTaskOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final isAuto = autoKindForSlug(option.slug) != null;
    final fg = selected ? t.onAccent : t.text;
    final autoColor = selected ? t.onAccent : t.accent;
    return Semantics(
      button: true,
      selected: selected,
      label: isAuto ? '${option.titleTr}, otomatik görev' : option.titleTr,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? t.accent : t.background,
        shape: StadiumBorder(side: BorderSide(color: selected ? t.accent : t.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('suggestion-chip-${option.slug}'),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    option.titleTr,
                    style: TextStyle(
                      color: fg,
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  if (isAuto) ...[
                    const SizedBox(width: 6),
                    Text(
                      'OTO',
                      style: TextStyle(color: autoColor, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RepeatSelector extends StatelessWidget {
  const _RepeatSelector({required this.selected, required this.onSelect});

  final _RepeatKind selected;
  final ValueChanged<_RepeatKind> onSelect;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    const options = [
      (_RepeatKind.daily, 'Her gün'),
      (_RepeatKind.weekly, 'Belirli günler'),
      (_RepeatKind.once, 'Bir kez'),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: t.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (kind, label) in options)
              Expanded(
                child: Semantics(
                  button: true,
                  inMutuallyExclusiveGroup: true,
                  selected: selected == kind,
                  label: label,
                  onTap: () => onSelect(kind),
                  excludeSemantics: true,
                  child: Material(
                    color: selected == kind ? t.text : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onSelect(kind),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                          child: Center(
                            child: Text(
                              label,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              style: TextStyle(
                                color: selected == kind ? t.surface : t.textMuted,
                                fontSize: 14,
                                fontWeight: selected == kind ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WeekdayChip extends StatelessWidget {
  const _WeekdayChip({required this.day, required this.selected, required this.onTap});

  final int day;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Semantics(
      button: true,
      selected: selected,
      label: _weekdayFull[day - 1],
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? t.accent : t.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? t.accent : t.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('weekday-$day'),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Center(
                widthFactor: 1,
                child: Text(
                  _weekdayShort[day - 1],
                  style: TextStyle(
                    color: selected ? t.onAccent : t.text,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DateRow extends StatelessWidget {
  const _DateRow({required this.date, required this.onTap});

  final LocalDate date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final label = formatTurkishDate(date);
    return Semantics(
      button: true,
      label: 'Tarih, $label',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: t.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: t.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('task-date-picker'),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Tarih', style: TextStyle(color: t.text, fontSize: 15)),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    label,
                    style: TextStyle(color: t.text, fontSize: 14, fontWeight: FontWeight.w600),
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

class _TimeRow extends StatelessWidget {
  const _TimeRow({
    required this.time,
    required this.leadMinutes,
    required this.largeText,
    required this.onPick,
    required this.onClear,
  });

  final String? time;
  final int leadMinutes;
  final bool largeText;
  final VoidCallback onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final labelColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Saat', style: TextStyle(color: t.text, fontSize: 15)),
        const SizedBox(height: 2),
        Text(
          '$leadMinutes dk önce hatırlatılır',
          style: TextStyle(color: t.textMuted, fontSize: 12),
        ),
      ],
    );

    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton(
          key: const Key('task-time-picker'),
          onPressed: onPick,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 48),
            backgroundColor: t.background,
            foregroundColor: time == null ? t.textMuted : t.text,
            side: BorderSide(color: t.border),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          child: Text(
            time ?? 'Saat seç',
            style: TextStyle(
              fontSize: time == null ? 14 : 16,
              fontWeight: time == null ? FontWeight.w500 : FontWeight.w700,
              letterSpacing: time == null ? 0 : 1,
            ),
          ),
        ),
        if (onClear != null)
          IconButton(
            key: const Key('task-time-clear'),
            tooltip: 'Saati kaldır',
            onPressed: onClear,
            style: IconButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: t.textMuted,
            ),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
      ],
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: largeText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                labelColumn,
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerRight, child: controls),
              ],
            )
          : Row(
              children: [
                Expanded(child: labelColumn),
                const SizedBox(width: 8),
                controls,
              ],
            ),
    );
  }
}
