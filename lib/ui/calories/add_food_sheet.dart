import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'food_category_icons.dart';
import 'meal_flow.dart' show formatEntryAmount;

/// Alttan açılan yemek ekleme penceresinin dönüş eylemi.
sealed class AddFoodSheetResult {
  const AddFoodSheetResult();
}

final class AddFoodLogged extends AddFoodSheetResult {
  const AddFoodLogged();
}

final class AddFoodOpenAmount extends AddFoodSheetResult {
  const AddFoodOpenAmount({
    required this.item,
    required this.amount,
    required this.unit,
    required this.meal,
    required this.date,
    required this.loggedAt,
  });

  final FoodItem item;
  final double amount;
  final AmountUnit unit;
  final Meal meal;
  final LocalDate date;
  final DateTime loggedAt;
}

final class AddFoodOpenManual extends AddFoodSheetResult {
  const AddFoodOpenManual({
    required this.meal,
    required this.date,
    required this.loggedAt,
    this.initialName,
    this.initialGrams,
    this.initialKcal,
  });

  final Meal meal;
  final LocalDate date;
  final DateTime loggedAt;
  final String? initialName;
  final double? initialGrams;
  final double? initialKcal;
}

int _typicalMinutesForMeal(Meal meal) => switch (meal) {
  Meal.breakfast => 8 * 60 + 30,
  Meal.lunch => 13 * 60,
  Meal.dinner => 19 * 60,
  Meal.snack => 16 * 60,
};

String _formatRecentAmount(RecentFood r) {
  final n = formatAmount(r.amount);
  return switch (r.unit) {
    AmountUnit.g => '$n g',
    AmountUnit.serving => '$n porsiyon',
    AmountUnit.piece => '$n adet',
  };
}

String _formatCategorySubtitle(FoodItem item) {
  final hasServing = item.per100.defaultServingGrams > 0;
  final calc = hasServing ? foodEntryCalc(item.per100, 1, AmountUnit.serving) : null;
  if (calc is FoodCalcOk) {
    final label = item.servingLabel.isNotEmpty
        ? item.servingLabel
        : '${formatAmount(calc.values.grams)} g';
    return '$label · ${formatInt(calc.values.kcal)} kcal';
  }
  return '100 g · ${formatInt(item.per100.kcalPer100g)} kcal';
}

/// Öğüne yemek ekleme alt penceresi: saat, arama, dünkü öğünü tekrarla, açılır son yedikler,
/// kategori ızgarası ve elle giriş.
Future<AddFoodSheetResult?> showAddFoodSheet(BuildContext context, {required Meal meal}) {
  return showModalBottomSheet<AddFoodSheetResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: mf(context).surface,
    builder: (_) => _AddFoodSheet(meal: meal),
  );
}

class _AddFoodSheet extends ConsumerStatefulWidget {
  const _AddFoodSheet({required this.meal});

  final Meal meal;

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
  bool _recentsExpanded = true;
  bool _showAllRecents = false;
  String? _selectedCategory;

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
    _searchCtrl.dispose();
    super.dispose();
  }

  DateTime get _loggedAt => zonedTimeToUtc(_selectedDate, _minutes, _timeZone);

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

  Future<void> _runQuickWrite(
    Future<void> Function(FoodRepository repo) action,
    String errText,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    final repo = ref.read(foodRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action(repo);
      ref.invalidate(recentFoodsProvider);
      if (mounted) Navigator.of(context).pop(const AddFoodLogged());
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        messenger.showSnackBar(SnackBar(content: Text(errText)));
      }
    }
  }

  Future<void> _repeatYesterday() => _runQuickWrite(
    (repo) => repo.copyMeal(
      from: addDays(_selectedDate, -1),
      to: _selectedDate,
      meal: widget.meal,
      at: _loggedAt,
    ),
    'Öğün tekrarlanamadı. Tekrar dene.',
  );

  Future<void> _quickAddRecent(RecentFood r) => _runQuickWrite((repo) async {
    final item = r.item;
    if (item != null) {
      final calc = foodEntryCalc(item.per100, r.amount, r.unit);
      if (calc is FoodCalcOk) {
        final v = calc.values;
        await repo.add(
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
        return;
      }
      await repo.add(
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
      return;
    }
    final grams = r.unit == AmountUnit.g ? r.amount : (r.amount > 0 ? r.amount * 100 : 100.0);
    await repo.add(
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
  }, 'Yemek eklenemedi. Tekrar dene.');

  Future<void> _quickAddFoodItem(FoodItem item) => _runQuickWrite((repo) async {
    final hasServing = item.per100.defaultServingGrams > 0;
    final unit = hasServing ? AmountUnit.serving : AmountUnit.g;
    final amount = hasServing ? 1.0 : 100.0;
    final calc = foodEntryCalc(item.per100, amount, unit);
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
    await repo.add(
      date: _selectedDate,
      meal: widget.meal,
      loggedAt: _loggedAt,
      item: item,
      name: item.name,
      amount: amount,
      unit: unit,
      grams: grams,
      kcal: kcal,
      protein: protein,
      carb: carb,
      fat: fat,
    );
  }, 'Yemek eklenemedi. Tekrar dene.');

  void _openRecentAmount(RecentFood r) {
    final item = r.item;
    if (item != null) {
      Navigator.of(context).pop(
        AddFoodOpenAmount(
          item: item,
          amount: r.amount,
          unit: r.unit,
          meal: widget.meal,
          date: _selectedDate,
          loggedAt: _loggedAt,
        ),
      );
      return;
    }
    Navigator.of(context).pop(
      AddFoodOpenManual(
        meal: widget.meal,
        date: _selectedDate,
        loggedAt: _loggedAt,
        initialName: r.name,
        initialGrams: r.unit == AmountUnit.g ? r.amount : null,
        initialKcal: r.kcal,
      ),
    );
  }

  void _openFoodItemAmount(FoodItem item) {
    Navigator.of(context).pop(
      AddFoodOpenAmount(
        item: item,
        amount: 100,
        unit: AmountUnit.g,
        meal: widget.meal,
        date: _selectedDate,
        loggedAt: _loggedAt,
      ),
    );
  }

  void _openManual() {
    Navigator.of(context)
        .pop(AddFoodOpenManual(meal: widget.meal, date: _selectedDate, loggedAt: _loggedAt));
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
                  ? _SearchResultsBody(query: query, onSelect: _openFoodItemAmount)
                  : _selectedCategory != null
                  ? _CategoryFoodsBody(
                      category: _selectedCategory!,
                      busy: _busy,
                      onBack: () => setState(() => _selectedCategory = null),
                      onSelect: _openFoodItemAmount,
                      onQuickAdd: _quickAddFoodItem,
                    )
                  : _DefaultSheetBody(
                      meal: widget.meal,
                      yesterdayMealFuture: _yesterdayMeal,
                      busy: _busy,
                      recentsExpanded: _recentsExpanded,
                      showAllRecents: _showAllRecents,
                      onToggleRecents: () => setState(() => _recentsExpanded = !_recentsExpanded),
                      onShowAllRecents: () => setState(() => _showAllRecents = true),
                      onRepeatYesterday: _repeatYesterday,
                      onTapRecent: _openRecentAmount,
                      onQuickAddRecent: _quickAddRecent,
                      onSelectCategory: (cat) => setState(() => _selectedCategory = cat),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: TextButton(
                key: const Key('manual-food-link'),
                onPressed: _busy ? null : _openManual,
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
    required this.busy,
    required this.recentsExpanded,
    required this.showAllRecents,
    required this.onToggleRecents,
    required this.onShowAllRecents,
    required this.onRepeatYesterday,
    required this.onTapRecent,
    required this.onQuickAddRecent,
    required this.onSelectCategory,
  });

  final Meal meal;
  final Future<List<LoggedFood>> yesterdayMealFuture;
  final bool busy;
  final bool recentsExpanded;
  final bool showAllRecents;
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
                onTap: busy ? null : onRepeatYesterday,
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
              _FoodActionRow(
                rowKey: Key('recent-food-$i'),
                addKey: Key('recent-add-$i'),
                title: recents[i].name,
                subtitle: '${_formatRecentAmount(recents[i])} · ${formatInt(recents[i].kcal)} kcal',
                quickAddLabel: '${recents[i].name} hızlı ekle',
                busy: busy,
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
    required this.onBack,
    required this.onSelect,
    required this.onQuickAdd,
  });

  final String category;
  final bool busy;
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
                    return _FoodActionRow(
                      rowKey: Key('category-food-$i'),
                      addKey: Key('category-add-$i'),
                      title: item.name,
                      subtitle: _formatCategorySubtitle(item),
                      quickAddLabel: '${item.name} hızlı ekle',
                      busy: busy,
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

class _RepeatMealCard extends StatelessWidget {
  const _RepeatMealCard({required this.meal, required this.entries, required this.onTap});

  final Meal meal;
  final List<LoggedFood> entries;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final totalKcal = entries.fold<double>(0, (s, e) => s + e.kcal);
    final summary = [for (final e in entries) '${e.name} ${formatEntryAmount(e)}'].join(' · ');

    return Semantics(
      button: true,
      label: 'Dünkü ${mealAccusative[meal]} tekrarla, ${formatInt(totalKcal)} kilokalori',
      excludeSemantics: true,
      child: InkWell(
        key: const Key('repeat-yesterday-meal'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(t.radius * 0.8),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(color: t.border),
            borderRadius: BorderRadius.circular(t.radius * 0.8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.replay, size: 16, color: t.text),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Dünkü ${mealAccusative[meal]} tekrarla',
                      style: TextStyle(color: t.text, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    formatInt(totalKcal),
                    style: TextStyle(
                      color: t.text,
                      fontFamily: t.numberFont,
                      fontSize: 16,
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

class _FoodActionRow extends StatelessWidget {
  const _FoodActionRow({
    required this.rowKey,
    required this.addKey,
    required this.title,
    required this.subtitle,
    required this.quickAddLabel,
    required this.busy,
    required this.onTap,
    required this.onQuickAdd,
  });

  final Key rowKey;
  final Key addKey;
  final String title;
  final String subtitle;
  final String quickAddLabel;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onQuickAdd;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border.withValues(alpha: 0.5))),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: rowKey,
              onTap: busy ? null : onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        style: TextStyle(color: t.text, fontSize: 14, fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 2),
                      Text(subtitle, style: TextStyle(color: t.textMuted, fontSize: 12)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: quickAddLabel,
            excludeSemantics: true,
            child: IconButton(
              key: addKey,
              onPressed: busy ? null : onQuickAdd,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              padding: EdgeInsets.zero,
              icon: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: t.border),
                ),
                child: Icon(Icons.add, size: 18, color: t.text),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchResultsBody extends ConsumerWidget {
  const _SearchResultsBody({required this.query, required this.onSelect});

  final String query;
  final ValueChanged<FoodItem> onSelect;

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
        return InkWell(
          key: Key('search-food-$i'),
          onTap: () => onSelect(item),
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: t.border.withValues(alpha: 0.5))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  item.name,
                  style: TextStyle(color: t.text, fontSize: 14, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  '100 g · ${formatInt(item.per100.kcalPer100g)} kcal',
                  style: TextStyle(color: t.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
