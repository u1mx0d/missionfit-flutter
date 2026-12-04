import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/food_providers.dart';
import '../../app/profile_controller.dart';
import '../../app/today_provider.dart';
import '../../domain/dates.dart';
import '../../domain/food.dart';
import '../../domain/food_categories.dart';
import '../../domain/format.dart';
import '../../domain/nutrition.dart';
import '../components/dot_grid.dart';
import 'food_amount_screen.dart';
import 'food_category_icons.dart';
import 'food_row.dart';
import 'manual_food_screen.dart';
import 'meal_flow.dart' show formatEntryAmount;

/// Alttan açılan yemek ekleme penceresinin tek bir oturumda eklediği kayıtlar.
class AddFoodSession {
  const AddFoodSession({required this.meal, required this.added});

  final Meal meal;
  final List<LoggedFood> added;
}

int _typicalMinutesForMeal(Meal meal) => switch (meal) {
  Meal.breakfast => 8 * 60 + 30,
  Meal.lunch => 13 * 60,
  Meal.dinner => 19 * 60,
  Meal.snack => 16 * 60,
};

/// Öğüne yemek ekleme alt penceresi: saat, arama, dünkü öğünü tekrarla, açılır son yedikler,
/// kategori ızgarası ve elle giriş. Her kapanış yolunda oturumda eklenen kayıtları döner.
Future<AddFoodSession> showAddFoodSheet(BuildContext context, {required Meal meal}) async {
  final added = <LoggedFood>[];
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: mf(context).surface,
    builder: (_) => _AddFoodSheet(meal: meal, added: added),
  );
  return AddFoodSession(meal: meal, added: List.unmodifiable(added));
}

class _AddFoodSheet extends ConsumerStatefulWidget {
  const _AddFoodSheet({required this.meal, required this.added});

  final Meal meal;
  final List<LoggedFood> added;

  @override
  ConsumerState<_AddFoodSheet> createState() => _AddFoodSheetState();
}

class _AddFoodSheetState extends ConsumerState<_AddFoodSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  late final Today _today = ref.read(todayProvider);
  late final LocalDate _selectedDate = ref.read(selectedFoodDateProvider);
  late final String _timeZone = ref.read(profileProvider).value?.timezone ?? defaultTimeZone;
  late int _minutes = _selectedDate == _today.date
      ? _today.minutes
      : _typicalMinutesForMeal(widget.meal);
  late final Future<List<LoggedFood>> _yesterdayMeal = _loadYesterdayMeal();

  bool _busy = false;
  bool _yesterdayRepeated = false;
  bool _recentsExpanded = true;
  bool _showAllRecents = false;
  String? _selectedCategory;
  final Map<String, Timer> _justAddedTimers = {};

  Future<List<LoggedFood>> _loadYesterdayMeal() async {
    final userId = ref.read(signedInUserIdProvider);
    if (userId == null) return const [];
    try {
      return await ref
          .read(foodQueriesProvider)
          .mealOn(userId, addDays(_selectedDate, -1), widget.meal);
    } catch (_) {
      return const [];
    }
  }

  @override
  void dispose() {
    for (final timer in _justAddedTimers.values) {
      timer.cancel();
    }
    _justAddedTimers.clear();
    _searchCtrl.dispose();
    super.dispose();
  }

  DateTime get _loggedAt => zonedTimeToUtc(_selectedDate, _minutes, _timeZone);

  String _foodKey(FoodItem item) {
    if (item.foodId != null) return 'food:${item.foodId}';
    if (item.customFoodId != null) return 'custom:${item.customFoodId}';
    return 'item:${item.name}';
  }

  String _recentKey(RecentFood r) => r.item != null ? _foodKey(r.item!) : 'manual:${r.name}';

  bool _isItemJustAdded(FoodItem item) => _justAddedTimers.containsKey(_foodKey(item));

  bool _isRecentJustAdded(RecentFood r) => _justAddedTimers.containsKey(_recentKey(r));

  void _markJustAdded(String key) {
    _justAddedTimers[key]?.cancel();
    _justAddedTimers[key] = Timer(const Duration(milliseconds: 1200), () {
      _justAddedTimers.remove(key);
      if (mounted) setState(() {});
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _minutes ~/ 60, minute: _minutes % 60),
      builder: (ctx, child) =>
          MediaQuery(data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (picked == null || !mounted) return;
    setState(() => _minutes = picked.hour * 60 + picked.minute);
  }

  Future<void> _runQuickAdd({
    required String itemKey,
    required Future<LoggedFood> Function(FoodRepository repo) action,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    final repo = ref.read(foodRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final entry = await action(repo);
      ref.invalidate(recentFoodsProvider);
      unawaited(HapticFeedback.lightImpact());
      if (!mounted) return;
      setState(() {
        _busy = false;
        widget.added.add(entry);
        _markJustAdded(itemKey);
      });
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        messenger.showSnackBar(const SnackBar(content: Text('Yemek eklenemedi. Tekrar dene.')));
      }
    }
  }

  Future<void> _repeatYesterday() async {
    if (_busy || _yesterdayRepeated) return;
    setState(() => _busy = true);
    final repo = ref.read(foodRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final copied = await repo.copyMeal(
        from: addDays(_selectedDate, -1),
        to: _selectedDate,
        meal: widget.meal,
        at: _loggedAt,
      );
      ref.invalidate(recentFoodsProvider);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _yesterdayRepeated = true;
        widget.added.addAll(copied);
      });
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        messenger.showSnackBar(const SnackBar(content: Text('Öğün tekrarlanamadı. Tekrar dene.')));
      }
    }
  }

  Future<void> _quickAddRecent(RecentFood r) => _runQuickAdd(
    itemKey: _recentKey(r),
    action: (repo) {
      final item = r.item;
      if (item != null) {
        final calc = foodEntryCalc(item.per100, r.amount, r.unit);
        if (calc is FoodCalcOk) {
          final v = calc.values;
          return repo.add(
            date: _selectedDate,
            meal: widget.meal,
            loggedAt: _loggedAt,
            item: item,
            name: item.name,
            amount: r.amount,
            unit: r.unit,
            grams: v.grams,
            kcal: v.kcal,
            protein: v.protein,
            carb: v.carb,
            fat: v.fat,
          );
        }
        return repo.add(
          date: _selectedDate,
          meal: widget.meal,
          loggedAt: _loggedAt,
          item: null,
          name: r.name,
          amount: r.amount,
          unit: r.unit,
          grams: r.amount,
          kcal: r.kcal,
          protein: 0,
          carb: 0,
          fat: 0,
        );
      }
      final grams = r.unit == AmountUnit.g ? r.amount : (r.amount > 0 ? r.amount * 100 : 100.0);
      return repo.add(
        date: _selectedDate,
        meal: widget.meal,
        loggedAt: _loggedAt,
        item: null,
        name: r.name,
        amount: r.amount,
        unit: r.unit,
        grams: grams,
        kcal: r.kcal,
        protein: 0,
        carb: 0,
        fat: 0,
      );
    },
  );

  Future<void> _quickAddFoodItem(FoodItem item) => _runQuickAdd(
    itemKey: _foodKey(item),
    action: (repo) {
      final portion = defaultPortion(item);
      final calc = foodEntryCalc(item.per100, portion.amount, portion.unit);
      final (grams, kcal, protein, carb, fat) = calc is FoodCalcOk
          ? (
              calc.values.grams,
              calc.values.kcal,
              calc.values.protein,
              calc.values.carb,
              calc.values.fat,
            )
          : (
              100.0,
              item.per100.kcalPer100g,
              item.per100.proteinPer100g,
              item.per100.carbPer100g,
              item.per100.fatPer100g,
            );
      return repo.add(
        date: _selectedDate,
        meal: widget.meal,
        loggedAt: _loggedAt,
        item: item,
        name: item.name,
        amount: portion.amount,
        unit: portion.unit,
        grams: grams,
        kcal: kcal,
        protein: protein,
        carb: carb,
        fat: fat,
      );
    },
  );

  Future<void> _pushAmount(FoodAmountArgs args) async {
    if (_busy) return;
    final router = GoRouter.maybeOf(context);
    final result = router != null
        ? await router.push<FoodAmountResult>('/kalori/miktar', extra: args)
        : await Navigator.of(context).push<FoodAmountResult>(
            MaterialPageRoute<FoodAmountResult>(builder: (_) => FoodAmountScreen(args: args)),
          );
    if (!mounted) return;
    if (result is FoodAmountSaved && result.entry != null) {
      setState(() => widget.added.add(result.entry!));
    }
  }

  Future<void> _pushManual(ManualFoodArgs args) async {
    if (_busy) return;
    final router = GoRouter.maybeOf(context);
    final entry = router != null
        ? await router.push<LoggedFood>('/kalori/elle', extra: args)
        : await Navigator.of(context).push<LoggedFood>(
            MaterialPageRoute<LoggedFood>(builder: (_) => ManualFoodScreen(args: args)),
          );
    if (!mounted || entry == null) return;
    setState(() => widget.added.add(entry));
  }

  void _openRecentAmount(RecentFood r) {
    final item = r.item;
    if (item != null) {
      unawaited(
        _pushAmount(
          FoodAmountArgs.add(
            item: item,
            meal: widget.meal,
            date: _selectedDate,
            loggedAt: _loggedAt,
            initialAmount: r.amount,
            initialUnit: r.unit,
          ),
        ),
      );
      return;
    }
    unawaited(
      _pushManual(
        ManualFoodArgs(
          meal: widget.meal,
          date: _selectedDate,
          loggedAt: _loggedAt,
          initialName: r.name,
          initialGrams: r.unit == AmountUnit.g ? r.amount : null,
          initialKcal: r.kcal,
        ),
      ),
    );
  }

  void _openFoodItemAmount(FoodItem item) {
    final portion = defaultPortion(item);
    unawaited(
      _pushAmount(
        FoodAmountArgs.add(
          item: item,
          meal: widget.meal,
          date: _selectedDate,
          loggedAt: _loggedAt,
          initialAmount: portion.amount,
          initialUnit: portion.unit,
        ),
      ),
    );
  }

  void _openManual() {
    unawaited(
      _pushManual(ManualFoodArgs(meal: widget.meal, date: _selectedDate, loggedAt: _loggedAt)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final query = _searchCtrl.text.trim();
    final sheetHeight = MediaQuery.sizeOf(context).height * 0.82;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: sheetHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${mealDative[widget.meal]} ekle',
                      style: TextStyle(
                        color: t.text,
                        fontFamily: t.displayFont,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('sheet-time-button'),
                    onPressed: _busy ? null : _pickTime,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: t.textMuted,
                    ),
                    child: Text('${formatMinutesAsTime(_minutes)} ▾'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: const Key('food-search-field'),
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Yemek ara…',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() {});
                          },
                          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                          icon: const Icon(Icons.close),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: query.isNotEmpty
                  ? _SearchResultsBody(
                      query: query,
                      busy: _busy,
                      isJustAdded: _isItemJustAdded,
                      onSelect: _openFoodItemAmount,
                      onQuickAdd: _quickAddFoodItem,
                    )
                  : _selectedCategory != null
                  ? _CategoryFoodsBody(
                      category: _selectedCategory!,
                      busy: _busy,
                      isJustAdded: _isItemJustAdded,
                      onBack: () => setState(() => _selectedCategory = null),
                      onSelect: _openFoodItemAmount,
                      onQuickAdd: _quickAddFoodItem,
                    )
                  : _DefaultSheetBody(
                      meal: widget.meal,
                      yesterdayMealFuture: _yesterdayMeal,
                      yesterdayRepeated: _yesterdayRepeated,
                      busy: _busy,
                      recentsExpanded: _recentsExpanded,
                      showAllRecents: _showAllRecents,
                      isJustAdded: _isRecentJustAdded,
                      onToggleRecents: () => setState(() => _recentsExpanded = !_recentsExpanded),
                      onShowAllRecents: () => setState(() => _showAllRecents = true),
                      onRepeatYesterday: _repeatYesterday,
                      onTapRecent: _openRecentAmount,
                      onQuickAddRecent: _quickAddRecent,
                      onSelectCategory: (cat) => setState(() => _selectedCategory = cat),
                    ),
            ),
            _SheetBottomBar(
              meal: widget.meal,
              added: widget.added,
              busy: _busy,
              onDone: () => Navigator.of(context).pop(),
              onManual: _openManual,
            ),
          ],
        ),
      ),
    );
  }
}

class _DefaultSheetBody extends ConsumerWidget {
  const _DefaultSheetBody({
    required this.meal,
    required this.yesterdayMealFuture,
    required this.yesterdayRepeated,
    required this.busy,
    required this.recentsExpanded,
    required this.showAllRecents,
    required this.isJustAdded,
    required this.onToggleRecents,
    required this.onShowAllRecents,
    required this.onRepeatYesterday,
    required this.onTapRecent,
    required this.onQuickAddRecent,
    required this.onSelectCategory,
  });

  final Meal meal;
  final Future<List<LoggedFood>> yesterdayMealFuture;
  final bool yesterdayRepeated;
  final bool busy;
  final bool recentsExpanded;
  final bool showAllRecents;
  final bool Function(RecentFood) isJustAdded;
  final VoidCallback onToggleRecents;
  final VoidCallback onShowAllRecents;
  final VoidCallback onRepeatYesterday;
  final ValueChanged<RecentFood> onTapRecent;
  final ValueChanged<RecentFood> onQuickAddRecent;
  final ValueChanged<String> onSelectCategory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final recentsAsync = ref.watch(recentFoodsProvider);
    final recents = recentsAsync.value;
    final recentsTitle = recents == null ? 'Son yediklerin' : 'Son yediklerin (${recents.length})';

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        FutureBuilder<List<LoggedFood>>(
          future: yesterdayMealFuture,
          builder: (context, snap) {
            final items = snap.data;
            if (items == null || items.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _RepeatMealCard(
                meal: meal,
                entries: items,
                added: yesterdayRepeated,
                onTap: busy || yesterdayRepeated ? null : onRepeatYesterday,
              ),
            );
          },
        ),
        Semantics(
          button: true,
          label: recentsTitle,
          excludeSemantics: true,
          child: InkWell(
            key: const Key('recents-toggle'),
            onTap: onToggleRecents,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      recentsTitle,
                      style: TextStyle(color: t.text, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Icon(
                    recentsExpanded ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                    color: t.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (recentsExpanded) ...[
          if (recentsAsync.isLoading && !recentsAsync.hasValue)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (recentsAsync.hasError && !recentsAsync.hasValue)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Son yediklerin yüklenemedi.',
                style: TextStyle(color: t.textMuted, fontSize: 13),
              ),
            )
          else if ((recents ?? const <RecentFood>[]).isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Henüz kayıt yok. Yukarıdan arayabilir, kategori seçebilir ya da elle girebilirsin.',
                style: TextStyle(color: t.textMuted, fontSize: 13),
              ),
            )
          else ...[
            for (
              var i = 0;
              i < (showAllRecents ? recents!.length : math.min(recents!.length, 5));
              i++
            )
              FoodRow(
                rowKey: Key('recent-food-$i'),
                addKey: Key('recent-add-$i'),
                title: recents[i].name,
                subtitle:
                    '${portionLabel(recents[i].item, recents[i].amount, recents[i].unit)} · ${formatInt(recents[i].kcal)} kcal',
                quickAddLabel: '${recents[i].name} hızlı ekle',
                busy: busy,
                justAdded: isJustAdded(recents[i]),
                onTap: () => onTapRecent(recents[i]),
                onQuickAdd: () => onQuickAddRecent(recents[i]),
              ),
            if (!showAllRecents && recents.length > 5)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const Key('recents-show-all'),
                  onPressed: onShowAllRecents,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: t.textMuted,
                  ),
                  child: const Text('Tümünü göster'),
                ),
              ),
          ],
        ],
        const SizedBox(height: 12),
        Text(
          'Kategoriler',
          style: TextStyle(color: t.text, fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        _CategoryGrid(onSelectCategory: onSelectCategory),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({required this.onSelectCategory});

  final ValueChanged<String> onSelectCategory;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return GridView.builder(
      key: const Key('food-category-grid'),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.05,
      ),
      itemCount: foodCategoryOrder.length,
      itemBuilder: (context, i) {
        final category = foodCategoryOrder[i];
        final label = foodCategoryLabel(category);
        return Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: InkWell(
            key: Key('food-category-$category'),
            onTap: () => onSelectCategory(category),
            borderRadius: BorderRadius.circular(t.radius * 0.7),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                decoration: BoxDecoration(
                  border: Border.all(color: t.border),
                  borderRadius: BorderRadius.circular(t.radius * 0.7),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(foodCategoryIcon(category), size: 20, color: t.text),
                    const SizedBox(height: 4),
                    Flexible(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: t.text,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          height: 1.15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CategoryFoodsBody extends ConsumerWidget {
  const _CategoryFoodsBody({
    required this.category,
    required this.busy,
    required this.isJustAdded,
    required this.onBack,
    required this.onSelect,
    required this.onQuickAdd,
  });

  final String category;
  final bool busy;
  final bool Function(FoodItem) isJustAdded;
  final VoidCallback onBack;
  final ValueChanged<FoodItem> onSelect;
  final ValueChanged<FoodItem> onQuickAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final itemsAsync = ref.watch(foodsByCategoryProvider(category));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 16, 4),
          child: Row(
            children: [
              IconButton(
                key: const Key('category-back-button'),
                onPressed: onBack,
                tooltip: 'Kategorilere dön',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(Icons.arrow_back, color: t.text),
              ),
              Icon(foodCategoryIcon(category), size: 20, color: t.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  foodCategoryLabel(category),
                  style: TextStyle(color: t.text, fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: itemsAsync.isLoading && !itemsAsync.hasValue
              ? const Center(child: CircularProgressIndicator())
              : itemsAsync.hasError && !itemsAsync.hasValue
              ? Center(
                  child: Text('Kategori yüklenemedi.', style: TextStyle(color: t.textMuted)),
                )
              : (itemsAsync.value ?? const <FoodItem>[]).isEmpty
              ? Center(
                  child: Text(
                    'Bu kategoride yemek bulunamadı.',
                    style: TextStyle(color: t.textMuted),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: itemsAsync.value!.length,
                  itemBuilder: (context, i) {
                    final item = itemsAsync.value![i];
                    return FoodRow(
                      rowKey: Key('category-food-$i'),
                      addKey: Key('category-add-$i'),
                      title: item.name,
                      subtitle: defaultPortionSubtitle(item),
                      quickAddLabel: '${item.name} hızlı ekle',
                      busy: busy,
                      justAdded: isJustAdded(item),
                      onTap: () => onSelect(item),
                      onQuickAdd: () => onQuickAdd(item),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _SheetBottomBar extends StatelessWidget {
  const _SheetBottomBar({
    required this.meal,
    required this.added,
    required this.busy,
    required this.onDone,
    required this.onManual,
  });

  final Meal meal;
  final List<LoggedFood> added;
  final bool busy;
  final VoidCallback onDone;
  final VoidCallback onManual;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final totalKcal = added.fold<double>(0, (s, e) => s + e.kcal);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: added.isEmpty
          ? null
          : BoxDecoration(
              border: Border(top: BorderSide(color: t.border)),
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (added.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${mealLabels[meal]} · ${added.length} yemek · ${formatInt(totalKcal)} kcal',
                    style: TextStyle(color: t.text, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  key: const Key('sheet-done'),
                  onPressed: busy ? null : onDone,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(84, 48),
                    backgroundColor: t.accent,
                    foregroundColor: t.onAccent,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.radius)),
                  ),
                  child: const Text('Bitti', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            const SizedBox(height: 4),
          ],
          TextButton(
            key: const Key('manual-food-link'),
            onPressed: busy ? null : onManual,
            style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: t.text,
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'Listede yok mu? ',
                    style: TextStyle(color: t.textMuted),
                  ),
                  const TextSpan(
                    text: 'Elle gir',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RepeatMealCard extends StatelessWidget {
  const _RepeatMealCard({
    required this.meal,
    required this.entries,
    required this.added,
    required this.onTap,
  });

  final Meal meal;
  final List<LoggedFood> entries;
  final bool added;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final totalKcal = entries.fold<double>(0, (s, e) => s + e.kcal);
    final summary = [for (final e in entries) '${e.name} ${formatEntryAmount(e)}'].join(' · ');

    return Semantics(
      button: true,
      enabled: !added && onTap != null,
      label: added
          ? 'Dünkü ${mealAccusative[meal]} eklendi'
          : 'Dünkü ${mealAccusative[meal]} tekrarla, ${formatInt(totalKcal)} kilokalori',
      excludeSemantics: true,
      child: InkWell(
        key: const Key('repeat-yesterday-meal'),
        onTap: added ? null : onTap,
        borderRadius: BorderRadius.circular(t.radius * 0.8),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: added ? t.surfaceMuted : null,
            border: Border.all(color: added ? t.border.withValues(alpha: 0.6) : t.border),
            borderRadius: BorderRadius.circular(t.radius * 0.8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (!added) ...[
                    Icon(Icons.replay, size: 16, color: t.text),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      'Dünkü ${mealAccusative[meal]} tekrarla',
                      style: TextStyle(
                        color: added ? t.textMuted : t.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    added ? '✓ Eklendi' : formatInt(totalKcal),
                    style: TextStyle(
                      color: added ? t.textMuted : t.text,
                      fontFamily: added ? null : t.numberFont,
                      fontSize: added ? 13 : 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: t.textMuted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchResultsBody extends ConsumerWidget {
  const _SearchResultsBody({
    required this.query,
    required this.busy,
    required this.isJustAdded,
    required this.onSelect,
    required this.onQuickAdd,
  });

  final String query;
  final bool busy;
  final bool Function(FoodItem) isJustAdded;
  final ValueChanged<FoodItem> onSelect;
  final ValueChanged<FoodItem> onQuickAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final resultsAsync = ref.watch(foodSearchProvider(query));

    if (resultsAsync.isLoading && !resultsAsync.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    if (resultsAsync.hasError && !resultsAsync.hasValue) {
      return Center(
        child: Text('Arama yapılamadı.', style: TextStyle(color: t.textMuted)),
      );
    }
    final items = resultsAsync.value ?? const <FoodItem>[];
    if (items.isEmpty) {
      return Center(
        child: Text('Eşleşen yemek bulunamadı.', style: TextStyle(color: t.textMuted)),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final item = items[i];
        return FoodRow(
          rowKey: Key('search-food-$i'),
          addKey: Key('search-add-$i'),
          title: item.name,
          subtitle: defaultPortionSubtitle(item),
          quickAddLabel: '${item.name} hızlı ekle',
          busy: busy,
          justAdded: isJustAdded(item),
          onTap: () => onSelect(item),
          onQuickAdd: () => onQuickAdd(item),
        );
      },
    );
  }
}
