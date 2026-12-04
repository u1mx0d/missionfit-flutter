import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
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
import '../components/mf_button.dart';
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

String? _favoriteKey(FoodItem? item) {
  if (item == null) return null;
  if (item.foodId != null) return item.foodId;
  if (item.customFoodId != null) return 'c:${item.customFoodId}';
  return null;
}

/// Öğüne yemek ekleme alt penceresi: saat, arama, dünkü öğünü tekrarla, açılır son yedikler,
/// kategori ızgarası ve elle giriş. Her kapanış yolunda oturumda eklenen kayıtları döner.
Future<AddFoodSession> showAddFoodSheet(BuildContext context, {required Meal meal}) async {
  final added = <LoggedFood>[];
  await showModalBottomSheet<void>(
    context: context,
    // Kök navigatörde: kabuğun yüzen alt barı pencerenin üstünde kalıp alttaki
    // "Elle gir"i ve listenin son satırını örtmesin.
    useRootNavigator: true,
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

  // Debounce edilmiş arama ve gecikmeli cevap koruması.
  Timer? _searchDebounce;
  int _searchRequestId = 0;
  String? _activeSearchQuery;
  bool _searchLoading = false;
  bool _searchError = false;
  List<FoodItem>? _lastSearchResults;
  VoidCallback? _cancelSearchSub;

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
    _searchDebounce?.cancel();
    _cancelSearchSub?.call();
    _cancelSearchSub = null;
    for (final timer in _justAddedTimers.values) {
      timer.cancel();
    }
    _justAddedTimers.clear();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) {
      _searchDebounce?.cancel();
      _searchDebounce = null;
      _cancelSearchSub?.call();
      _cancelSearchSub = null;
      _searchRequestId++;
      if (_activeSearchQuery != null ||
          _searchLoading ||
          _searchError ||
          _lastSearchResults != null) {
        setState(() {
          _activeSearchQuery = null;
          _searchLoading = false;
          _searchError = false;
          _lastSearchResults = null;
        });
      }
      return;
    }
    if (q == _activeSearchQuery && (_searchLoading || _lastSearchResults != null)) {
      return;
    }
    _searchDebounce?.cancel();
    _cancelSearchSub?.call();
    _cancelSearchSub = null;
    final requestId = ++_searchRequestId;
    setState(() {
      _activeSearchQuery = q;
      _searchLoading = true;
      _searchError = false;
    });
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (!mounted || requestId != _searchRequestId) return;
      _startSearch(q, requestId);
    });
  }

  void _startSearch(String query, int requestId) {
    _cancelSearchSub?.call();
    final sub = ref.listenManual<AsyncValue<List<FoodItem>>>(foodSearchProvider(query), (
      prev,
      next,
    ) {
      if (!mounted || requestId != _searchRequestId) return;
      if (next.hasValue) {
        setState(() {
          _lastSearchResults = next.requireValue;
          _searchLoading = next.isLoading;
          _searchError = false;
        });
      } else if (next.hasError) {
        setState(() {
          _searchLoading = next.isLoading;
          _searchError = !next.isLoading;
        });
      } else if (!_searchLoading) {
        setState(() => _searchLoading = true);
      }
    }, fireImmediately: true);
    _cancelSearchSub = sub.close;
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
    // Pencere kök navigatörde; ekran da onun üstünde, aynı navigatörde açılır.
    final result = await Navigator.of(context, rootNavigator: true).push<FoodAmountResult>(
      MaterialPageRoute<FoodAmountResult>(builder: (_) => FoodAmountScreen(args: args)),
    );
    if (!mounted) return;
    if (result is FoodAmountSaved && result.entry != null) {
      setState(() => widget.added.add(result.entry!));
    }
  }

  Future<void> _pushManual(ManualFoodArgs args) async {
    if (_busy) return;
    final entry = await Navigator.of(
      context,
      rootNavigator: true,
    ).push<LoggedFood>(MaterialPageRoute<LoggedFood>(builder: (_) => ManualFoodScreen(args: args)));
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

  void _openManual({String? initialName}) {
    unawaited(
      _pushManual(
        ManualFoodArgs(
          meal: widget.meal,
          date: _selectedDate,
          loggedAt: _loggedAt,
          initialName: initialName,
        ),
      ),
    );
  }

  Future<void> _setFavorite(FoodItem item, {required bool favorite}) async {
    final repo = ref.read(foodRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repo.setFavorite(item, favorite: favorite);
      if (mounted) ref.invalidate(favoriteFoodsProvider);
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Favori güncellenemedi. Tekrar dene.')),
        );
      }
    }
  }

  Future<void> _showFavoriteMenu(FoodItem item) async {
    final key = _favoriteKey(item);
    if (key == null || _busy) return;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: mf(context).surface,
      builder: (sheetCtx) => Consumer(
        builder: (ctx, sheetRef, _) {
          final t = mf(ctx);
          final favAsync = sheetRef.watch(isFavoriteProvider(key));
          final favs = sheetRef.watch(favoriteFoodsProvider).value;
          final isFav = favAsync.value ?? (favs?.any((r) => _favoriteKey(r.item) == key) ?? false);
          return SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  key: const Key('favorite-menu-toggle'),
                  leading: Icon(
                    isFav ? Icons.star : Icons.star_border,
                    color: isFav ? t.accent : t.text,
                  ),
                  title: Text(
                    isFav ? 'Favorilerden çıkar' : 'Favorilere ekle',
                    style: TextStyle(color: t.text, fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                  minTileHeight: 52,
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    await _setFavorite(item, favorite: !isFav);
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final query = _searchCtrl.text.trim();
    final h = MediaQuery.sizeOf(context).height;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final topPadding = math.max(
      MediaQuery.paddingOf(context).top,
      MediaQuery.viewPaddingOf(context).top,
    );
    final sheetHeight = math.max(0.0, math.min(h * 0.82, h - viewInsets.bottom - topPadding - 8));

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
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
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.schedule, size: 18),
                        const SizedBox(width: 6),
                        Text(formatMinutesAsTime(_minutes)),
                      ],
                    ),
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
                onChanged: (_) => _onSearchChanged(),
                decoration: InputDecoration(
                  hintText: 'Yemek ara…',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _searchCtrl.clear();
                            _onSearchChanged();
                          },
                          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                          icon: const Icon(Icons.close),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                height: 2,
                child: query.isNotEmpty && _searchLoading
                    ? LinearProgressIndicator(
                        key: const Key('search-progress'),
                        minHeight: 2,
                        color: t.accent,
                        backgroundColor: t.surfaceMuted,
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: query.isNotEmpty
                  ? _SearchResultsBody(
                      query: query,
                      results: _lastSearchResults,
                      loading: _searchLoading,
                      hasError: _searchError,
                      busy: _busy,
                      isJustAdded: _isItemJustAdded,
                      onSelect: _openFoodItemAmount,
                      onQuickAdd: _quickAddFoodItem,
                      onLongPress: _showFavoriteMenu,
                      onManualWithName: (name) => _openManual(initialName: name),
                    )
                  : _selectedCategory != null
                  ? _CategoryFoodsBody(
                      category: _selectedCategory!,
                      busy: _busy,
                      isJustAdded: _isItemJustAdded,
                      onBack: () => setState(() => _selectedCategory = null),
                      onSelect: _openFoodItemAmount,
                      onQuickAdd: _quickAddFoodItem,
                      onLongPress: _showFavoriteMenu,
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
                      onLongPressItem: _showFavoriteMenu,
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
    required this.onLongPressItem,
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
  final ValueChanged<FoodItem> onLongPressItem;
  final ValueChanged<String> onSelectCategory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final favorites = ref.watch(favoriteFoodsProvider).value ?? const <RecentFood>[];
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
        if (favorites.isNotEmpty) ...[
          Text(
            'Favoriler',
            style: TextStyle(color: t.text, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < favorites.length; i++)
            FoodRow(
              rowKey: Key('favorite-food-$i'),
              addKey: Key('favorite-add-$i'),
              title: favorites[i].name,
              subtitle:
                  '${portionLabel(favorites[i].item, favorites[i].amount, favorites[i].unit)} · ${formatInt(favorites[i].kcal)} kcal',
              quickAddLabel: '${favorites[i].name} hızlı ekle',
              busy: busy,
              justAdded: isJustAdded(favorites[i]),
              onTap: () => onTapRecent(favorites[i]),
              onQuickAdd: () => onQuickAddRecent(favorites[i]),
              onLongPress: _favoriteKey(favorites[i].item) != null
                  ? () => onLongPressItem(favorites[i].item!)
                  : null,
            ),
          const SizedBox(height: 12),
        ],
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
                onLongPress: _favoriteKey(recents[i].item) != null
                    ? () => onLongPressItem(recents[i].item!)
                    : null,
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
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('food-category-other'),
            onPressed: () => onSelectCategory('other'),
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: t.textMuted,
            ),
            child: const Text('Diğer'),
          ),
        ),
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
      itemCount: foodCategoryGridOrder.length,
      itemBuilder: (context, i) {
        final category = foodCategoryGridOrder[i];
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
                          fontSize: 12,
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
    required this.onLongPress,
  });

  final String category;
  final bool busy;
  final bool Function(FoodItem) isJustAdded;
  final VoidCallback onBack;
  final ValueChanged<FoodItem> onSelect;
  final ValueChanged<FoodItem> onQuickAdd;
  final ValueChanged<FoodItem> onLongPress;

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
                      onLongPress: _favoriteKey(item) != null ? () => onLongPress(item) : null,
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
      // Altta telefonun hareket çubuğu / gezinme alanı kadar boşluk.
      padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.paddingOf(context).bottom),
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

class _SearchResultsBody extends StatelessWidget {
  const _SearchResultsBody({
    required this.query,
    required this.results,
    required this.loading,
    required this.hasError,
    required this.busy,
    required this.isJustAdded,
    required this.onSelect,
    required this.onQuickAdd,
    required this.onLongPress,
    required this.onManualWithName,
  });

  final String query;
  final List<FoodItem>? results;
  final bool loading;
  final bool hasError;
  final bool busy;
  final bool Function(FoodItem) isJustAdded;
  final ValueChanged<FoodItem> onSelect;
  final ValueChanged<FoodItem> onQuickAdd;
  final ValueChanged<FoodItem> onLongPress;
  final ValueChanged<String> onManualWithName;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    if (hasError) {
      return Center(
        child: Text('Arama yapılamadı.', style: TextStyle(color: t.textMuted, fontSize: 14)),
      );
    }
    final items = results;
    if (items == null) {
      return const SizedBox.shrink();
    }
    if (items.isEmpty) {
      if (loading) return const SizedBox.shrink();
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '"$query" bulunamadı.',
                textAlign: TextAlign.center,
                style: TextStyle(color: t.textMuted, fontSize: 14),
              ),
              const SizedBox(height: 16),
              MfButton(
                key: const Key('search-manual-add'),
                label: 'Elle ekle: "$query"',
                onPressed: busy ? null : () => onManualWithName(query),
              ),
            ],
          ),
        ),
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
          onLongPress: _favoriteKey(item) != null ? () => onLongPress(item) : null,
        );
      },
    );
  }
}
