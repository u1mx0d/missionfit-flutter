# Kalori UX düzeltmeleri: tasarım

Tarih: 2026-12-04. Kaynak: ui-ux-pro-max denetimi (28 madde, konuşmada listelendi).
Kullanıcı kararı: "En optimal seçeneklerle devam, gerekirse tasarımı skill'e göre değiştir."
Bu yüzden aşağıdaki seçimlerin hepsi **Claude'un kararı**; kullanıcı onayında düzeltebilir.

## Amaç ve neden

Aşama 3 ekranları görsel olarak onaylandı, ama günlük kullanım akışı yavaş ve tutarsız:
bir öğüne 4 yemek eklemek için pencere 4 kez açılıyor, hızlı ekleme sessiz, arama çıkmaz sokakta
bitiyor, silmek 3 adım. Hedef: **bir öğünü 10 saniyede, tek pencerede kaydetmek** ve ekranın her
yerinde aynı davranış.

## Hedefler

1. Tek pencere açılışında birden çok yemek eklenebilir.
2. Her ekleme görünür onay ve geri alma verir.
3. Arama hiçbir zaman çıkmaz sokakta bitmez, yazarken titremez.
4. Favoriler (sık yenenler) tek dokunuşla eklenir.
5. Kayıt kaydırarak silinir.
6. Aynı yemek her listede aynı varsayılan miktarla ve aynı satır görünümüyle çıkar.
7. Asıl içerik (yenen yemekler) ekranda en okunur şey olur.
8. Tüm metin 4,5:1 kontrastı ve en az 12 pt boyutu tutturur, 4 temada.

## Hedef dışı

- Su takibi (ayrı özellik, sonra).
- Barkod, YZ ile fotoğraftan yemek (daha önce ertelendi).
- Sunucu şeması değişikliği. `favorite_foods` tablosu, RLS ve senkron zaten var; yeni migration yok.

## Anti-hedefler (çalışsa bile başarısızlık sayılır)

- Kalori sekmesinde ikinci bir grafik ya da konuşan cümle (tasarım ilkeleri).
- Vurgu renginin yanında yeni bir dekoratif renk (tek renk kuralı; "tehlike" yalnızca aşım anlamında).
- Kaydırarak silmenin tek yol olması (erişilebilirlik: miktar ekranındaki "Sil" kalır).

## Kısıtlar

- Flutter, Riverpod, drift. Yerel önce, senkron sonra. Mevcut `FoodRepository.add/delete/restore/copyMeal`.
- 4 tema (Mono/Canlı × açık/koyu) ve 10 vurgu rengi.
- Kod Antigravity ile yazılır, Claude inceler (bkz. hafıza `agy-code-delegation`).
- Testler yeşil kalır (şu an 991).

## Yaklaşımlar (çoklu ekleme)

| | Nasıl | Artı | Eksi |
|---|---|---|---|
| **A · Açık pencere, anında kayıt (seçildi)** | (+) hemen yazar, satır "✓" olur, altta toplam çubuğu + Bitti | Kayıt mantığı değişmez, veri kaybı yok, geri alma kolay | Pencere durumu biraz büyür |
| B · Sepet | Seçilenler toplanır, "Kaydet" ile yazılır | Toplu onay | Kapanırsa kayıp, ek adım, yeni durum katmanı |
| C · Kapat + "bir tane daha" mesajı | Bugünkü akış + mesaj | En az kod | Asıl sorunu çözmüyor |

A seçildi: en az adım, en az yeni durum, mevcut depo işlemleri aynen kullanılır.

## Tasarım

### 1. Ekleme penceresi (add_food_sheet)

**Oturum mantığı.** Pencere açıkken eklenen her kaydın kimliği pencere durumunda tutulur
(`_addedThisSession: List<LoggedFood>`).

- **Hızlı ekle (+)**: kaydı yazar, pencere **kapanmaz**. Satırın (+) düğmesi 1,2 sn "✓" olur
  (vurgu rengi, kısa titreşim), sonra tekrar (+) olur; aynı yemek ikinci kez eklenebilir.
- **Satıra dokunma**: miktar ekranı **pencerenin üstünde** açılır (pencere kapanmaz). Kaydet → ekran
  kapanır, pencereye dönülür, kayıt oturum listesine eklenir. Düzenleme akışı (öğün sayfasından)
  bugünkü gibi kalır.
- **Dünkü öğünü tekrarla**: kopyalar, kart "✓ Eklendi" durumuna geçer ve devre dışı kalır, pencere açık kalır.
- **Alt çubuk** (oturumda en az 1 kayıt varsa, "Listede yok mu? Elle gir" bağlantısının yerine geçer):
  ```
  ┌───────────────────────────────────────────┐
  │ Kahvaltı · 3 yemek · 540 kcal     [ Bitti ]│
  │ Listede yok mu? Elle gir                   │
  └───────────────────────────────────────────┘
  ```
  "Bitti" vurgu renginde dolu buton. Oturumda kayıt yokken yalnızca "Elle gir" bağlantısı görünür.
- **Kapanışta onay**: pencere (Bitti, aşağı kaydırma ya da geri tuşu ile) kapandığında oturumda kayıt
  varsa SnackBar: `Kahvaltıya 3 yemek eklendi.  [Geri al]`. Geri al oturumdaki tüm kayıtları siler.
  Elle giriş ekranından eklenen kayıt da oturuma girer (elle giriş de pencerenin üstünde açılır).

**Arama.**
- 150 ms bekleme (debounce). Yeni sonuç gelene dek **önceki sonuçlar ekranda kalır**; ilk aramada
  bile tam ekran spinner yerine arama alanının altında ince ilerleme çizgisi.
- **Sonuç yoksa**: `"levrek ızgara" bulunamadı.` + dolu buton `"levrek ızgara"yı elle ekle`
  (elle giriş ekranı adı dolu açılır).
- Sonuç satırları da hızlı ekle (+) içerir (ortak satır, aşağıda).

**Favoriler.**
- Pencerede "Son yediklerin"in **üstünde** "Favoriler" bölümü (boşsa hiç görünmez).
- Yıldızlama: miktar ekranının başlık çubuğunda yıldız düğmesi (anlamlı ad: "Favorilere ekle /
  çıkar", seçili durumu bildirir). Ayrıca pencere satırlarında **uzun basma** → "Favorilere ekle /
  çıkar" (ikincil yol).
- Favori satırı, yemeğin **son kullanılan miktarıyla** hızlı eklenir; son miktar yoksa ortak varsayılan.
- Veri: mevcut `favorite_foods` tablosu ve senkronu. Uygulayıcı, tablonun sütunlarını
  (food_id / custom_food_id) okuyup depo + sağlayıcı ekler.

**Ortak yemek satırı.** Son yediklerin, favoriler, kategori ve arama satırları tek bileşen:
ad (15 pt, metin rengi), altında `<varsayılan miktar> · <kcal> kcal` (13 pt, ikincil), sağda
48×48 hızlı ekle. Uzun basma = favori.

**Ortak varsayılan miktar.** Yemeğin porsiyonu varsa **1 porsiyon** (etiket: porsiyon etiketi,
ör. "1 dilim"), yoksa **100 g**. Satır alt yazısı, hızlı ekleme ve miktar ekranının açılış değeri
hep bu değerdir. (Son yediklerde ve favorilerde son kullanılan miktar geçerli.)

**Diğer.**
- Saat düğmesi: `▾` karakteri yerine saat ikonu (`Icons.schedule`) + saat.
- Kategori ızgarası 16 kutu (4×4). "Diğer" ızgaradan çıkar, ızgaranın altında metin bağlantısı olur.
- Pencere yüksekliği: klavye açıkken `min(%82, ekran − klavye − üst güvenli alan)`; üst kesilmez.
- Etiketler en az 12 pt.

### 2. Kalori sekmesi (calories_screen, calorie_summary, meal_flow)

**Hiyerarşi.**
- Kalem satırı: ad **15 pt metin rengi**, miktar 13 pt ikincil (adın yanında), kcal **15 pt metin
  rengi, sağa yaslı**. Öğün adı 17 pt kalın (18/w800'den biraz geri).
- Öğün başlığındaki kcal, kalem kcal'inden büyük kalır (16 pt).

**Ekle düğmesi.** Boş ve dolu öğünde **aynı** bileşen: `+ ekle` metinli, çerçeveli, en az 48 dp.
Şu anki öğünde dolu vurgu renginde; diğerlerinde çerçeveli nötr.

**Seçim kaldırılıyor.** "Seçili öğün" kavramı ve nabız animasyonu kalkar. Tek vurgu "şu anki öğün"
(soldaki çizgi). Sütundaki dilime dokunma → o öğüne kaydırır ve bloğu **tek seferlik** 600 ms
arka plan parlamasıyla gösterir (azaltılmış hareket açıksa parlama yok). Sütunun dokunma alanı
48 dp genişliğe çıkar (çizim 14 px kalır). Sütun ikincil bir kısayol: aynı işi öğün listesi zaten yapıyor.

**Kaydırarak silme.** Kalem satırı sola kaydırılınca silinir (arka plan tehlike rengi + çöp ikonu),
mevcut "silindi · Geri al" SnackBar'ı çıkar. Miktar ekranındaki "Sil" kalır.

**Yakılan kalori.** Kalori çubuğunun altında, yalnızca >0 iken tek satır: `Antrenman · 320 kcal yakıldı`
(12 pt, ikincil). **Kalana eklenmez** (Claude'un kararı: hedef aşımını teşvik etmemek; ilerde ayar olabilir).

**Aşım tek dilde.** Aşım = `t.danger` her yerde: kalori çubuğu, sütunun hedefi aşan kısmı, "AŞIM"
değeri. Makro hedefi aşılınca değer yanında ikincil `+18` yazar (çubuk dolu kalır).

**Tekrar kaldırma.** Akışın altındaki "hedef 2.200" yazısı kalkar (HEDEF sütunu zaten var).

**Yükleniyor.** Spinner yerine iskelet: üç sütun + çubuk + 4 öğün satırı yerinde gri bloklar.

### 3. Miktar ekranı (food_amount_screen)

- **Kalori büyük**: ortada 36 pt kcal; altında üç makro 16 pt tek satır (P · K · Y).
- **Hazır seçenekler** (adımlayıcının altında çipler): porsiyonda `½ · 1 · 1½ · 2`, gramda
  `50 · 100 · 150 · 200`. Seçili değere eşit olan çip seçili görünür.
- **Adet** birimi: kayıt `piece` ise porsiyona çevrilmez; "adet" etiketiyle gösterilir. Katalogda
  adet gramı yoksa bugünkü davranış (porsiyon) sürer. (Uygulayıcı `pieceGrams` verisinin
  `FoodItem`'a ulaşıp ulaşmadığını kontrol eder; ulaşmıyorsa bu madde atlanır ve notlara yazılır.)
- Başlık: uzun ad 2 satıra kadar sarar, sonra "…".
- Yıldız (favori) düğmesi başlık çubuğunda.

### 4. Erişilebilirlik ve okunabilirlik (tüm Kalori ekranları)

- Büyük harfli etiketler (ALINAN, KALAN, HEDEF, PROTEİN, MİKTAR, ÖĞÜN…) 10 → **12 pt**,
  makro hedef metni ve kategori adları 11 → **12 pt**.
- Boş öğün: ad `t.textMuted` (saydamlık yok), "boş" `t.textMuted` (saydamlık yok). Hedef: 4 temada ≥ 4,5:1.
- Büyük sayılar telefonun yazı ölçeğine **1,3'e kadar** uyar; `FittedBox` yalnızca taşma emniyeti.
- Grafik ekran okuyucu etiketi: `Kahvaltı 420, öğle boş, akşam 680, atıştırmalık boş kilokalori. Hedef 2.200.`
- Kontrast testi: 4 temada `textMuted`, "boş" ve makro renkleri için birim testi (hesaplanmış oran ≥ 4,5).

## Uygulayıcıya kalanlar

- Bileşenlerin dosya bölünmesi (ör. ortak satırı `food_row.dart`'a almak).
- Favori deposunun API'si ve sağlayıcı adları.
- İskelet görünümün tam ölçüleri.
- Pencere üstünde açılan rotalar için go_router / Navigator ayrıntısı (kök navigator ile push).
- Animasyon süreleri: "✓" 1,2 sn, parlama 600 ms; azaltılmış harekette 0.

## Doğrulama

- Widget testleri: çoklu ekleme (pencere açık kalır, sayaç doğru, kapanışta SnackBar + toplu geri al),
  arama sonuç yok → elle ekle adı dolu, arama sırasında önceki sonuçlar kalır, favori ekle/çıkar,
  kaydırarak sil + geri al, ortak varsayılan miktar (arama / kategori / hızlı ekle aynı).
- Kontrast birim testi (4 tema).
- Telefonda 4 temada görsel kontrol; büyük yazı boyutunda (sistem 1,3) taşma yok.
