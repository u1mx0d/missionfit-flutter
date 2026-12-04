# Antrenman UX düzeltmeleri: tasarım

Tarih: 2026-12-04. Kaynak: ui-ux-pro-max denetimi (10 madde, konuşmada listelendi).
Kullanıcı: "Antrenman sekmesini yap, sonra hepsini denerim." Önceki kural: en optimal seçeneklerle,
gerekirse tasarım skill'e göre değişir. Aşağıdaki kararların hepsi **Claude'un kararı**; kullanıcı
telefonda denerken düzeltebilir.

## Amaç ve neden

Odak modu (set girişi, dinlenme, rekor) iyi durumda. Sorun sekmenin girişinde: ana iş olan
"antrenmana başla / dünkünü tekrarla" ilk ekranda yok, hareket seçimi boş açılıyor, seçilenler
görünmüyor, yanlış eklenen hareket çıkarılamıyor. Hedef: **sekmeye girip 1-2 dokunuşla antrenmana
başlamak** ve antrenman planını antrenman sırasında düzeltebilmek.

## Senaryolar (dokunuş sayısı: bugün → yeni)

| Senaryo | Bugün | Yeni |
|---|---|---|
| Son antrenmanı tekrarla | sekme → ~2 ekran kaydır → Tekrarla (≥3 hareket) | sekme → Tekrarla (1 dokunuş) |
| 4 hareketlik yeni antrenman (2 bölge) | kaydır → Başla → bölge → 2 seç → bölge → 2 seç → başla (seçilenler görünmez) | Başla → son yaptıkların listesinden 4 seç (bölge gerekmez) → başla; seçilenler altta görünür |
| Yanlış eklenen hareketi çıkar | mümkün değil | liste → hareketin yanındaki çıkar (2 dokunuş) |
| Hareket sırasını değiştir | mümkün değil | liste → sürükle (ya da yukarı/aşağı düğmesi) |
| Katalogda olmayan hareket | "Hareket bulunamadı." çıkmaz | arama ipucu + bölgeye göz at (kendi hareketi: hedef dışı, aşağıda) |
| Hazır programla başla | ~3 ekran kaydır | sekmede "Programlar" satırı → pencere |

## Hedefler

1. Sekme açılınca "Antrenmana başla" ve son antrenmanı tekrarlama ilk ekranda, kaydırmadan görünür.
2. Hareket seçme ekranı varsayılan olarak **son yaptığın hareketleri** gösterir.
3. Seçilen hareketler ekranda görünür, tek dokunuşla çıkarılır; sıra = seçim sırası.
4. Antrenman sırasında hareket **çıkarılabilir** (henüz set yoksa) ve **sıralanabilir**.
5. Hareket araması titremez, yalnızca son sorgunun sonucu görünür (Kalori'deki çözüm).
6. Antrenman ekranlarında metin en az 12 pt.

## Hedef dışı

- **Kendi hareketini oluşturma** (sunucuda yeni tablo + RLS + senkron gerektirir; ayrı iş). Çıkmaz
  sokak yine de kapanır: sonuç yoksa ipucu + bölge çipleri.
- Odak modu ve dinlenme ekranının yeniden tasarımı (iyi durumda).
- Sunucu şeması değişikliği.

## Anti-hedefler

- Maketi (heykel) kaldırmak ya da küçültüp anlamsız hale getirmek: kullanıcının sevdiği öğe; yalnızca
  sırası değişir.
- Yüzen alt barla çakışan ikinci bir sabit alt buton.
- Set verisi olan bir hareketi sessizce silmek.

## Kontrol listesi (ui-ux-pro-max pro-rules)

- Dokunma alanı ≥ 48 dp (odak modu zaten uyuyor; yeni çipler/düğmeler de).
- Metin ≥ 12 pt; kontrast tokenları Kalori'de doğrulandı (aynı paletler).
- Boş / yükleniyor / hata durumları: hareket seçiminde boş durum artık "son yaptıkların" ya da (hiç
  geçmiş yoksa) bölge çipleri + ipucu.
- Sürükleme tek yol değil: sıralamada yukarı/aşağı düğmeleri de var.
- Azaltılmış hareket: yeni animasyon yok.

## Yaklaşımlar (sekme düzeni)

| | Düzen | Artı | Eksi |
|---|---|---|---|
| **A · Başlat bloğu üstte (seçildi)** | Süren antrenman kartı ya da başlat bloğu → Bu hafta + maket → bölgeler → programlar | Ana iş ilk ekranda; maket aynı boyutta kalır | Maket bir blok aşağı iner |
| B · Maket küçülür (%35) | Maket üstte ama küçük, CTA görünür | Görsel kimlik üstte | Heykel küçülünce kas seçimi zorlaşır |
| C · Sabit alt CTA | Maket üstte, CTA altta sabit | Hiçbir şey yer değiştirmez | Yüzen alt barla çakışır (anti-hedef) |

## Tasarım

### 1. Antrenman sekmesi (training_screen)

Yeni sıra:
1. Süren antrenman varsa mevcut "Süren antrenman" kartı (değişmez).
2. Yoksa **başlat bloğu**:
   ```
   ┌─────────────────────────────────────┐
   │ [      Antrenmana başla      ]      │  FocusCta
   │ ↻ İtme günü · 5 hareket · dün [Tekrarla] │  son antrenman (varsa)
   │ ▤ Hazır programlar                 › │  pencereyi açar
   └─────────────────────────────────────┘
   ```
   Son antrenman satırı yalnızca en son 1 antrenman (bugünkü `recent` sorgusunun ilki).
   "Hazır programlar" satırı, bugün sayfa dibinde duran program listesini alttan açılan pencerede
   gösterir (mevcut gruplama ve ayrıntı penceresi aynen).
3. "Bu hafta" başlığı + maket + açıklama + bölge listesi (aynı).
4. Sayfa dibinde "Son antrenmanlar" (3 kayıt, mevcut) kalır; "Hazır programlar" bölümü dipten kalkar.
5. Maket ipucu ("Çevirmek için sürükle · kasa dokun"): kullanıcı maketi bir kez döndürünce ya da
   kasa dokununca kalıcı olarak gizlenir (`shared_preferences` anahtarı `bodyMapHintSeen`).

### 2. Hareket seçme ekranı (start_workout_screen)

- Varsayılan (bölge seçili değil, arama boş): **"Son yaptıkların"** başlığıyla son yapılan en çok 15
  hareket (son yapılma tarihine göre). Geçmiş hiç yoksa bugünkü ipucu + bölge çipleri.
- Bölge çipine dokununca bugünkü bölge listesi (Yaptıkların / Katalog). Aynı çipe tekrar dokununca
  varsayılan görünüme döner.
- **Seçilenler şeridi** (CTA'nın hemen üstünde, seçim varsa): yatay kaydırılan çipler
  `1 Bench press ×` … sıra numarasıyla; çipe dokunmak seçimi kaldırır. Sıra = seçim sırası.
- Arama: Kalori'deki gibi 150 ms debounce, önceki sonuçlar kalır, eski cevap yenisini ezmez.
  Sonuç yoksa: `"<sorgu>" bulunamadı. Farklı bir ad dene ya da bölgeye göz at.` + bölge çipleri görünür kalır.
- Antrenman içi "Hareket ekle" sayfası (`ExerciseSearchPage`) aynı arama davranışını ve aynı
  varsayılan "Son yaptıkların" listesini kullanır.

### 3. Antrenman içinde plan düzenleme (focus_sheets: hareket listesi)

- Mevcut "hareket listesi" penceresi düzenlenebilir olur: her satırda sürükleme tutamağı + yukarı/aşağı
  düğmeleri (erişilebilir alternatif) ve **set yapılmamış** hareketlerde "Çıkar" düğmesi.
- Set yapılmış harekette "Çıkar" yok (veri kaybı yok); satırda ilerleme (`2/3`) görünür.
- Çıkarılan hareket şu anki hareketse, sıradaki yapılmamış harekete geçilir; o yoksa bir öncekine.
- Denetleyiciye: `removeExercise(String exerciseId)` (set varsa `StateError`), `moveExercise(String
  exerciseId, int newIndex)`. İkisi de planı kaydeder (mevcut `_savePlan`).

### 4. Dinlenme süresi (değişiklik yok)

Denetimdeki 8. madde yanlıştı: `RestTimer.startFor` zaten önce hatırlanan süreyi kullanıyor
(`remembered ?? planned ?? varsayılan`). Bu madde kapsamdan çıktı.

### 5. Okunabilirlik

Antrenman ekranlarındaki 11 pt metinler → 12 pt (odak ekranı başlığı Mono, dinlenme "KALAN",
özet başlıkları Mono, tarz seçici). Adımlayıcı etiketi Kalori işinde zaten 12 pt oldu.

## Uygulayıcıya kalanlar

- Seçilenler şeridinin görsel ayrıntısı (çip stili mevcut `ChoiceChip` / Kalori `_PillChip` diline uysun).
- Sürükleme için `ReorderableListView` kullanımı ve pencerenin yüksekliği.
- `recentExercises` sorgusunun yeri (`WorkoutQueries`, mevcut `_lastDone` + `exercisesByIds`).

## Doğrulama

- Widget testleri: başlat bloğu ilk ekranda (Phone 2a boyutu 412×915, alt bar payıyla görünür),
  Tekrarla tek dokunuşla başlatır; programlar penceresi açılır; seçme ekranı varsayılan "Son yaptıkların";
  seçilen çip kaldırılır ve sıra korunur; arama titremez; hareket çıkar/sırala (set varken çıkar yok);
  12 pt testi.
- Telefonda kullanıcıyla (Kalori denemesiyle birlikte).
