# Aşama 4 · Görevler: tasarım (TASLAK 2, onay bekliyor)

Tarih: 2026-12-04. Durum: **taslak**. Kullanıcı birkaç saat yokken Claude hazırladı. Aşağıdaki her karar
**Claude'un önerisi**; "Senin kararın" bölümündeki sorular yanıtlanmadan plan yazılmaz.

## Bugün ne var

- Sekme yalnızca "Görevler ekranı yakında." gösteriyor (`lib/ui/router.dart` `/gorevler`).
- Altyapının büyük kısmı hazır, ekran yok:
  - Alan: `lib/domain/tasks.dart` (tekrar kuralı once/daily/weekly, `tasksForDate`, `notificationPlan`:
    önümüzdeki 7 gün, en çok 60 bildirim, yaz saati güvenli), `lib/domain/streak.dart` (seri: o günün
    planlı görevlerinin hepsi bitti; haftalık oran), `lib/domain/home.dart` (Bugün özeti için görev sayıları).
  - Yerel tablolar: `tasks` (başlık, not, saat, tekrar, başlangıç, `default_task_id`, aktif),
    `task_completions` (görev + gün tekil), katalog `default_tasks` (15 öneri: su, adım, vitamin, esneme,
    yürüyüş, antrenman 3×/hafta, protein, meyve-sebze, şekerli içecek, öğün kaydı, tartılma, nefes,
    kitap, ekran, uyku).
  - Senkron: `tasks`, `task_completions` zaten senkron listesinde.
  - Bildirim: kanal + izin altyapısı ve `task_lead_minutes` (varsayılan 10) ayarı var; görev bildirimi
    planlayan kod yok.
- RN sürümü: bugünün listesi + işaret kutusu, seri ve haftalık oran kartları, izin uyarısı, önerilerden
  ekleme sayfası, düzenleme formu (ad, saat, tekrar).

## Amaç (kullanıcı, 2026-12-04)

> "Görevler beni harekete geçirsin ve bilinç oluştursun."

- **Harekete geçir:** sıradaki görev ve kalan süre en üstte; bildirimde "Yaptım"; seri esnek ama görünür
  ("Seri için bugün 2 görev daha").
- **Bilinç oluştur:** her görevin son 7 günü satırda görünür; otomatik görevler canlı ilerleme gösterir
  (Protein 92 / 140 g); kullanıcı görevine kendi "neden"ini yazar ve bildirimde onu okur; günün/haftanın
  sonunda en çok aksayan görev söylenir (suçlamadan).

Görsel taslaklar (5 ekran, Mono + Canlı): https://claude.ai/artifact/B14f9VCWWPrZnpepzCUhQ3

## Kullanıcının kararları (2026-12-04)

1. Amaç: harekete geçirme + bilinç (yukarıda).
2. Sayaçlı görev ("su 6/8") ilk sürümde **yok**.
3. Durdur (geçmiş kalır) + Sil (geçmişiyle birlikte silinir).
4. Seri **esnek**: gün, o günün planlı görevlerinin **en az %80'i** (yukarı yuvarlanır) bitince sayılır.
   Planlı görevi olmayan gün atlanır; bugün henüz eksikse seri bozulmaz (mevcut kural).
   Not: 4 ve daha az görevde %80 = hepsi (ör. 4 × 0,8 = 3,2 → 4). **Claude'un önerisi:** "yukarı yuvarla"
   yerine "en çok 1 görev eksik olabilir, 5+ görevde %80" — 3-4 görevlik günlerde de esneklik olsun.
   Telefonda denerken karar verilir; varsayılan: Claude'un önerisi.

## Senaryolar (dokunuş sayısı)

| Senaryo | Öneri |
|---|---|
| Sabah vitamini içtim, işaretle | Bildirimdeki "Yaptım" → 1 dokunuş (uygulama açılmadan); ya da sekme → satır → 2 |
| İlk açılış, hiç görev yok | Boş durum: 4-5 öneri çipi + "Kendi görevini ekle"; çipe dokun → eklendi (1 dokunuş) |
| "Su iç" görevini her gün 9'da ekle | + → ad yaz → saat seç → Kaydet (tekrar varsayılan "her gün") = 4 |
| Pzt/Çar/Cum antrenman görevi | + → ad → gün çipleri (3) → Kaydet = 6 |
| Yanlış işaretledim | Aynı satıra tekrar dokun → geri alınır (1) |
| Görevi bir süreliğine durdur | Uzun bas / düzenle → "Durdur" (2-3); silmeden geçmiş korunur |
| Öğünlerini kaydettin ama "Öğünlerini kaydet" görevi açık | (Yaklaşım B) kendiliğinden işaretlenir, 0 dokunuş |

## Yaklaşımlar

| | Ne | Artı | Eksi |
|---|---|---|---|
| A · Yeni tasarımlı RN taşıması | Elle işaretlenen günlük liste, seri, öneriler, bildirim | Altyapı hazır, en hızlı | Uygulamanın kendi verisini kullanmıyor; "Öğünlerini kaydet" gibi görevler zaten bilinen şeyi tekrar sorar |
| **B · A + otomatik tamamlanan görevler (Claude'un önerisi)** | A'ya ek olarak uygulamanın ölçebildiği görevler (antrenman yap, öğünleri kaydet, protein hedefi, tartıl) veriden kendiliğinden işaretlenir | "Mission" fikrine uyar; elle işaretleme azalır; veri yalan söylemez | Her ölçülebilir görev için kural yazmak gerekir (4 kural); hangisinin otomatik olduğu kullanıcıya açık gösterilmeli |
| C · B + puan/XP | Görevler puan verir, Rank'a akar | Oyunlaştırma | Rank tasarımı (Aşama 6) yapılmadan puan vermek geri dönüşü zor bir karar; şimdi değil |

Öneri **B**: A'nın her şeyi, artı 4 otomatik görev. C, Rank aşamasına kalır; veri modeli buna kapalı değil
(tamamlamalar zaten gün gün tutuluyor).

## Tasarım (öneri)

### Sekme düzeni (tek ekran, kaydırmasız ilk görünüm)

```
Görevler                    Bugün · 4 Aralık    [+]   ← ekleme başlıkta
┌──────────────────────────────────────┐
│  ●●●○○  3/5 bugün   ·  (alev) 6 gün seri │  ilerleme + seri (tek vurgu rengi, vektör ikon)
└──────────────────────────────────────┘
SABAH
 [✓] Vitamin al              09:00
 [ ] 10 dakika esneme        07:30  gecikti
ÖĞLEDEN SONRA / AKŞAM
 [ ] Antrenman yap   OTOMATİK  18:30
 [ ] Öğünlerini kaydet  OTOMATİK 21:00
SAATSİZ
 [ ] 2 litre su iç
                                         ← liste altı: yüzen bar + güvenli alan payı
```

- Satır = 56 dp, tamamı dokunulabilir: dokun → tamam / geri al (hafif titreşim, azaltılmış harekette animasyonsuz).
- Gruplama: saate göre Sabah (<12), Öğleden sonra (12-18), Akşam (≥18), Saatsiz. Bitenler grubunda kalır, soluklaşır (sıra oynamaz).
- Geciken (saati geçmiş, bitmemiş) görev: saat metni `t.danger` değil `t.textMuted` + "gecikti" etiketi; tek aşım rengi kuralı Kalori'deki gibi yalnızca aşım için.
- Otomatik görevlerde dokunmak işaretlemez; kısa açıklama gösterir ("Bugün bir antrenman bitirince kendiliğinden tamamlanır"). Elle işaretlemek isteyen için uzun basma menüsünde "Bugün elle tamamla".
- Üst kart: bugünkü ilerleme noktaları + seri. Haftalık oran üst kartın altında küçük satır ("Bu hafta %78").
- Tarih değiştirme yok (geçmiş gün düzenleme hedef dışı); seri geçmişi Profil/Rank'a kalır.
- **Sıradaki kartı** (vurgu renginde): bitmemiş en yakın saatli görev + kalan süre ("2 sa 10 dk sonra").
  Saatli görev kalmadıysa kart görünmez.
- **Satırda 7 gün şeridi:** son 6 gün (dolu kare = yapıldı) + bugün (vurgu çerçeve / dolu). Ekran okuyucu
  için satır etiketine "son 7 günde 5" eklenir; şerit `aria-hidden`.
- **Otomatik görevde canlı ilerleme:** Protein "92 / 140 g" çubuğu, Öğünler "2 / 3 öğün". Antrenman ve
  tartılma için çubuk yok (var/yok).
- **Görevin nedeni:** `tasks.note` sütunu "Neden?" olarak kullanılır (şema değişmez); satırda değil,
  bildirimde ve düzenleme penceresinde gösterilir.
- **Bugün tamam anı:** üst kart bir kez vurgu rengine döner: "Bugün tamam." + seri + haftanın en çok
  aksayan görevi ve ne zaman hatırlatılacağı. Azaltılmış harekette geçişsiz.
- **Haftalık bakış** (alttaki "Bu hafta %78 · geçen hafta %64" satırından): görev başına 7 günde kaç kez,
  en çok aksayan nötr renkle işaretli ("en çok aksayan"), kırmızı değil.

### Ekleme / düzenleme (alttan pencere, kök navigatörde)

- Giriş noktaları: başlıktaki `+` (48 dp, tooltip "Görev ekle") ve boş durumdaki düğme. Yüzen (+) düğme
  **yok**: yüzen alt barla ikinci bir sabit alt öğe çakışırdı (Antrenman anti-hedefi).

- Ad (zorunlu, en az 1 karakter), **Neden? (isteğe bağlı, `note`)**, saat (isteğe bağlı; saat seçici), tekrar: `Her gün` (varsayılan) · `Belirli günler` (Pzt…Paz çipleri) · `Bir kez` (tarih).
- Öneriler pencerenin üstünde yatay çipler; dokununca ad/saat/tekrar dolar.
- Düzenlemede: Durdur/Devam ettir, Sil (onaylı; geçmiş tamamlamalar silinmez, istatistikten çıkar — **Senin kararın 3**).

### Otomatik görevler (B)

| Öneri slug | Kural (o yerel gün) |
|---|---|
| `workout-3x` / "Antrenman yap" | O gün bitmiş en az 1 antrenman oturumu |
| `log-meals` | O gün en az 3 öğünde kayıt (kahvaltı/öğle/akşam) |
| `protein-goal` | Günlük protein ≥ hedef |
| `weigh-in` | O gün kilo kaydı var |

Kural sonucu bir `task_completions` satırı olarak yazılır (senkron ve seri aynı yoldan çalışır); veri
geri alınırsa (antrenman silinirse) tamamlama da kalkar. Kullanıcının elle eklediği görevler otomatik değildir.

### Bildirimler

- Saatli her görev için saatten `task_lead_minutes` (10) dakika önce bildirim: "09:00 · Vitamin al",
  gövdede kullanıcının nedeni ve durum: "“Kışın enerjim düşmesin.” Serin 6 gün, bugün 2/6." 
  Eylem düğmesi: **Yaptım** (uygulamayı açmadan tamamlar). Otomatik görevlerde düğme yok.
- Plan her uygulama açılışında ve görev değişince yeniden kurulur (`notificationPlan`, 7 gün / 60 bildirim sınırı).
- Bildirim izni yoksa sekmede tek satırlık uyarı + "İzin ver".
- Görev zaten bitmişse o günün bildirimi iptal edilir.

### Bugün sekmesi

Bugün ekranına "Görevler 3/5" satırı (dokununca Görevler sekmesi). Ayrıntı yok.

## ui-ux-pro-max denetimi (taslağa uygulandı)

Çalıştırılan aramalar: `habit tracker daily checklist` (product), `empty state first use`,
`toggle completion feedback haptic`, `notification permission timing` (ux), `checkbox list haptic semantics`
(flutter); `pro-rules.md` Pre-Delivery Checklist ve `quick-reference.md` §1-§3, §8.

| Kural | Taslakta ne değişti |
|---|---|
| `no-emoji-icons` | Seri için 🔥 yerine vektör ikon (`Icons.local_fire_department_rounded`) |
| Ürün önerisi "seri turuncu + ilerleme yeşil" | **Uygulanmadı**: projenin tek vurgu rengi kuralı ([[design-principles]]) önce gelir; seri ve ilerleme aynı vurgu |
| `color-not-only` | Bitti = dolu onay ikonu + soluk metin (renk tek başına değil); otomatik = "OTOMATİK" yazısı + ikon; gecikti = yazı etiketi |
| Gesture conflict prevention | Satırda tek birincil hareket: dokun = tamamla/geri al; uzun bas = menü. Kaydırarak silme **yok** (dokunmayla karışır; Kalori'den farklı çünkü burada ana eylem dokunma) |
| `undo-support` + `confirmation-dialogs` | Sil → pencere kapanır, SnackBar "Görev silindi · Geri al" (Kalori ile tutarlı); onay diyaloğu yerine geri al |
| `sheet-dismiss-confirm` | Düzenleme penceresi değişiklik varken kapatılırsa "Değişiklikler kaydedilmesin mi?" |
| `success-feedback` + `haptic-feedback` | İşaretlemede hafif titreşim + ikon dolması; günün son görevi bitince üst kartta bir kez "Bugün tamam" (titreşim yalnızca bunda orta şiddette, abartı yok) |
| İzin zamanı (bağlamsal) | Bildirim izni sekme açılınca değil, **ilk saatli görev kaydedilince** istenir; reddedilirse sekmede tek satırlık uyarı |
| `empty-states` | Boş: kısa açıklama + 4-5 öneri çipi + "Kendi görevini ekle" |
| Scroll/fixed coexistence, safe area | Liste altında yüzen bar + alt güvenli alan payı; pencereler kök navigatörde |
| Büyük sistem yazısı (Dynamic Type) | Başlık 2 satıra kırılır; textScale > 1,3'te saat ve etiket başlığın altına iner (Kalori öğün başlığı kalıbı) |
| Reduced motion | İkon dolma ve "Bugün tamam" animasyonsuz gösterilir |
| Kontrast | 4 temada 4,5:1 metin, 3:1 ikon/kenar testleri (Kalori `contrast_test` kalıbı) |
| `Semantics` (flutter) | Satır: "Vitamin al, 09:00, tamamlanmadı" + `checked` durumu; otomatik satırda "otomatik tamamlanır" |
| Liste anahtarları (flutter) | Satırlar `ValueKey(taskId)`; işaretlemede sıra değişmez |

Kontrol edilmeyenler: yatay ekran (uygulama dikey kilitli değilse plan aşamasında test edilir).

## Hedef dışı

- Puan/XP, rozetler, sıralama (Aşama 6 Rank).
- Geçmiş günleri düzenleme, takvim görünümü.
- Alt görevler, kategoriler/etiketler, öncelik, "ertele".
- Ölçülebilir hedefli görevler (ör. "su: 6/8 bardak" sayacı) — **Senin kararın 2**.

## Anti-hedefler

- Kullanıcıyı suçlayan dil ya da kırmızı ile dolu ekran (gecikme nötr gösterilir).
- Bildirim yağmuru (lead süresi tek, görev başına günde en çok 1 bildirim).
- Otomatik görevin sessizce yanlış işaretlenmesi (kural açıkça gösterilir).

## Kontrol listesi (ui-ux-pro-max pro-rules)

- Dokunma ≥ 48 dp (satır 56 dp, başlık `+` 48 dp); metin ≥ 12 pt; 4 temada 4,5:1 kontrast testi.
- Boş / yükleniyor / hata durumları tanımlı (boş: öneri çipleri; yükleniyor: iskelet; hata: "Tekrar dene").
- Tek vurgu rengi; seri ve ilerleme aynı vurgu.
- Ekran okuyucu: satır "Vitamin al, 09:00, tamamlanmadı, iki kez dokun". Otomatik etiketi okunur.
- Pencereler kök navigatörde (yüzen bar dersi); yüzen ekleme düğmesi yok.
- Gece yarısı: sekme açıkken gün değişirse liste yeni güne geçer (mevcut `todayProvider`).

## Açık kalan (plan öncesi onay)

- Seri yuvarlama: Claude'un önerisi mi (en çok 1 eksik), düz %80 mi? Varsayılan Claude'un önerisi.
- Görsel taslakların onayı (yukarıdaki bağlantı).

## Eski sorular (yanıtlandı, yukarıda)

1. **Görevler senin için en çok ne işe yarasın?** (Claude'un okuması: antrenman/beslenme dışı alışkanlıkları
   hatırlatıp seriyi göstermek.) Bu, otomatik görevlerin (B) ne kadar önemli olduğunu belirler.
2. **Sayaçlı görev** ("su 6/8 bardak") ilk sürümde olsun mu? Öneri: hayır; işaret kutusu yeter, sonra eklenir.
3. **Silinen görevin geçmişi:** seriden ve istatistikten çıksın mı, kalsın mı? Öneri: "Durdur" varsayılan
   olsun, "Sil" geçmişi de silsin (basit ve beklenen).
4. **Seri kuralı:** bugünkü kural "o günün bütün görevleri bitti". 6 görevden 5'i biterse seri bozulur.
   Öneri: değiştirme, ama ileride Rank'ta yumuşatılır. Daha esnek mi istersin (ör. %80)?
