# Sıradaki: Teknik Tasarım Dokümanı (v4)

> **Satıcı alıcıyı seçemez, fiyatı değiştiremez.**
> Gidemeyen bileti kontrata bırakır. Kontrat bileti aynı fiyattan yeni sahibine verir, parayı aynı işlemde bırakana gönderir.
> Monad Blitz Kayseri v2. Bu doküman, yanındaki **çalışan kodla** birebir uyumludur.

---

## 1. Puanlama

Kayseri'nin üç temel kriteri yayımlanmadı. Etkinlik sayfası yalnızca önce bu kriterlerin geçileceğini, sonra **jüri %80 + topluluk oyu %20** uygulanacağını söylüyor ([Luma](https://luma.com/blitz-kayseri-dec-2026)). Aşağıdaki çizelge, Kasım 2026 Monad Blitz Mumbai'ye katılan bir ekibin README'sinden alındı ([kaynak](https://github.com/JingYuan0926/monad-blitz-devcon-mumbai)). Kayseri'de farklı olabilir, **görevliye sorun**.

### 1.1 Mumbai çizelgesine göre

| Madde | Puan | v3 | v4 + kod | Tamamlamak için |
|---|---|---|---|---|
| Fork'lanmış GitHub deposu | 10 | 0 | 0 | Siz: fork + push |
| README (site + kontrat adresi) | 10 | 0 | Taslak hazır | Siz: adresleri doldurun |
| Testnet'te kontrat | 20 | 0 | Kod ve betik hazır | Siz: `npm run deploy` |
| Herkese açık site | 10 | 0 | Dockerfile hazır | Siz: Railway/Render |
| Anlatılan her özellik çalışıyor | 20 | 0 | Yerelde çalışıyor | Testnet'te bir tam prova |
| Demoda canlı işlem | 10 | 0 | Akış hazır | Bölüm 9 |
| Doğrulanmış kaynak kod | 10 | 0 | Komutu deploy yazıyor | Siz: komutu çalıştırın |
| Başkası README ile çalıştırabiliyor | 10 | 0 | Temiz kopyada denendi | Bir arkadaşınız denesin |
| **Ara toplam** | **100** | **0** | | |
| X/LinkedIn gönderisi, 30+ sn video, tanıtım videosu | 40 | 0 | Metin Bölüm 10'da | Siz |
| Bonus: mainnet, özel alan adı, pazar, gelir, yenilik | 50 | – | Pazar, gelir, yenilik anlatısı hazır | Mainnet'i önermiyorum (Bölüm 8) |

v3 yalnızca bir dokümandı, bu yüzden kanıt isteyen maddelerde puanı sıfırdı. Kod yazılmış olsa da **deploy edilmeden bu puanlar gelmez**.

### 1.2 Tasarım kalitesi (benim değerlendirmem, 10 üzerinden)

| Ölçüt | v3 | v4 | Farkı yaratan |
|---|---|---|---|
| Fikir ve anlatım | 8,5 | 9 | Canlı kura: salon 30 saniye sahneye kilitleniyor |
| Ana iddianın doğruluğu | 5 | 9 | v3'te sıra boşken satıcı alıcıyı **seçebiliyordu** |
| Monad'a uygunluk | 4 | 9 | Reserve Balance, 300 ms blok, gas limiti, 100 blok log sınırı |
| Kontrat güvenliği | 6,5 | 9 | 54 test (48 birim + 6 değişmez), iptal ve iade yolu, kasa denkliği |
| Salonda çalışma | 5 | 8,5 | 40 telefonluk yük denemesi; testnet provası kaldı |
| Ticari plan | 6,5 | 7,5 | Gerçek müşteri cevabı hâlâ eksik |
| **Ortalama** | **5,9** | **8,7** | |

**10/10'a kalan fark kodda değil:** deploy, doğrulama, canlı site, video ve en az iki gerçek organizatör görüşmesi.

---

## 2. v4'te ne değişti?

| # | v3'teki sorun | Etkisi | v4 |
|---|---|---|---|
| 1 | Sıra boşken satıcı tanıdığını sıraya sokup bileti ona bırakabiliyordu | Sloganınız yanlış çıkıyordu | Kısa sırada 100 blok duyuru + kura |
| 2 | Sunucu her kayıtta `value` ile MON gönderiyordu | Bakiye 10 MON altındayken art arda kayıtlar **geri çevrilir** | MON'u `KayitMasasi` kontratı dağıtır, 20 kişi tek işlemde |
| 3 | "~400 ms blok, 30 blok ≈ 12 sn" | Blok artık **300 ms**: pencere 9 sn, QR 8 sn'de bir değişiyor, kod okunamadan ölüyordu | 60 blok ≈ 18 sn, QR 5 sn'de bir |
| 4 | Kapı her 8 sn'de zincire işlem yazıyordu | Gereksiz gas, onay beklerken boş ekran | Kapı QR'ı **imzalar**, işlem göndermez, MON gerekmez |
| 5 | Telefonlar işlemleri RPC'ye kendileri yolluyordu | Salon Wi-Fi'ında 20 istek/sn sınırı | Telefon imzalar, sunucu iletir; telefondan RPC'ye istek yok |
| 6 | Organizatör kapıyı hiç açmazsa para kilitli kalıyordu | Güven sorusu | `doorsBy` geçince **herkes** iptal edebilir, `claimRefund` |
| 7 | Ayrı `approve` işlemi | Kişi başı fazladan işlem | tTRY, Siradaki'ye hazır izinli |
| 8 | Kapıda telefon kamerası başka tarayıcı açabiliyordu | Cüzdan bulunamaz | Sitenin içinde QR okuyucu |

---

## 3. Beş kural

1. **Kişi başı bir bilet.**
2. **Serbest aktarım yok.** `transferFrom` her zaman `TransferDisabled` verir.
3. **Satıcı alıcıyı seçemez.** Kalabalık sırada bilet baştakine, kısa sırada kurayla geçer.
4. **Fiyat değişmez.** Alıcı orijinal fiyatı öder, bırakan aynı tutarı alır. İkisi tek işlemdedir.
5. **Organizatör kotası sabit.** Baştan zincire yazılır, artırılamaz.

**10 saniyelik anlatım:** *"Konsere gidemiyorsan biletini kontrata bırakıyorsun. Sıradaki kişi aynı fiyattan alıyor, paran aynı işlemde dönüyor. Karaborsacı ne alıcıyı seçebiliyor ne fiyatı."*

---

## 4. Takas nasıl işliyor?

```
returnTicket
   │
   ├─ sırada 3+ kişi var ve bekleyen iade yok ──► AYNI İŞLEMDE sıranın başına geçer
   │
   └─ aksi hâlde ──► bilet havuza girer
                        │  ilk alıcı gelince sayaç başlar (100 blok ≈ 30 sn)
                        ▼
                     kura bloğu ──► blockhash % aday sayısı ──► kazanan + para iadesi tek işlemde
```

**Kurayı eğmenin yolları ve cevapları**

| Deneme | Kontratın cevabı |
|---|---|
| Sonucu görüp sıraya girmek veya çıkmak | Giriş ve çıkış, zamanı gelen kurayı önce eski listeyle çeker |
| Kura beğenilmeyince iadeden vazgeçmek | Alıcı varken `cancelReturn` → `DrawPending` |
| Kimse yokken süreyi doldurmak | Sayaç iadeyle değil **ilk alıcıyla** başlar |
| Kurayı çekmeyi geciktirmek | `draw` herkese açık. 256 blok geçerse yeni kura kurulur |
| Üç sahte hesapla sırayı kalabalık göstermek | **Kapalı değil.** Kimlik doğrulama gerekir |
| Bloğu üreten doğrulayıcının etkisi | **Kapalı değil.** Gerçek üründe VRF |

---

## 5. Monad uyumu

| Monad kuralı | Projedeki karşılığı |
|---|---|
| Blok 300 ms ([kaynak](https://docs.monad.xyz/developer-essentials/differences)) | `WINDOW_BLOCKS=60` (18 sn), `DRAW_WINDOW=100` (30 sn). Süreler blokla sayılır |
| Reserve Balance: 10 MON altındaki cüzdan 3 blokta bir MON gönderebilir ([kaynak](https://docs.monad.xyz/developer-essentials/reserve-balance)) | MON'u kontrat dağıtır. Deploy betiği her MON gönderiminden önce 5 blok bekler |
| Ücret gas **limitinden**, taban 100 MON-gwei ([kaynak](https://docs.monad.xyz/developer-essentials/gas-pricing)) | Limit = tahmin × 1,15. Yolu değişebilen çağrılarda 1,3-1,9 |
| Soğuk depolama 8.100 gas, 128 slotluk sayfa ([kaynak](https://docs.monad.xyz/developer-essentials/opcode-pricing)) | Etkinlik alanları yan yana paketli. Testnet ücreti anvil ölçümünden yüksek çıkar |
| Herkese açık RPC 20 istek/sn ([kaynak](https://docs.monad.xyz/developer-essentials/testnet)) | Sunucu 16/sn'de kendini sınırlar, yedek uca taşar |
| `eth_getLogs` en çok 100 blok ([kaynak](https://docs.monad.xyz/reference/rpc-differences)) | 99 blokluk parçalar |
| `eth_sendRawTransactionSync` | Gönderim ve makbuz tek istek, desteklenmezse eski yol |
| `latest` henüz oylanmamış bloktur | Ekran için yeterli. Gerçek para kararı `finalized` beklemeli |

**"Neden Monad?" cevabı:** *"Kuramız 100 blok sürüyor: Monad'da 30 saniye, 12 saniyelik bloklarda 20 dakika. Kapı kodumuz 18 saniyede eskiyor. Bu ürün yavaş zincirde çalışır ama kimse kullanmaz."*

**Paralel çalışma sorulursa dürüst cevap:** Aynı etkinliğin sırası ortak veri olduğu için o işlemler sonuçta sırayla işlenir. Farklı etkinlikler birbirini beklemez.

---

## 6. Mimari

```
 Telefon (/)  ── imzalı işlem ──►┐                          ┌─► Siradaki.sol    bilet, sıra, kura, kasa
 Kapı (/#/kapi) imzalı QR        ├─► Sunucu (tek kopya) ───┼─► KayitMasasi.sol toplu kayıt, MON havuzu
 Sahne (/#/sahne) ◄── SSE ───────┤   nonce, gas, iletim     └─► TestTRY.sol     değersiz test parası
 Organizatör (/#/organizator) ──►┘   zamanı gelen kura
```

| Katman | Teknoloji |
|---|---|
| Kontrat | Solidity 0.8.28, OpenZeppelin 5.6.1, Foundry |
| Sunucu | Node 22 + Express + viem, siteyi de aynı adresten yayınlar |
| Ön yüz | Vite + React + TypeScript |
| Veri | Takma ad ve simge JSON dosyasında. Zincire kişisel veri yazılmaz |

### Kontrat fonksiyonları

| Fonksiyon | Kim | Etki |
|---|---|---|
| `createEvent(name, capacity, quota, price, doorsBy)` | Onaylı kişi | Kota ve fiyat kilitlenir |
| `buy` / `joinQueue` / `leaveQueue` | Katılımcı | `leaveQueue` her aşamada çalışır |
| `returnTicket` / `cancelReturn` | Bilet sahibi | Davetiye iade edilemez |
| `draw` | **Herkes** | Zamanı gelen kurayı çeker |
| `setGate` / `invite` / `openDoors` / `endEvent` / `withdraw` | Organizatör | Kota aşılamaz, gelir bir kez çekilir |
| `redeem(tokenId, signedBlock, sig)` | Bilet sahibi | Kapı imzası + en çok 60 blokluk kod |
| `cancelEvent` / `claimRefund` | Organizatör, `doorsBy` sonrası herkes | Herkes parasını geri alır |

### Değişmezler (testle korunur)
1. `publicMinted <= capacity - quota`, `inviteMinted <= quota`. Kota ve fiyat değişmez.
2. Kişi başı en çok bir bilet. Biletli kişi sırada olamaz.
3. **Kasa:** kontrattaki tTRY = çekilmemiş satış geliri + sıradakilerin kilitli parası.
4. Kura ancak ve her zaman, satışta hem iade hem alıcı varken kuruludur.

---

## 7. Denenenler

| Deneme | Sonuç |
|---|---|
| `forge test` | 54/54 (48 birim + 6 değişmez). Her değişmez 30.000 rastgele çağrıyla sınandı |
| Kura adaleti | 10 aday, 300 kura: tanıdığın kazanma sayısı beklenen aralıkta (10-60) |
| Uçtan uca, gerçek tarayıcılar | Kayıt, alım, davetiye, kura, anında takas, reddedilen gönderim, kapı, para iadesi, gelir çekme: hepsi geçti |
| 40 telefon aynı anda, RPC 16 istek/sn ile sınırlı | Kayıt 40/40 (en yavaş 4,7 sn), sıraya giriş 38/38 (en yavaş 5,0 sn) |

Bunlar **yerel zincirde**, 1 saniyelik bloklarla yapıldı. Denenmeyenler: Monad testnet'e deploy, explorer doğrulaması, gerçek telefon kamerası.

---

## 8. Bugün yapılacaklar

`T` = teslim saati: **T = ____**

| Sıra | İş | Kim | Bitti sayılır |
|---|---|---|---|
| 1 | Görevliye sorun: üç kriter, fork adresi, teslim saati, yapay zekâ kuralı, ek MON | Kişi 4 | Cevaplar yazıldı |
| 2 | `npm run keys`, faucet, `npm run deploy` | Kişi 1 | `deployment.json` oluştu |
| 3 | Doğrulama komutlarını çalıştır | Kişi 1 | Explorer'da kaynak kod görünüyor |
| 4 | Fork'a push, Railway/Render'da yayınla | Kişi 3 | Site telefonda HTTPS ile açılıyor |
| 5 | **Gerçek iki telefonla** kura, anında takas ve kapı | Kişi 2 | 10 kapı denemesinin 9'u başarılı |
| 6 | 2-3 kulüp yöneticisine sor (Bölüm 11) | Kişi 4 | Bir gerçek cevap sunumda |
| 7 | README adresleri, 30+ sn video, gönderi | Kişi 4 | Bölüm 1.1 dolu |
| 8 | Üç tam prova. T − 1 saatten sonra yeni özellik yok | Herkes | 3 dakikaya sığıyor |

**MON bütçesi (yaklaşık):** kişi başı 0,15 + sunucu 3 + deploy yaklaşık 1. 40 kişi için **10 MON**. Havuz azsa `.env` içinde `GAS_DROP_MON=0.1` yapın.

**Mainnet önerilmez:** kod denetlenmedi, 10 bonus puan bu riske değmez.

**Yedekler:** Kapı sorun çıkarırsa demodan çıkarın. Salon Wi-Fi'ı çökerse ekip telefonları mobil veriyle devam etsin. Video masaüstünde hazır olsun.

---

## 9. Demo (3 dakika)

**Hazırlık:** Kapasite 4, kota 1. Halka açık 3 bilet ekip telefonlarında. Sahne ekranı projeksiyonda. Demodan önce salonu kaydettirin.

| Süre | Sahne | Söylenecek |
|---|---|---|
| 0:00 | Sorun | "Konsere gidemiyorsun. Biletini güvenle kime devredeceksin? Almak isteyen de karaborsacıya kalıyor." |
| 0:20 | Karaborsacı "Arkadaşıma gönder"e basar, **TransferDisabled** | "Kontrat reddetti. Biz istesek de gönderemeyiz." |
| 0:40 | Bileti bırakır. Salon sıraya girer, sahnede geri sayım | "Tanıdığına da bırakamaz. 30 saniye herkese açık. Girin!" |
| 1:15 | **Kura.** Salondan birinin telefonu turuncuya döner | "Kazananı o da seçmedi, biz de. Para aynı işlemde döndü." |
| 1:35 | İkinci bilet bırakılır, anında sıranın başına geçer | "Sıra kalabalıksa beklemek yok." |
| 1:50 | Explorer'da takas işlemi | "Bilet ve para tek işlemde." |
| 2:05 | Kapı QR'ı, simge | "Ekran görüntüsü 18 saniye sonra geçersiz." |
| 2:25 | Gelir + dürüst sınır | "İlk müşterimiz üniversite kulüpleri. Çok hesap sorununu kimlik doğrulamayla çözeceğiz." |
| 2:50 | Kapanış | "Satıcı alıcıyı seçemez, fiyatı değiştiremez. Adı: Sıradaki." |

Anında takasın çalışması için sırada en az **3 kişi** kalmalı ve bekleyen iade olmamalı.

### Zor sorular
- **"Veritabanıyla olmaz mıydı?"** Olurdu, ama kurayı bizim çektiğimize ve parayı bizim tuttuğumuza güvenirdiniz. Burada kural ve kasa herkesin gözü önünde.
- **"Sunucunuz hile yapabilir mi?"** Bir işlemi iletmeyebilir. Bilet basamaz, sırayı değiştiremez, kazananı seçemez.
- **"Benzerleri var."** Çoğu yeniden satışa fiyat tavanı koyuyor. Bizim farkımız **satıcının alıcıyı seçememesi**.
- **"Elden para alırsa?"** Bileti o kişiye vereceğini garanti edemez.
- **"Blockhash güvenli mi?"** Demo için yeterli, gerçek para için değil. Üründe VRF.
- **"Bir kişi 50 hesap açarsa?"** En zayıf noktamız. Kayıt onayı var, üründe kimlik doğrulama şart.
- **"Kripto ödeme yasak değil mi?"** Demoda değersiz test parası var. Üründe TL lisanslı ödeme kuruluşunda kalacak.

---

## 10. Gönderi taslağı (X / LinkedIn)

> Konsere gidemeyince biletini kime devrediyorsun?
> Sıradaki'de bileti kontrata bırakıyorsun. Yeni sahibini sıra ya da kura belirliyor, fiyat hiç değişmiyor, paran aynı işlemde dönüyor.
> Satıcı alıcıyı seçemez, fiyatı değiştiremez.
> Monad Blitz Kayseri'de bir günde yaptık. [video] [site] [repo]

Etiketlenecek hesapları görevliden öğrenin.

---

## 11. Ticari plan ve hukuk

- **Müşteri:** Organizatör. Katılımcıdan ek ücret alınmaz.
- **İlk pazar:** Üniversite kulüpleri ve küçük salonlar. Sonrası bilet platformlarına altyapı.
- **Gelir (varsayım, test edilmedi):** bilet başına 5 TL. 500 kişilik etkinlikte 2.500 TL, ayda 20 etkinlikte 50.000 TL.
- **Bugün sorulacak üç soru:** Son etkinliğinizde kaç kişi gelmedi? Bilet devrini nasıl çözüyorsunuz? Bunun için bilet başına 5 TL verir miydiniz?

**Hukuki notlar (avukata danışılmalı)**
- Ticari Reklam ve Haksız Ticari Uygulamalar Yönetmeliği, 2022'deki değişiklikle botla toplanan etkinlik biletlerinin satışını hedef alıyor. Yönetmelik 1 Ağustos 2026'da yeniden değişti; güncel metni kontrol edin.
- TCMB düzenlemesi kripto varlıkların ödemede kullanımını yasaklıyor. **tTRY gerçek ürüne taşınamaz.** Para lisanslı kuruluşta kalınca bilet ve para tek işlemde değişemez, ödeme onayını getiren güvenilir bir taraf gerekir. Sorulursa açıkça söyleyin.
- Kimlik veya fotoğraf kullanılacaksa KVKK aydınlatması, rıza ve silme süreci gerekir.

---

## 12. Tehdit modeli

| # | Saldırı | Durum |
|---|---|---|
| T1 | Bileti doğrudan satmak | Kapalı |
| T2 | Fiyatı yükseltmek | Zincirde kapalı |
| T3 | Alıcıyı seçmek | Tek tanıdıkla **kapalı**; 3+ sahte hesapla açık |
| T4 | Telefonu veya hesabı satmak | Görevlinin kapıda simge ve adı eşleştirmesine bağlı |
| T5 | Çok hesap açmak | **Kısmi** (kayıt onayı) |
| T6 | Müşteri adına bot hizmeti | Birincil satışta **açık** |
| T7 | Eski QR | Kapalı (60 blok). Canlı fotoğraf iletimi T4'e bağlı |
| T8 | Organizatörün gizli bilet ayırması | Kota kapalı; takma hesapla alım **açık** |
| T9 | Davetiyeyi paraya çevirmek | Kapalı |
| T10 | Organizatörün ortadan kaybolması | Kapılar açılmadıysa **kapalı** |
| T11 | Kapıyı açıp hemen geliri çekmek | **Açık.** Üründe ödeme etkinlikten sonra yapılır |
| T12 | Sunucu anahtarının çalınması | Sahte kişi onayı ve MON havuzu. Bilet ve kasa güvende |

## 13. Yol haritası (bugün yapılmayacak)
Kimlik doğrulama, VRF, birincil satışta çekiliş, gerçek TL ödemesi, cüzdan kurtarma, gecikmeli gelir ödemesi, bağımsız denetim.

**"Karaborsayı bitirdik" demeyin.** Doğru cümle: *"Karaborsacının bileti istediği kişiye, istediği fiyata satmasını engelliyoruz."*
