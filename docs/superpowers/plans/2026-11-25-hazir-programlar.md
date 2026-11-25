# Hazır programlar listesinin sadeleştirilmesi — Uygulama planı

**Amaç:** Antrenman sekmesinin altındaki "Hazır programlar" okunması kolay hâle gelir. Liste seviyeye göre gruplanır, her satırda yalnızca ad ve hareket sayısı olur. Dokununca alt pencere açılır ve açıklamayı, hareket listesini ve "Başlat" düğmesini gösterir. Yanlışlıkla dokununca antrenman başlamaz.

**Kullanıcının seçimi (2026-11-25):** "Seviyeye göre grup" düzeni.

## Kısıtlar

- Metinler Türkçe. `lib/ui` → `lib/data` içe aktarmaz. Veri modelleri `lib/app/workout_providers.dart` `export` satırından açılır.
- Tema değerleri `mf(context)` ile okunur (`t.text`, `t.textMuted`, `t.border`, `t.family == ThemeFamily.mono`). Mono temada başlıklar `turkishUpper` ile büyük harf yazılır. Bu kalıp `training_screen.dart` içinde mevcut, ona uyulur.
- Dokunma alanı en az 48 dp. Her satırın `Semantics` etiketi korunur ve "Ayrıntılar" olarak güncellenir.
- Sunucu şeması değişmez. `dart format --line-length 100`. `flutter analyze` hatasız, `flutter test` tümüyle geçer.
- Commit: `feat(training): hazır programlar seviyeye göre gruplu ve ayrıntı penceresi`. Sonunda boş satır ve `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Push yapılmaz.

## Değişiklikler

### 1. Veri: program ayrıntısı

- `lib/data/workout/workout_queries.dart`:
  ```dart
  class TemplateExerciseLine {
    const TemplateExerciseLine({required this.nameTr, required this.sets, this.reps, this.durationSeconds});
    final String nameTr;
    final int sets;
    final int? reps;
    final int? durationSeconds;
  }
  /// Programın hareketleri (`orderIndex` sırasıyla), katalog adlarıyla.
  Future<List<TemplateExerciseLine>> templateExercises(String templateId);
  ```
  Join kalıbı `templatePlan` ile aynı.
- `lib/app/workout_providers.dart`: `TemplateExerciseLine` export'a eklenir.
  `final templateExercisesProvider = FutureProvider.autoDispose.family<List<TemplateExerciseLine>, String>(...)`.

### 2. Liste (`_Templates`, `lib/ui/training/training_screen.dart`)

- Başlık `Hazır programlar` kalır. Programlar `level` sırasıyla gruplanır: `beginner` → `Başlangıç`, `intermediate` → `Orta`, `advanced` → `İleri`. Bilinmeyen seviye en sona, ham değerle gruplanır. Grup içinde gelen sıra (`sortOrder`) korunur. Boş grup çizilmez.
- Grup başlığı küçük, soluk (`t.textMuted`, 12 pt, harf aralığı 1.2), Mono'da büyük harf.
- Satır: solda ad (`t.text`, 16 pt, w600), sağda `'<n> hareket'` (`t.textMuted`, 13 pt) ve `Icons.chevron_right_rounded`. Açıklama listede **gösterilmez**.
- Ad gösterilirken sondaki seviye parantezi atılır: `'Full Body (Başlangıç)'` → `'Full Body'`, `'Kuvvet (İleri)'` → `'Kuvvet'`. Bu, yalnızca parantez içi o programın seviye etiketiyle aynıysa yapılır. Saf yardımcı `String displayTemplateName(String nameTr, String levelLabel)` `lib/domain/format.dart` sonuna eklenir ve birim testi `test/domain/format_test.dart`'a yazılır.
- Satıra dokunmak antrenmanı **başlatmaz**, `showTemplateSheet` açar.
- Yükleniyor, hata ve boş durumları aynen kalır.

### 3. Alt pencere (`lib/ui/training/template_sheet.dart`, yeni)

```dart
/// Programın ayrıntısı; "Başlat"a basılırsa true.
Future<bool> showTemplateSheet(BuildContext context, TemplateOption tpl, String levelLabel);
```
- `showModalBottomSheet`. Kalıp için `focus_sheets.dart` içindeki `showExerciseList`'e bak: `isScrollControlled`, `SafeArea` ve tema renkleri.
- İçerik sırası:
  1. `displayTemplateName` sonucu (20 pt, kalın).
  2. `'<seviye> · <n> hareket'` (soluk).
  3. Açıklama (boş değilse), 15 pt, `t.text`, satır yüksekliği 1.4.
  4. `templateExercisesProvider` listesi: her satırda ad ve sağda `'3 × 10'` (reps) ya da `'3 × 30 sn'` (duration, `formatSeconds`). İkisi de yoksa `'3 set'`. Yüklenirken küçük gösterge. Hata durumunda `'Hareketler yüklenemedi.'`.
  5. Tam genişlikte `FilledButton` `'Başlat'` (yükseklik 52). Basılınca pencere `true` ile kapanır.
- Hareket listesi uzunsa pencerenin içi kayar, `Başlat` altta sabit kalır.
- `_Templates`'te `onStart(tpl)` yalnızca `await showTemplateSheet(...) == true` ise çağrılır.

## Testler

- `test/domain/format_test.dart`: `displayTemplateName('Full Body (Başlangıç)', 'Başlangıç') == 'Full Body'`, `('Göğüs - Triceps', 'Orta') == 'Göğüs - Triceps'`, `('X (Başka)', 'Orta') == 'X (Başka)'`.
- `test/ui/training/training_screen_test.dart` (mevcut `_templates`/`templatePlan` sahteleriyle; sahte `WorkoutQueries`'e `templateExercises` eklenir):
  - Seviye başlıkları görünür, açıklama metni listede görünmez.
  - Satıra dokununca pencere açılır, açıklama ve hareket satırı (`'3 × 10'`) görünür, **antrenman başlamaz** (`starts` boş).
  - `Başlat`'a basınca `starts` tek çağrı içerir ve `templateId` doğrudur.
  - Pencere aşağı kaydırılıp kapatılınca başlamaz.
  - Mevcut hazır program testleri yeni akışa göre güncellenir: doğrudan başlatma beklentisi önce pencereyi açıp `Başlat`'a basacak şekilde değişir.
