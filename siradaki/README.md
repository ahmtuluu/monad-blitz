# Sıradaki

> **Satıcı alıcıyı seçemez, fiyatı değiştiremez.**
> Gidemeyen bileti kontrata bırakır. Kontrat bileti aynı fiyattan sıradakine verir, parayı aynı işlemde bırakana gönderir.

Monad Blitz Kayseri. Tasarım dokümanı: [`../SIRADAKI_BILET_TEKNIK_v4.md`](../SIRADAKI_BILET_TEKNIK_v4.md)

| | |
|---|---|
| Canlı site | https://siradaki-production-a8a01700.up.railway.app |
| Ağ | Monad testnet |
| Siradaki (bilet) | [`0xdbec149bac8482e2160502f1cca276e354820f8b`](https://testnet.monadvision.com/address/0xdbec149bac8482e2160502f1cca276e354820f8b) |
| KayitMasasi (kayıt + MON dağıtımı) | [`0xa06f878d9261c09a8ce40b636ebe70a00c43bfaa`](https://testnet.monadvision.com/address/0xa06f878d9261c09a8ce40b636ebe70a00c43bfaa) |
| TestTRY (değersiz test parası) | [`0x844e87b560ef9800cd7ceedaa502d540a1e7c522`](https://testnet.monadvision.com/address/0x844e87b560ef9800cd7ceedaa502d540a1e7c522) |

## Nasıl çalışır?

1. **Kayıt:** Telefon siteyi açar, takma ad + simge seçer. Cüzdan tarayıcıda oluşur. `KayitMasasi` 20 kişiyi tek işlemde kaydeder, gas için MON ve test parası (tTRY) dağıtır. Ad/simge yalnızca sunucuda tutulur, zincire yazılmaz.
2. **Alım:** Kişi başı bir bilet, sabit fiyat. Biletler bitince sıraya girilir (para kilitlenir, istenince geri alınır).
3. **Bırakma:**
   - Sırada **3+ kişi** varsa ve bekleyen iade yoksa: bilet **anında** sıranın başındakine geçer, para aynı işlemde satıcıya.
   - Sıra kısaysa: bilet havuza girer, ilk alıcı geldiğinde **100 blok** sayılır, sonra `blockhash` ile **kura**. Satıcı tanıdığını sona sokup bileti ona bırakamaz.
4. **Elden satış yok:** `transferFrom`, `approve`, `setApprovalForAll` → `TransferDisabled`.
5. **Kapı:** Kapı cihazı işlem göndermez. 5 sn'de bir `(kontrat, chainId, etkinlik, blok)` imzalı QR gösterir. Telefon sitenin içindeki okuyucuyla okutup `redeem` eder. Kod 60 blok (~18 sn) geçerlidir, ekran görüntüsü işe yaramaz.
6. **Güvence:** Organizatör kapıları `doorsBy` zamanına kadar açmazsa **herkes** iptal edebilir; herkes parasını `claimRefund` ile alır. Gelir yalnızca kapılar açıldıktan sonra, bir kez çekilir.

## Ekranlar

| Adres | Kim |
|---|---|
| `/` | Katılımcı telefonu |
| `/#/kapi` | Kapıdaki tablet/laptop (imzalı QR) |
| `/#/sahne` | Projeksiyon: sıra, havuz, kura geri sayımı, kura animasyonu, canlı zincir akışı |
| `/#/organizator` | Etkinlik aç, davetiye, kapı ekle, kapıları aç, gelir çek, iptal |

Belirli bir etkinlik için `?e=<id>` ekleyin: `/#/sahne?e=2`.

## Klasörler

```
contracts/   Foundry: Siradaki.sol, KayitMasasi.sol, TestTRY.sol + testler
server/      Node + Express + viem: imzalı işlem iletimi, toplu kayıt, SSE, kura tetikleyici
web/         Vite + React + TS
scripts/     keys, deploy, approve-organizer, e2e, load
shared/      ABI'ler (sunucu ve web; Docker'da forge gerekmesin diye depoda)
```

## Çalıştırma

Gerekenler: Node 22+, [Foundry](https://book.getfoundry.sh/getting-started/installation) (yalnızca kontrat testi/deploy için).

```bash
cd siradaki
npm install
npm run contracts:test        # 54 test (48 birim + 6 değişmez)
npm run keys                  # .env oluşturur, deployer ve sunucu anahtarını üretir (ekrana yazmaz)
#   -> yazdırılan deployer adresine faucet'ten MON yükleyin (havuz 6 + sunucu 3 + deploy ~1)
npm run deploy                # 3 kontrat + roller + MON dağıtımı, deployment.json yazar, doğrulama komutlarını basar
npm run build && npm start    # http://localhost:8787
```

Organizatör sayfasındaki cüzdanı onaylamak için: `npm run approve-organizer -- 0xADRES` (ya da deploy öncesi `.env` → `ORGANIZER_ADDRESSES`).

**deployment.json'u commit edin**: canlı sunucu kontrat adreslerini buradan okur. `.env`'i asla commit etmeyin.

### Testler

```bash
npm run contracts:test                 # Foundry
BASE_URL=http://localhost:8787 npm run e2e      # uçtan uca: yalnızca sunucu API'si (telefonlar gibi)
BASE_URL=http://localhost:8787 N=40 node --env-file=.env scripts/load.mjs   # 40 telefon aynı anda
```

Yerelde denemek için: `anvil --block-time 0.3` açın, `.env`'de `RPC_URL=http://127.0.0.1:8545`, `RPC_URLS=` (boş), `REGISTER_MAX_PER_HOUR=10000` ve anvil'in test anahtarlarını kullanın.

### Canlı site (Railway / Render)

- Kök dizin: `siradaki`, Dockerfile otomatik bulunur.
- Ortam değişkenleri: `SERVER_KEY`, `RPC_URLS` (virgülle, en az iki adres), `REGISTER_CODE` (**zorunlu**, boşsa canlıda kayıt kapalıdır), isteğe bağlı `REGISTER_MAX_PER_HOUR` (varsayılan 60).
- `/app/data` yoluna kalıcı disk (volume) bağlayın: takma adlar orada. Bağlanmazsa her yayında silinir.
- **Tek kopya** çalıştırın: sunucu kendi nonce sırasını tutar.
- Kamera (QR okuyucu) HTTPS ister; Railway/Render bunu verir.

## Monad'a özel kararlar

| Konu | Karar |
|---|---|
| 300 ms blok | Kapı kodu 60 blok (~18 sn) geçerli, QR 5 sn'de bir; kura penceresi 100 blok (~30 sn) |
| Ücret gas **limitinden** kesilir | Limit = tahmin × 1,15; yolu değişebilen çağrılarda (sıra, bırakma, kura) × 1,9 |
| Reserve Balance | Sunucu MON göndermez; `KayitMasasi` kontratı dağıtır. Deploy betiği her MON gönderiminden önce 5 blok bekler |
| Herkese açık RPC ~20 istek/sn | Sunucu 16/sn ile sınırlar, yedek uca geçer; telefonlar RPC'ye hiç gitmez |
| `eth_getLogs` en çok 100 blok | 99 blokluk parçalar |
| `eth_sendRawTransactionSync` | Varsa gönderim + makbuz tek istek; yoksa eski yol |

## Ölçümler (yerel anvil, 300 ms blok, sunucu 16 istek/sn sınırında)

| Senaryo | Sonuç |
|---|---|
| 40 telefon aynı anda kayıt | 40/40, toplu işlemle ~3–8 sn |
| 40 telefon aynı anda "al" (kapasite 20) | 20 bilet, 20 `SoldOut`, fazla satış yok; p50 ~8,5 sn (RPC sınırı) |
| 20 kişi aynı anda sıraya | 20/20, ~3 sn |
| 5 kişi aynı anda bırakır (kalabalık sıra) | 5/5, sıranın ilk 5'i aldı, ~0,3 sn |
| Uçtan uca senaryo | 33/33 kontrol |

**Monad testnet, canlı site (2 cüzdan):** işlemler 0,9–1,5 sn, bırakma → kura → yeni sahip 32 sn. Çok telefonlu testnet ölçümü henüz yapılmadı.

## Sınırlar (dürüstçe)

- tTRY değersiz test parasıdır. Türkiye'de kripto varlıkla ödeme yasaktır; gerçek üründe ödeme TL ile, zincir yalnızca sahiplik ve kural katmanıdır.
- Kura `blockhash` kullanır: blok üreticisi teorik olarak etkileyebilir. Bilet fiyatında bu saldırı ekonomik değildir; gerçek üründe VRF.
- Tarayıcıda tutulan anahtar: telefon değişirse bilet kaybolur (demo için kabul).
- Kapı imzası 18 sn içinde paylaşılırsa uzaktan okutulabilir; ama bilet yine yalnızca sahibinin cüzdanından ve bir kez kullanılır.
