# Maket heykel + dambıl etiketi: Uygulama planı

> **Ajanlar için:** Kodu Antigravity (`agy`) yazar; Claude her görevden sonra `dart format --line-length 100`, `flutter analyze`, `flutter test` ve (Görev 1-2) telefonda ekran görüntüsüyle inceler. Adımlar `- [ ]` ile izlenir.

**Amaç:** Mono temada da heykel (glow) maketi; heykelde kas biçimini koruyan boyama ve yumuşak bölge kenarları; dambıl/kettlebell ağırlığında "tek dambıl" etiketi.

**Mimari:** Stil seçimi `MfTheme.bodyMapStyle` (tek satır). Boyama yalnızca `shaders/body_map.frag` içindeki `glow()` ve yardımcıları. Etiket metni saf Dart (`lib/domain/weight_step.dart`), gösterim `ValueStepper`.

**Teknoloji:** Flutter 3.50 / Dart 3.14, Riverpod 3, Flutter runtime effect (GLSL 460).

**Spec:** `docs/superpowers/specs/2026-11-28-maket-heykel-ve-dambil-design.md`

## Genel kısıtlar
- Ekran metinleri Türkçe; satır genişliği 100.
- `lib/domain` Flutter içe aktarmaz; `lib/ui` `lib/data` içe aktarmaz.
- Shader uniform sırası ve sayısı değişmez (`_BodyMapPainter.paint` ile birebir); yeni uniform eklenmez. `dots()` yoluna dokunulmaz (artık kullanılmasa da kalır; nokta modeli deney dalında).
- Seçim davranışı (dokununca bölge vurgusu, kenar çizgisi, `uPulse` nabzı) ve açık zeminde siluet kenarı/gölgesi korunur.
- Veri, öneri ve rekor hesapları değişmez.

## İnceleme odağı
1. **Seviye 0 bölge:** hiç çalışılmamış bölge taş gibi görünür, renk sızmaz (komşu ortalamasında kenardan hafif geçiş dışında).
2. **Seviye farkı:** seviye 1 (0,5–3,5) ile seviye 3 (10+) yan yana ayırt edilir; lejanttaki üç ton ile tutarlı.
3. **Açık tema:** vurgulu bölge gölgeli görünür, düz leke değil; siluet zeminden ayrılır.
4. **Seçim:** seçili bölgenin kenar çizgisi ve nabzı yumuşatma sonrası da görünür.
5. **Bodyweight / barbell hareketi:** "tek dambıl" etiketi çıkmaz.

---

### Görev 1: Mono'da heykel modeli

**Dosyalar:**
- Değiştir: `lib/ui/theme/mf_theme.dart:127` (`bodyMapStyle: mono ? BodyMapStyle.dots : BodyMapStyle.glow` → her iki aile `glow`)
- Değiştir: `lib/ui/training/body_map_legend.dart` (lejant `mono` dalı: işaret heykel stiliyle aynı kare; Mono'nun metin stili korunur)
- Test: `test/ui/components/body_map_test.dart:138-143`

- [ ] **Adım 1: Testi güncelle.** `expect(mono.bodyMapStyle, BodyMapStyle.glow)`; `mono.copyWith().bodyMapStyle == glow`. `copyWith(bodyMapStyle: dots)` ve `lerp` testleri enum'un hâlâ çalıştığını gösterecek şekilde dots↔glow ile kalır. Lejant testi varsa (grep `BodyMapLegend` test/) Mono'da kare işaret beklentisine çevrilir.
- [ ] **Adım 2: Çalıştır, başarısız olsun.** `flutter test test/ui/components/body_map_test.dart`
- [ ] **Adım 3: Uygula.**
- [ ] **Adım 4: Geçsin.** `flutter test` + `flutter analyze`.
- [ ] **Adım 5: Commit.** `feat(training): Mono temada heykel maketi`

### Görev 2: Heykelde kas biçimini koruyan boyama + yumuşak kenar

**Dosyalar:**
- Değiştir: `shaders/body_map.frag` (`glow()`, `emission()`; gerekirse yeni yardımcı `float levelSmooth(vec2 uv)`)

Kurallar:
- `levelSmooth(uv)`: `uv` çevresinde 1 doku pikseli aralıklı 3×3 komşulukta `regionId` → `levelK` ortalaması (kimlik 15 = boş komşu sayılmaz; hiç dolu komşu yoksa 0). `glow()` içindeki `t = levelK(id)` bunun yerine kullanılır. Seçim kenarı mantığı (`selectedOf`) değişmez.
- Boyama: `stone` hesabı aynı kalır (deri/taş). Vurgulu renk taşın ışığını korur: `lit = uAccent.rgb * tonu(lum)` ki `tonu` gölgede ~0,35, ışıkta ~1,05 (+ en parlak yerde hafif beyaza kayma, açık temada ≤ 0,18). Karışım `m = t` (eski `min(1, t*1.6)` doygunluğu kaldırılır): seviye 1 ≈ %33 renk, seviye 3 tam renk.
- Açık temada (`uLight`) vurgulu bölge en koyu gölgede bile `uRim`'den koyu olmaz; kenar ve gölge kodu aynı.
- Değerler telefonda 4 temada (Mono/Canlı × açık/koyu) ekran görüntüsüyle ayarlanır; Claude ayarlar.

- [ ] **Adım 1: Uygula** (shader test edilemez; mevcut `test/ui/components/body_map_test.dart` shader'sız yoldan geçmeye devam eder).
- [ ] **Adım 2: Doğrula.** `flutter test` + `flutter analyze`; APK (`flutter build apk --debug --dart-define-from-file=env.json`), telefonda 4 tema ekran görüntüsü; İnceleme odağı 1-4.
- [ ] **Adım 3: Commit.** `feat(training): heykel maketinde kas gölgesi ve yumuşak bölge kenarı`

### Görev 3: "tek dambıl" etiketi

**Dosyalar:**
- Değiştir: `lib/domain/weight_step.dart` (yeni fonksiyon)
- Değiştir: `lib/ui/training/focus_steppers.dart` (`ValueStepper`'a `String? hint`)
- Değiştir: `lib/ui/training/focus_screen.dart` (~536, ağırlık `ValueStepper`'ına `hint`)
- Test: `test/domain/weight_step_test.dart`, `test/ui/training/focus_screen_test.dart`

**Arayüzler:**
- Üretir: `String? perImplementLabel(String equipment)` → `'dumbbell'` → `'tek dambıl'`, `'kettlebell'` → `'tek kettlebell'`, diğer → `null`.
- `ValueStepper({..., String? hint})`: doluysa değer satırının altında, `t.textMuted`, 12 pt, ortalı tek satır. Ekran okuyucu etiketine eklenir (ör. `'ağırlık, tek dambıl'`).

- [ ] **Adım 1: Başarısız testler.** `perImplementLabel('dumbbell') == 'tek dambıl'`, `('kettlebell') == 'tek kettlebell'`, `('barbell')` ve `('bodyweight')` null. Widget: dambıl hareketi açıkken `find.text('tek dambıl')` bir kez; barbell hareketinde yok.
- [ ] **Adım 2: Çalıştır, başarısız olsun.** `flutter test test/domain/weight_step_test.dart test/ui/training/focus_screen_test.dart`
- [ ] **Adım 3: Uygula.**
- [ ] **Adım 4: Geçsin.** `flutter test` + `flutter analyze`.
- [ ] **Adım 5: Commit.** `feat(training): dambıl ağırlığında tek dambıl etiketi`

### Görev 4: Durunca keskin kare (2026-11-28 eki, kullanıcı A seçeneğini seçti)

Neden: figür büyüyünce 360×720 kareler "144p gibi" bulanık. Döndürürken düşük çözünürlüklü 72 kare kalır; dönüş durunca o açının 720×1440 karesi yüklenip yerine geçer. Bellekte en çok bir keskin kare (~4 MB).

**Dosyalar:**
- Varlık: `assets/body_map_hd/` (`build_body_map.py --height 1440 --out assets/body_map_hd`; shade_NNN.webp, id_NNN.png, manifest.json). `pubspec.yaml` assets listesine eklenir.
- Değiştir: `lib/ui/components/body_map/body_map_frames.dart`
- Değiştir: `lib/ui/components/body_map/body_map.dart`

**Arayüzler:**
- `BodyMapFrames.loadHd(AssetBundle bundle, int frame) → Future<ui.Image>`: `assets/body_map_hd/manifest.json`'dan boyut; aynı paketleme (`_packInIsolate`, `_fromPixels`). Ortak çözme/piksel yardımcıları tekrar edilmez (üst düzey özel fonksiyonlara çıkarılır).
- `BodyMapState`: `_hd` (ui.Image?), `_hdFrame` (int), `Timer? _hdTimer`, istek sayacı. Kare değişince ve kareler yüklenince 150 ms gecikmeli (debounce) yükleme. Yanıt geldiğinde widget kapanmışsa, istek eskiyse ya da kare değiştiyse görüntü hemen `dispose`. Yeni keskin kare gelince eskisi `dispose`. Maket görünmez olunca (kareler bırakılırken) ve `dispose`'da keskin kare bırakılır, zamanlayıcı iptal.
- Painter ve shader'sız yol (`RawImage`): `_hdFrame == _frame` ise keskin kare, değilse `frames.images[_frame]`. `shouldRepaint` görüntü değişimini de karşılaştırır. Bölge seçimi (`regionAt`) düşük çözünürlük tablosunu kullanmaya devam eder.
- Yükleme hata verirse (ör. testte varlık yok) sessizce düşük çözünürlükte kalınır.

- [ ] **Adım 1: Uygula.** Mevcut testler değişmeden geçer.
- [ ] **Adım 2: Doğrula.** `flutter test` + `flutter analyze`; telefonda durağan karede keskinlik, döndürürken akıcılık, logcat'te hata yok.
- [ ] **Adım 3: Commit.** `feat(training): maket durunca keskin kare`
