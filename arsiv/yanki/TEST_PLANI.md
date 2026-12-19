# Yankı: Test Planı ve İş Bölümü

Amaç: kodlamaya tam hız girmeden önce **ilk 90 dakikada** iki soruya kesin cevap bulmak:
1. **Ses:** Kod laptoptan telefona hangi protokolle, kaç metreden, hangi cihazlarda güvenilir şekilde iletiliyor?
2. **Zincir:** Monad testnet'te check-in'ler zaman penceresinin içinde kalıyor mu? Pencere kaç blok olmalı?

Bu iki cevaba göre **"devam / duyulabilir moda geç / BlockBeat'e geç"** kararı verilecek.

---

## Klasör yapısı

```
yanki/
├── contracts/           Solidity sözleşme + 23 test (Foundry)  ✅ hazır, testler geçiyor
│   ├── src/Yanki.sol
│   ├── test/Yanki.t.sol
│   └── script/Deploy.s.sol
├── sound-test/          Ses iletim test sayfası (verici + dinleyici)
│   └── index.html
├── chain-test/          Monad testnet uçtan uca + gecikme testi
│   ├── simulate.mjs
│   └── .env.example
└── TEST_PLANI.md        bu dosya
```

## Kurulum (herkes)
- **Node.js 20+**
- **Foundry** (sadece Kişi A için şart): https://book.getfoundry.sh/getting-started/installation
  Windows'ta en kolayı WSL ya da GitHub release sayfasındaki `foundry_stable_win32_amd64.zip`.
- Monad testnet RPC, chain ID, explorer ve faucet bilgilerini **resmi Monad dokümantasyonundan** alın.

---

## İş bölümü

| Kişi | Görev | Çıktı |
|---|---|---|
| **A: Zincir** | Sözleşme testleri, testnet deploy, zincir simülasyonu | Sözleşme adresi + gecikme raporu + önerilen `WINDOW_BLOCKS` |
| **B: Ses (lider)** | Ses test sayfasını HTTPS'te yayınlamak, protokol × mesafe matrisi | Hangi protokolün kullanılacağı + iletim süresi |
| **C: Cihaz / ortam** | Farklı telefonlarla test, gürültülü ortam, **uzaktan hile testi** | Cihaz uyumluluk tablosu + hile testi sonucu |
| **D: Video (varsa)** | Testleri kaydetmek (video için ham görüntü), B ve C'ye destek | Ham çekimler |

3 kişiyseniz D'nin işini C üstlenir.

---

## Zaman çizelgesi (ilk 90 dakika)

| Dakika | A: Zincir | B: Ses | C: Cihaz / ortam |
|---|---|---|---|
| 0–15 | `forge test` | Sayfayı HTTPS'te yayınla | Test telefonlarını topla (en az 1 iPhone, 1 Android) |
| 15–45 | Testnet'e deploy, `simulate.mjs` (10 öğrenci) | Protokol matrisi (sessiz oda) | B ile birlikte cihaz matrisi |
| 45–70 | `simulate.mjs` (30 öğrenci), pencere ayarı | En iyi 2 protokolde mesafe testi | Gürültü testi + uzaktan hile testi |
| 70–90 | **Ortak karar toplantısı** (aşağıdaki kriterler) | | |

---

## Test 1: Sözleşme (Kişi A)

```bash
cd yanki/contracts
forge install foundry-rs/forge-std   # lib/forge-std zaten varsa gerek yok
forge test -vv
```
Beklenen: **23 test geçer.** Testler şunları kapsıyor: normal akış, pencere dışı check-in, başkasının taahhüdünü kopyalama, yanlış kod, başka slotun kodu, erken/yanlış/tekrar reveal, yetki kontrolleri, 30 kişilik sınıf, fuzz testi. Ölçülen `checkIn` maliyeti yaklaşık 48k gas (işlem başı ücret hariç).

**Testnet deploy:**
```bash
WINDOW_BLOCKS=15 forge script script/Deploy.s.sol --rpc-url $RPC_URL --private-key $PRIVATE_KEY --broadcast
```
Ya da hiç uğraşmadan: `chain-test` script'i `CONTRACT` boşsa sözleşmeyi kendisi deploy eder.

## Test 2: Zincir simülasyonu (Kişi A)

```bash
cd yanki/contracts && forge build        # ABI ve bytecode üretir
cd ../chain-test
npm install
cp .env.example .env                     # RPC_URL ve PRIVATE_KEY doldurun
npm run sim
```

Ne yapıyor: her turda yeni bir oda açılır, kod yazılır, öğrencilerin **hepsi aynı anda** check-in yapar. Ayrıca bir **hileci** (yanlış kod) ve bir **geç kalan** (pencere kapandıktan sonra) dener. Ardından kod açıklanır ve katılımlar kesinleşir.

Script yerel test zincirinde (anvil) denendi: 16/16 katılım kesinleşti, hileci ve geç kalan her turda engellendi.

**Bakılacak çıktılar:**
- `checkIn gecikmesi p95`: kodu duyduktan sonra zincire girme süresi
- `setCode -> checkIn blok farkı max`: pencerenin ne kadarı kullanılıyor
- `Hileci engellendi` ve `Geç kalan engellendi`: hepsi ✅ olmalı

**Kademeler:** önce `STUDENTS=10`, sonra `STUDENTS=30`. Herkese açık RPC istek sınırına takılırsanız (429 hatası) öğrenci sayısını düşürün ya da kendi RPC sağlayıcınızı kullanın.

## Test 3: Ses iletimi (Kişi B + C)

### HTTPS'te yayınlamak (telefon mikrofonu için şart)
```bash
cd yanki/sound-test
npx serve -l 3000 .
# başka bir terminalde, şunlardan biri:
cloudflared tunnel --url http://localhost:3000     # Cloudflare hızlı tünel
ngrok http 3000                                     # ya da ngrok
```
Tünelin verdiği `https://...` adresini laptopta ve telefonlarda açın. Laptop **Verici**, telefonlar **Dinleyici** sekmesinde.

### Prosedür
1. Telefonda "Mikrofonu başlat" deyin, **ardından** laptopta "Yayını başlat".
2. Her deneme için **en az 10 kod** bekleyin, sonra "Sonuç satırını kopyala" deyip tabloya yapıştırın.
3. Laptop sesi **%100**, "Ses seviyesi" alanı önce 50, sonuç kötüyse 100.
4. Dinleyicideki **"Yüksek frekans enerjisi"** çubuğu ultrasonik modda hiç kıpırdamıyorsa: ya hoparlör ya da mikrofon o frekansı iletmiyor.

### Protokol matrisi (sessiz oda, 2 m)
Her protokolde vericinin gösterdiği **iletim süresini** de yazın.

| Protokol | İletim süresi (sn) | iPhone | Android 1 | Android 2 |
|---|---|---|---|---|
| ULTRASOUND_FASTEST | | | | |
| ULTRASOUND_FAST | | | | |
| ULTRASOUND_NORMAL | | | | |
| AUDIBLE_FASTEST | | | | |
| AUDIBLE_FAST | | | | |

### Mesafe testi (en iyi 2 protokol)
| Protokol | 1 m | 3 m | 6 m | 10 m (sınıfın arkası) |
|---|---|---|---|---|
| | | | | |
| | | | | |

### Ortam testi
| Durum | Sonuç |
|---|---|
| Sessiz oda | |
| Arka planda konuşma / müzik | |
| Telefon cepte / çantada | |
| Hackathon salonu (kalabalık) | |

### ⭐ Uzaktan hile testi (Kişi C), en önemli test
Evdeki öğrenci kodu uzaktan alabilir mi?
1. **Görüntülü arama:** odadaki biri WhatsApp ya da Zoom ile arar, telefonu laptopa tutar. Evdeki telefon kodu çözebiliyor mu?
2. **Ses kaydı:** kod ses kaydı olarak gönderilip çalınırsa çözülüyor mu, ve kayıt gelene kadar pencere kapanıyor mu?

Beklenti: görüntülü arama uygulamaları sesi sıkıştırır ve çoğu yüksek frekansları keser. Bu yüzden **ultrasonik kodlar aramadan geçmemeli**, duyulabilir kodlar ise geçebilir. Bu test bunu ölçer. Sonuç ne olursa olsun **videoda göstermek için kaydedin**.

| Senaryo | Ultrasonik | Duyulabilir |
|---|---|---|
| WhatsApp görüntülü | | |
| Zoom / Meet | | |
| Ses kaydı gönderme | | |

---

## Karar kriterleri (dakika 70–90)

**Pencere hesabı:**
```
gereken pencere (sn) ≥ ses iletim süresi + checkIn p95 gecikmesi + 1 sn pay
WINDOW_BLOCKS = gereken pencere / 0.4   (yukarı yuvarlayın, blok süresini testnet'te doğrulayın)
```
Örnek: 1.5 sn iletim + 1 sn p95 + 1 sn pay = 3.5 sn, yani yaklaşık 9 blok.

| Sonuç | Karar |
|---|---|
| Ultrasonik ≥ %80 başarı, 3 m+ mesafe, en az 2 telefonda | ✅ **Ultrasonikle devam.** Uzaktan hile testi en güçlü video sahnesi olur. |
| Ultrasonik zayıf, duyulabilir ≥ %80 | ✅ **Duyulabilir modla devam.** "Bip-bip" sesi videoda fark yaratır. Hile anlatımında pencere süresini öne çıkarın. |
| İkisi de < %60 ya da iPhone/Android'den biri hiç çalışmıyor | ⚠️ **BlockBeat'e geçin.** Saat erken, kayıp küçük. |
| Zincir: geç kalan/hileci engellenmiyor | ❌ Sözleşmeyi düzeltmeden devam etmeyin (Kişi A). |

---

## Bilinen sınırlar (jüriye dürüstçe söylenecek)
- Odadaki bir suç ortağı kodu canlı aktaran bir uygulama yazarsa sistem aşılabilir. Yankı hileyi imkânsız değil, **"arkadaşım imza atsın" kolaylığından çok daha zahmetli** hale getiriyor.
- Kodun zincirde açıklanması pencere kapandıktan sonra olur, o yüzden zincirden kopyalanamaz (testlerle doğrulandı).
