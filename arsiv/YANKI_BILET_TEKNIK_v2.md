# Yankı Bilet: Teknik Tasarım Dokümanı (v2)

> Karaborsaya geçit vermeyen, kapıda **sesle** doğrulanan ve **kişiye bağlı** konser bileti.
> Monad Blitz hackathonu için tek günlük MVP + gerçek ürüne giden yol.

**v2'de değişenler**
- Takımın bulduğu iki açık ("botlar yine hızlı davranır" ve "firmalar kendi karaborsasını kurar") için seçilen çözüm eklendi: **bilet = kişi** (kapıda ad + fotoğraf eşleşmesi) ve **zincirde sabit organizatör kotası** (Bölüm 2).
- Arkadaşa bilet alma (2. biletin isimli atanması) eklendi.
- Sözleşme, API, tehdit modeli, testler, MVP sırası ve demo buna göre güncellendi.

---

## 0. Bu dosyayı okuyan yapay zeka asistanına (Claude Code) not

- Bu dosya projenin **tek doğruluk kaynağıdır**. Kod yazarken buradaki isimleri, rolleri ve kuralları kullan.
- Kapsamın dışına çıkma. Belirsiz ya da riskli bir nokta görürsen açıkça söyle ve kısa bir alternatif öner.
- **Monad'a özel değerleri uydurma.** Bölüm 3'teki değerler hazırlandığı tarihte resmi dokümantasyondan alındı. Deploy öncesi https://docs.monad.xyz adresinden tekrar doğrula.
- Bu dosya aynı zamanda **açık arama** için kullanılacak. Bölüm 11 (tehdit modeli) ve Bölüm 12 (bilinen açıklar ve açık sorular) listesini kodla karşılaştır. Kodda bu kuralları ihlal eden ya da burada hiç düşünülmemiş bir durum bulursan raporla.
- Öncelik: **önce çalışsın, sonra güzelleşsin.** Her adımda neyi neden yaptığını ve nasıl test edileceğini kısaca yaz.

---

## 1. Ürün özeti

### Problem
- Popüler konser biletleri dakikalar içinde tükeniyor. Botlar topluyor, ilan sitelerinde katlanmış fiyatla satılıyor.
- Türkiye'de Ticaret Bakanlığı 2022'de etkinlik biletlerinin yeniden veya daha yüksek fiyatla satışa sunulmasını haksız ticari uygulama sayarak yasakladı. **Kural var ama teknik olarak uygulayan bir sistem yok.**
- Ekran görüntüsü alınan QR biletlerle sahtecilik yapılıyor.

### Çözüm (beş kural)
1. **Kişi başı limit:** Bilet doğrulanmış kişiye bağlı, cüzdana değil.
2. **Serbest aktarım yok:** Bilet başka adrese gönderilemez. Gidemeyen kişi bileti **iade havuzuna** bırakır, bilet **bekleme listesinde sıradaki kişiye orijinal fiyatla** geçer. **Satıcı alıcıyı seçemez.**
3. **Kapıda sesle giriş:** Kapı cihazı birkaç saniyede bir değişen **ultrasonik ses kodu** yayınlar, kodun hash'i o anda zincire yazılır. Katılımcının telefonu kodu duyar ve bileti zincirde "kullanıldı" yapar. Ekran görüntüsü, fotoğraf ya da ses kaydı işe yaramaz.
4. **Bilet = kişi (v2):** Kayıtta alınan ad + selfie, kapıda ✅ ile birlikte görevlinin ekranında çıkar. Görevli karşısındaki kişiyle karşılaştırır. **Hesap ya da cüzdan satmak bu yüzden işe yaramaz.**
5. **Organizatör kotası zincirde sabit (v2):** Organizatörün davetiye/sponsor için ayırabileceği bilet sayısı etkinlik oluşturulurken zincire yazılır ve sonradan artırılamaz. Herkes panelde görür.

### Slogan
*"Yasak kağıtta var, biz koda yazdık."*

### Temel ilke
**Para ve kişisel veri zincir dışında. Kurallar, sahiplik, kota ve kapı kanıtı zincirde.**
- Ödeme TL ile, zincir dışında yapılır. Türkiye'de kripto varlıkların ödemede kullanılması 2021'den beri yasak (TCMB yönetmeliği). Kripto **asla ödeme aracı değildir**.
- Telefon, ad soyad, fotoğraf zincire **asla** yazılmaz (KVKK).

---

## 2. Takımın bulduğu açıklar ve seçilen çözüm

### Açık 1: "Botlar yine hızlı davranıp biletleri kapatabilir"
### Açık 2: "Firmalar kendi karaborsasını kurabilir"

**Kök neden:** İki açık da sonunda aynı yere çıkıyor. Bilet aktarılamadığı ve ikinci el yalnızca bilet fiyatından yapılabildiği için, bot ya da karaborsacı firmanın kâr etmesinin **tek yolu hesabı/cüzdanı satmak**. Biletin kendisini değil, bileti tutan hesabı satıyor.

**Seçilen çözüm: bilet = kişi + zincirde sabit organizatör kotası.**

| Neden bunu seçtik | Açıklama |
|---|---|
| En kolay | Kapıdaki kimlik eşleşmesi tamamen zincir dışı: backend'den ad + fotoğraf çekip görevli ekranında göstermek. Sözleşmeye dokunmuyor. Kota ise sözleşmede iki sayaç. |
| En etkili | Botun ve karaborsacı firmanın kâr yolunu kökten kapatıyor. Bot 500 bilet alsa bile kapıdan yalnızca kendi yüzüyle girebilir, satacak bir şey kalmaz. Botun hızı bu durumda önemini yitirir. |
| Demoda gösterilebilir | "Hesabı satın alan kişi kapıda başkasının fotoğrafıyla karşılaşıyor" sahnesi 5 saniyede anlaşılır. |

**Organizatör kotası neyi çözüyor?** Organizatör `ORGANIZER` rolünde, bilet basamaz. Yalnızca baştan açıklanmış kota kadar davetiye talep edebilir. Davetiyeler de aktarılamaz, kişiye bağlıdır ve yalnızca havuza bırakılabilir. Organizatörün biletleri saklayıp kendi karaborsasını kurması bu sayede mümkün değil.

**Neden şimdilik kayıt + çekiliş değil?** Çekiliş botun hız avantajını kaldırır ama zincirde güvenilir rastgelelik (commit-reveal veya VRF) ve kazanan listesinin Merkle köküyle basım gerektirir. Bu tek günde riskli. Ayrıca bilet = kişi kuralı botun **kâr güdüsünü** zaten öldürdüğü için hız avantajı pratikte işe yaramaz hale gelir. Çekiliş yol haritasında (Bölüm 16), özellikle **platformun kendisine güveni azaltmak** için.

**Dürüst sınırlar (sunumda söylenecek):**
- Kapıda görevli kontrolü insan hatasına açık. Kalabalık kapıda dikkatli bakılmayabilir.
- Selfie kişisel veri. Açık rıza, saklama süresi ve "etkinlik bitince sil" kuralı gerekir. Fotoğraf yalnızca görevlinin gözle karşılaştırması için gösterilir, otomatik yüz tanıma yapılmaz. Hukuki görüş alınmalı (#L3).
- Platform (`MINTER` rolündeki backend) hâlâ güvenilen taraf. Bunu azaltmak için çekiliş + Merkle basımı yol haritasında.

---

## 3. Monad'a özel bilgiler (deploy öncesi tekrar doğrula)

| Değer | İçerik | Kaynak |
|---|---|---|
| Ağ adı | Monad Testnet | docs.monad.xyz/developer-essentials/testnet |
| Chain ID | `10143` (`0x279f`) | aynı |
| Para birimi | MON | aynı |
| Public RPC | `https://testnet-rpc.monad.xyz` | aynı |
| WebSocket | `wss://testnet-rpc.monad.xyz` | aynı |
| Faucet | https://faucet.monad.xyz | aynı |
| Explorer | https://testnet.monadvision.com | docs.monad.xyz/guides/add-monad-to-wallet/testnet |
| Blok süresi | ~400 ms (viem `monadTestnet` tanımı) | viem chains/definitions/monadTestnet |
| viem | `import { monadTestnet } from 'viem/chains'` | viem |

### Gas kuralı (ÇOK ÖNEMLİ)
- Monad'da ücret **harcanan gas'a göre değil, gas limitine göre** kesilir: `value + gas_price * gas_limit`.
  Kaynak: https://docs.monad.xyz/developer-essentials/gas-pricing ve /differences
- Gas limitini gelişigüzel yüksek verme. Her fonksiyon için Foundry testlerinde gas'ı ölç ve **sabit limit = ölçüm × ~1.15** olarak `packages/shared/gas.ts` içinde tut.
- Dokümantasyon `eth_estimateGas` sonucuna küçük bir pay eklemeyi öneriyor (başlangıç önerisi ~%7,5).
- Maliyet referansı: minimum taban ücretle 200.000 gas'lık işlem ≈ 0,02 MON.
- İşlem tipi 4 (EIP-7702) destekleniyor. Gerçek üründe gas sponsorluğu için değerlendirilebilir.

---

## 4. Mimari

```
                       ┌────────────────────────────────────┐
                       │        YankiTicket sözleşmesi      │
                       │          (Monad testnet)           │
                       └──▲────────▲──────────▲──────────▲──┘
     createEvent/mint/    │        │          │          │ olaylar (event logs)
     completeResale/...   │        │setChallenge         │
   ┌──────────────────────┴──┐  ┌──┴──────────────┐  ┌───┴────────────────┐
   │ Backend (Node+Express)  │  │ Kapı cihazı     │  │ Şeffaflık paneli   │
   │ - MINTER relayer cüzdanı│◀─┤ (laptop/telefon)│  │ (React, olay dinler)│
   │ - sahte ödeme webhook   │  │ - GATE cüzdanı  │  └────────────────────┘
   │ - faucet (test MON)     │  │ - ggwave yayın  │
   │ - Supabase: kullanıcı,  │  │ - ✅ + ad + foto│◀── GET /api/gate/holder (imzalı istek)
   │   ad, selfie (Storage)  │  └──────┬──────────┘
   └──────────▲──────────────┘         │ ultrasonik ses kodu
              │ REST                    ▼
   ┌──────────┴──────────────────────────────────────┐
   │ Katılımcı web uygulaması (mobil, React)         │
   │ - SMS giriş + ad + selfie, gömülü cüzdan        │
   │ - bilet al (kendine/arkadaşına), iade, bekleme  │
   │ - kapı modu: mikrofon → ggwave çöz → redeem tx  │──── redeem(...) ──▶ sözleşme
   └─────────────────────────────────────────────────┘
```

---

## 5. Teknoloji yığını

| Katman | Teknoloji | Not |
|---|---|---|
| Sözleşme | Solidity ^0.8.24, OpenZeppelin v5 (`ERC721`, `AccessControl`, `EIP712`, `ECDSA`) | Foundry ile test/deploy |
| Zincir istemcisi | viem | `monadTestnet` hazır tanımı |
| Ön yüz | Vite + React + TypeScript, React Router | Tek uygulama, rotalara ayrılmış |
| Ses | **ggwave** (tarayıcı/WASM sürümü) | Ultrasonik mod + duyulabilir yedek mod |
| Mikrofon | Web Audio API, `getUserMedia` | **HTTPS zorunlu** |
| Selfie | `<input type="file" accept="image/*" capture="user">` | Tarayıcı ön kamerayı açar, ek kütüphane gerekmez |
| Backend | Node.js + Express + TypeScript | Relayer, sahte ödeme, faucet, kapı kimlik ucu |
| Veritabanı/Giriş/Dosya | Supabase (Postgres + Auth + **Storage** özel bucket) | Hackathonda sabit SMS kodu |
| Yerel HTTPS | `ngrok` / `cloudflared` tüneli veya `vite --https` + mkcert | Telefonla test için şart |
| Gerçek ürün (sonra) | iyzico (ödeme/iade), Privy/Dynamic (gömülü cüzdan), Envio HyperIndex (indeksleme) | MVP'de yok |

---

## 6. Depo yapısı

```
yanki-bilet/
├── CLAUDE.md                     # bu dosya
├── contracts/                    # Foundry
│   ├── src/YankiTicket.sol
│   ├── test/YankiTicket.t.sol
│   ├── test/Invariants.t.sol
│   ├── script/Deploy.s.sol
│   └── foundry.toml
├── server/                       # Node + Express
│   ├── src/index.ts
│   ├── src/relayer.ts            # MINTER cüzdanı, sıralı nonce kuyruğu
│   ├── src/routes/auth.ts        # giriş + ad + selfie yükleme
│   ├── src/routes/tickets.ts     # satın alma, iade, bekleme listesi, davetiye
│   ├── src/routes/gate.ts        # kapı cihazına bilet sahibinin ad + fotoğrafı
│   ├── src/routes/faucet.ts
│   └── src/db.ts                 # Supabase istemcisi
├── web/                          # Vite + React
│   ├── src/routes/Signup.tsx     # telefon, ad, selfie
│   ├── src/routes/Event.tsx      # etkinlik sayfası + satın al (kendine / arkadaşına)
│   ├── src/routes/MyTickets.tsx  # biletlerim, iade et
│   ├── src/routes/Enter.tsx      # KATILIMCI kapı modu (mikrofon)
│   ├── src/routes/Gate.tsx       # KAPI cihazı (ses yayını + ✅ + ad + foto)
│   ├── src/routes/Stats.tsx      # şeffaflık paneli (kota dahil)
│   ├── src/routes/Organizer.tsx  # etkinlik oluştur, kapı yetkilendir, davetiye talep et
│   ├── src/lib/wallet.ts         # gömülü cüzdan
│   ├── src/lib/sound.ts          # ggwave sarmalayıcı (encode/decode)
│   └── src/lib/chain.ts          # viem client'ları
└── packages/shared/
    ├── abi.ts
    ├── config.ts                 # adresler, chain, WINDOW, slot süresi
    └── gas.ts                    # fonksiyon başına sabit gas limitleri
```

### Ortam değişkenleri
```
# server/.env
RPC_URL=https://testnet-rpc.monad.xyz
CHAIN_ID=10143
CONTRACT_ADDRESS=0x...
MINTER_PRIVATE_KEY=0x...        # asla commit etme
FAUCET_PRIVATE_KEY=0x...        # MINTER'dan ayrı olması önerilir
FAUCET_AMOUNT_MON=0.05
SUPABASE_URL=...
SUPABASE_SERVICE_KEY=...
SELFIE_BUCKET=selfies           # ÖZEL bucket, public değil
BUYER_ID_SALT=...               # buyerId hash'i için gizli tuz

# web/.env
VITE_RPC_URL=https://testnet-rpc.monad.xyz
VITE_CONTRACT_ADDRESS=0x...
VITE_API_URL=https://<tünel-adresi>
```

### Supabase tabloları
```sql
users(id uuid pk, phone text unique, full_name text, selfie_path text,
      address text unique, consent_at timestamptz, created_at timestamptz)
event_meta(event_id int pk, title text, venue text, starts_at timestamptz)
payments(id uuid pk, user_id uuid, event_id int, token_id int null,
         kind text check (kind in ('primary','resale')), status text, created_at timestamptz)
gate_lookups(id uuid pk, gate_address text, token_id int, at timestamptz)   -- denetim izi
```

---

## 7. Akıllı sözleşme: `YankiTicket.sol`

### 7.1 Roller
| Rol | Kim | Yetki |
|---|---|---|
| `DEFAULT_ADMIN_ROLE` | Deploy eden ekip cüzdanı | Rol verme/alma |
| `ORGANIZER_ROLE` | Organizatör | Etkinlik oluşturma, kapı cihazı yetkilendirme. **Bilet basamaz.** |
| `MINTER_ROLE` | Backend relayer | Basım (halka açık + kota içi davetiye), bekleme listesine ekleme, ikinci el satışı tamamlama |
| Kapı cihazı | `isGate[eventId][addr]` (etkinlik bazında) | Ses kodu hash'i yazma (`setChallenge`) |

### 7.2 Veri yapıları
```solidity
struct Event {
    address organizer;
    uint32  capacity;         // toplam kapasite (kota dahil)
    uint32  organizerQuota;   // v2: davetiye/sponsor üst sınırı, SONRADAN DEĞİŞMEZ
    uint32  publicMinted;     // halka açık basılan
    uint32  inviteMinted;     // kota içinden basılan
    uint64  priceKurus;       // fiyat tavanı referansı (TL kuruş)
    uint8   perBuyerLimit;    // örn. 2 (satın alan kişi başına)
    uint64  doorsOpen;
    uint64  endTime;
    bool    exists;
}

struct Ticket {
    uint256 eventId;
    bytes32 holderId;         // bileti KULLANACAK kişi: hash(BUYER_ID_SALT, users.id)
    bool    isInvite;         // v2: kota içi davetiye mi (şeffaflık için)
    bool    used;
    bool    listed;
    address reservedFor;
    uint64  reservedUntil;
}

struct Challenge {
    bytes32 codeHash;         // keccak256(abi.encodePacked(eventId, gateId, slot, code))
    uint64  setBlock;
}

mapping(uint256 => Event)  public events;
mapping(uint256 => Ticket) public tickets;
mapping(uint256 => mapping(bytes32 => uint8)) public purchasedBy; // eventId => satın alan => adet (halka açık)
mapping(uint256 => mapping(bytes32 => uint8)) public heldBy;      // eventId => kullanacak kişi => adet
mapping(uint256 => mapping(address => bool)) public isGate;
mapping(uint256 => mapping(uint32 => mapping(uint64 => Challenge))) public challenges;

mapping(uint256 => address[]) internal waitlist;
mapping(uint256 => uint256)   public  waitHead;
mapping(uint256 => mapping(address => bool)) public inWaitlist;
mapping(address => bytes32) public holderIdOf;                   // waitlist için adres → holderId

mapping(address => uint256) public sigNonces;                    // EIP-712 replay koruması

uint64 public constant RESERVATION_TTL = 15 minutes;
uint64 public constant WINDOW_BLOCKS   = 10;                     // ~4 sn @400ms, bkz. 9.2
uint8  public constant MAX_HELD_PER_PERSON = 2;                  // bir kişi en fazla 2 bilet kullanabilir
```

### 7.3 Fonksiyonlar

| Fonksiyon | Çağıran | Kontroller | Etki / Olay |
|---|---|---|---|
| `createEvent(capacity, organizerQuota, priceKurus, perBuyerLimit, doorsOpen, endTime)` | ORGANIZER | `organizerQuota <= capacity`, zamanlar mantıklı | `EventCreated` (kota dahil) |
| `setGate(eventId, gate, bool)` | etkinliğin organizatörü | — | `GateSet` |
| `mint(eventId, to, holderId, purchaserId)` | MINTER | etkinlik var, `publicMinted < capacity - organizerQuota`, `purchasedBy[e][purchaserId] < perBuyerLimit`, `heldBy[e][holderId] < MAX_HELD_PER_PERSON`, `now < doorsOpen` | NFT basılır, sayaçlar artar, `TicketMinted(isInvite=false)` |
| `mintInvite(eventId, to, holderId)` | MINTER (organizatör panelden talep eder, backend organizatörü doğrular) | `inviteMinted < organizerQuota`, `heldBy` limiti, `now < doorsOpen` | `TicketMinted(isInvite=true)` |
| `listForReturn(tokenId, deadline, sig)` | herkes (relayer gönderir) | EIP-712 `ListForReturn(tokenId, nonce, deadline)` imzası bilet sahibine ait, `deadline` geçmemiş, `!used`, `!listed`, `now < doorsOpen` | `sigNonces[owner]++`, `listed = true`, kuyruk doluysa `_reserveNext`, `ReturnedToPool` |
| `joinWaitlist(eventId, user, holderId)` | MINTER | `!inWaitlist[e][user]`, `heldBy[e][holderId] < MAX_HELD_PER_PERSON` | kuyruğa ekle, `WaitlistJoined`, havuzda boş bilet varsa `_reserveNext` |
| `completeResale(tokenId)` | MINTER (TL ödemesi gelince) | `listed`, `reservedFor != 0`, `now <= reservedUntil` | iç aktarım → `reservedFor`, `holderId` = alıcının holderId'si, `heldBy` satıcı −1 / alıcı +1, `listed=false`, `Resold` |
| `expireReservation(tokenId)` | herkes | `reservedFor != 0`, `now > reservedUntil` | `ReservationExpired`, `_reserveNext` |
| `setChallenge(eventId, gateId, slot, codeHash)` | `isGate[eventId][msg.sender]` | `doorsOpen <= now <= endTime`, slot boş | `ChallengeSet` |
| `redeem(tokenId, gateId, slot, code)` | **bilet sahibi** (`msg.sender == ownerOf`) | `!used`, `!listed`, `doorsOpen <= now <= endTime`, hash eşleşiyor, `block.number - setBlock <= WINDOW_BLOCKS` | `used = true`, `TicketRedeemed` |
| `_update` (ERC721 override) | — | yalnızca basım (`from == 0`) veya `_internalTransfer` bayrağı açıkken | aksi halde `revert TransferDisabled()` |

**Arkadaşa bilet (v2):** Ali iki bilet alıp birini Ayşe'ye vermek istiyorsa, satın alma sırasında Ayşe'nin telefon numarasını girer. Ayşe'nin hesabı (ad + selfie) yoksa önce kayıt olması gerekir. İkinci bilet doğrudan **Ayşe'nin adresine ve holderId'sine** basılır, Ali'nin `purchasedBy` sayacına sayılır. Bilet kimin yüzüyle kapıdan gireceğini satın alma anında belirler.

`_reserveNext(eventId, tokenId)`: kuyruktaki ilk geçerli adresi alır (`waitHead++`), `reservedFor/reservedUntil` atar, `Reserved` yayınlar. Satıcının kendisi ve `heldBy` limiti dolmuş adresler atlanır. **En fazla 10 atlama**, kalanı sonraki çağrıya bırakılır (#C4).

### 7.4 Olaylar
```
EventCreated(eventId, organizer, capacity, organizerQuota, priceKurus)
GateSet(eventId, gate, allowed)
TicketMinted(eventId, tokenId, to, isInvite)
ReturnedToPool(eventId, tokenId, seller)
WaitlistJoined(eventId, user, position)
Reserved(eventId, tokenId, user, until)
ReservationExpired(eventId, tokenId, user)
Resold(eventId, tokenId, from, to)
ChallengeSet(eventId, gateId, slot, setBlock)
TicketRedeemed(eventId, tokenId, gateId, slot)
```

### 7.5 Özel hatalar
`TransferDisabled, NotOwner, BadSignature, Expired, CapacityFull, QuotaFull, BuyerLimit, HolderLimit, AlreadyUsed, AlreadyListed, NotListed, NotReserved, ReservationActive, BadCode, StaleCode, NotGate, OutsideDoorWindow, SalesClosed, AlreadyInWaitlist`

### 7.6 Değişmezler (invariant testleri bunları doğrulamalı)
1. `publicMinted <= capacity - organizerQuota`
2. `inviteMinted <= organizerQuota`
3. `organizerQuota` etkinlik oluşturulduktan sonra **hiçbir fonksiyonla** değişmez.
4. `purchasedBy[e][x] <= perBuyerLimit` ve `heldBy[e][x] <= MAX_HELD_PER_PERSON`
5. Bir bilet en fazla bir kez `used = true` olur. `used` bilet aktarılamaz, havuza giremez.
6. Basım ve `completeResale` dışında hiçbir yol `ownerOf` değerini değiştiremez.
7. `listed == false` iken `reservedFor == address(0)`
8. Aynı `(eventId, gateId, slot)` için `codeHash` bir kez yazılır.
9. `redeem` yalnızca `WINDOW_BLOCKS` içindeki bir challenge ile başarılı olur.
10. Satıcı kendi bileti için rezervasyon alamaz.
11. `completeResale` sonrası `tickets[id].holderId` alıcınınkine eşittir (kapıda doğru kişinin fotoğrafı çıkar).

---

## 8. Uçtan uca akışlar (müşteri gözünden + arka plan)

### 8.1 Organizatör etkinlik açar
1. `/organizer` formu: ad, kapasite (500), **davetiye kotası (30)**, fiyat (1.500 TL), kişi başı limit (2), kapı açılış ve bitiş.
2. Metadata Supabase'e, sayısal alanlar zincire: `createEvent(...)`. Kota artık değiştirilemez ve panelde herkese görünür.
3. Kapı cihazlarını yetkilendirir: `setGate(eventId, gateAddress, true)`.
4. Davetiye vermek isterse panelden kişinin telefonunu girer → backend `mintInvite(...)` çağırır. Kota dolunca `QuotaFull`.

### 8.2 Katılımcı kayıt olur (v2: ad + selfie)
1. Telefon + SMS kodu (hackathonda sabit `123456`).
2. **Ad soyad** girer ve **selfie** çeker (ön kamera). Açık rıza onay kutusu: "Fotoğrafım yalnızca kapıda görevli tarafından kimlik kontrolü için gösterilecek ve etkinlikten sonra silinecek."
3. Selfie Supabase Storage'daki **özel** bucket'a yüklenir. Public URL **yok**.
4. Tarayıcıda gömülü cüzdan: `generatePrivateKey()` → `localStorage['yanki_pk']`. Özel anahtar kullanıcıya gösterilmez ve dışa aktarma seçeneği sunulmaz.
5. `users` satırı yazılır. `holderId = keccak256(BUYER_ID_SALT, users.id)`. Telefonun hash'i **kullanılmaz** (#P1).
6. Faucet adrese `FAUCET_AMOUNT_MON` gönderir (kapıda `redeem` gas'ı için).

### 8.3 Satın alma
1. "1 bilet al" veya "2 bilet al → 2. bilet kimin için? (telefon)".
2. Sahte ödeme ekranı → `POST /api/purchase {eventId, recipients: [selfUserId, friendUserId?]}`.
3. Backend her alıcı için `mint(eventId, recipientAddress, recipientHolderId, purchaserId)` gönderir.
4. Makbuz → "🎟️ Biletin hazır". Bilet ekranında **biletin sahibinin adı ve fotoğrafı** görünür. Kullanıcı kapıda kiminle eşleşeceğini önceden bilir.

### 8.4 İade ve ikinci el
1. "Gidemiyorum" → cüzdan EIP-712 `ListForReturn(tokenId, nonce, deadline)` imzalar.
2. `POST /api/return {tokenId, deadline, sig}` → relayer `listForReturn(...)`.
3. Kuyrukta kişi varsa bilet 15 dk ona ayrılır (`Reserved`).
4. Backend `Reserved` olayını dinler → alıcıya "Bilet senin için ayrıldı, 15 dk içinde öde".
5. Alıcı öder → `POST /api/resale/pay {tokenId}` → relayer `completeResale(tokenId)` → `Resold`. Biletin `holderId`'si artık alıcının. Kapıda **alıcının fotoğrafı** çıkar.
6. Satıcının orijinal ödemesi iade edilir (hackathonda ekranda "iade edildi").
7. Süre dolarsa backend cron `expireReservation(tokenId)` çağırır.
8. Bekleme listesine giriş: `POST /api/waitlist {eventId}` → relayer `joinWaitlist(...)`.

### 8.5 Kapıda sesle giriş + kimlik eşleşmesi

**Katılımcı ne görür:** "Girişe hazırım" → mikrofon izni → 1-3 sn içinde büyük yeşil ✅, bilete özel renk + 2 harflik kod (örn. 🟣 "KM").

**Görevli ne görür (v2):** Kapı ekranında aynı anda 🟣 "KM" + **bilet sahibinin adı ve fotoğrafı**. Görevli üç şeyi kontrol eder: renk/kod katılımcının telefonuyla aynı mı, fotoğraftaki kişi karşısındaki kişi mi. Uyuşmazsa "Reddet" butonu (bkz. #K7).

**Kapı cihazında (`/gate`), her slotta (3 sn):**
1. 6 baytlık rastgele `code` (`crypto.getRandomValues`).
2. `codeHash = keccak256(abi.encodePacked(eventId, gateId, slot, code))`
3. `setChallenge(...)` gönder ve **makbuzu bekle**.
4. `(v, eventId, gateId, slot, code)` paketini ggwave ile yayınla (ultrasonik, ayarlardan duyulabilir moda geçilebilir).
5. `TicketRedeemed` olaylarını dinle. Her olay için:
   - renk/kodu `keccak256(tokenId, slot)` ilk baytlarından hesapla,
   - `GET /api/gate/holder?event=..&token=..` ile ad + fotoğrafı çek,
   - büyük göster.

**Katılımcı telefonunda (`/enter`):**
1. `getUserMedia({audio: true})` → Web Audio → ggwave decode.
2. Kullanıcının bu etkinlikteki kullanılmamış biletini bul.
3. `redeem(tokenId, gateId, slot, code)` gönder (kendi cüzdanından).
4. Makbuz → ✅ + renk/kod. `StaleCode` → otomatik yeniden dinle.

**Kapı kimlik ucu `GET /api/gate/holder`:**
- İstek, kapı cihazının cüzdanıyla imzalanır: `sign("gate-lookup:{eventId}:{tokenId}:{timestamp}")`.
- Backend imzadan adresi çıkarır ve **zincirden** `isGate[eventId][addr]` kontrol eder. Zaman damgası 30 sn'den eski ise reddeder.
- Yalnızca `TicketRedeemed` olayı **son 60 saniyede** gerçekleşmiş biletler için yanıt verir. Kapı cihazı rastgele bilet sorgulayıp kişisel veri toplayamaz.
- Yanıt: `{fullName, selfieSignedUrl (60 sn geçerli)}`. Her sorgu `gate_lookups` tablosuna yazılır.

**Paket formatı (ggwave payload, ~17 bayt):**
```
v(1) | eventId(4) | gateId(2) | slot(4) | code(6)
```
ggwave yük kapasitesi ve modların hızları kütüphanenin güncel README'sinden doğrulanmalı.

**Neden güvenli?**
- Ekran görüntüsü/fotoğraf yok. Ses kaydı birkaç saniye sonra işe yaramaz.
- Kod zincirde yalnızca hash olarak durur.
- Kapı cihazı geriye dönük giriş ekleyemez.
- Aynı bilet iki kapıdan aynı anda kullanılırsa ikinci `redeem` `AlreadyUsed` ile revert eder.
- **Hesap satın alan kişi kapıdan giremez:** ✅ alsa bile görevli ekranında başkasının fotoğrafı çıkar.

### 8.6 Kapı cihazı kurulumu
1. Görevli `/gate?event=7` açar → tarayıcıda kapı cüzdanı oluşur, adresi ekranda.
2. Organizatör `setGate(7, addr, true)` çağırır.
3. Faucet kapı cüzdanına MON gönderir. Bakiye hesabı: (etkinlik süresi / slot süresi) × gas limiti × gas fiyatı.
4. "Yayını başlat" butonu (tarayıcılar otomatik sesi engeller, kullanıcı tıklaması gerekir).

### 8.7 Şeffaflık paneli (`/stats?event=7`)
- viem `watchContractEvent` + açılışta parçalı `getLogs`.
- Gösterilenler: halka açık basılan / (kapasite − kota), **davetiye kotası: kullanılan / sabit üst sınır**, havuza dönen, yeniden satılan (**hepsi orijinal fiyattan**), kapıdan giren, bekleme listesi uzunluğu. Her satırda explorer linki.
- Panelde **kişisel veri yok**. Yalnızca sayılar ve adresler.

---

## 9. Zamanlama ve parametreler

### 9.1 Slot süresi
Başlangıç **3 saniye**. ggwave iletimi + `setChallenge` onayı + `redeem` onayı bu süreye ve pencereye sığmalı.

### 9.2 `WINDOW_BLOCKS`
~400 ms blok süresiyle 10 blok ≈ 4 sn. Şu zinciri gerçek cihazlarla ölç ve ayarla:
`setChallenge gönder → makbuz → yayın (ses ~1-2 sn) → decode → redeem gönder → redeem bloğa girer`
Pencere dar olursa dürüst kullanıcı başarısız olur. Geniş olursa kodu anlık iletmek kolaylaşır.

### 9.3 Sıralama
Kapı cihazı `setChallenge` makbuzunu **bekledikten sonra** yayınlar. Katılımcı tarafı "challenge yok" hatasında ~1 sn sonra bir kez yeniden dener.

### 9.4 Sabit gas limitleri
`forge test --gas-report` ölçümü × 1.15 → `packages/shared/gas.ts`. Monad gas limitini kestiği için gereksiz yüksek değer boşa para.

---

## 10. Backend API

| Uç nokta | Gövde | Yaptığı |
|---|---|---|
| `POST /api/auth/login` | `{phone, code, address}` | Kullanıcıyı oluştur/eşle, oturum token'ı |
| `POST /api/auth/profile` | `multipart: fullName, selfie, consent` | Ad + selfie (özel bucket) + rıza zamanı |
| `POST /api/faucet` | `{address}` | İstek sınırıyla test MON |
| `POST /api/purchase` | `{eventId, recipients[]}` | (sahte ödeme) → her alıcı için `mint` |
| `POST /api/invite` | `{eventId, phone}` (organizatör oturumu) | → `mintInvite` |
| `POST /api/return` | `{tokenId, deadline, sig}` | → `listForReturn` |
| `POST /api/waitlist` | `{eventId}` | → `joinWaitlist` |
| `POST /api/resale/pay` | `{tokenId}` | (sahte ödeme) → `completeResale` |
| `GET  /api/gate/holder` | `?event&token&ts&sig` | Kapı cihazı imzası + zincirde `isGate` + son 60 sn'de redeem → ad + 60 sn'lik imzalı fotoğraf URL'si |
| `GET  /api/events/:id` | — | Supabase metadata + zincir durumu |

Kurallar:
- Her uç nokta oturum token'ı ister (kapı ucu hariç, o imza ile çalışır). Kullanıcı yalnızca **kendi** adına işlem tetikleyebilir.
- `recipients` içindeki arkadaşın hesabı ve selfie'si önceden var olmalı.
- Relayer tek cüzdan → **sıralı nonce kuyruğu** (#O1).
- Etkinlik `endTime + 24 saat` sonra o etkinliğe ait selfie erişimi kapanır. Hesap silinirse selfie de silinir (#L3).

---

## 11. Tehdit modeli (Claude Code: kodu bunlara karşı denetle)

| # | Saldırı | Savunma | Durum |
|---|---|---|---|
| T1 | Bot çok sayıda bilet alır | `purchasedBy` + `heldBy` limitleri, telefon doğrulama, **bilet = kişi ile kâr imkânsız** | v2'de kâr güdüsü kapalı. Hız avantajı kalıyor ama işe yaramıyor. Tam çözüm: çekiliş (yol haritası) |
| T2 | Bileti doğrudan başka adrese aktarma | `_update` override → `TransferDisabled` | Test: `transferFrom`, `safeTransferFrom` (iki imza), `approve`, `setApprovalForAll` |
| T3 | Dışarıda pazarlık + havuz üzerinden hedefli satış | FIFO kuyruk, satıcı alıcıyı seçemez | #C5 |
| T4 | **Hesap/cüzdan/telefon satmak** | **v2: kapıda ad + fotoğraf eşleşmesi** | Kapatıldı (görevli dikkatine bağlı, #K7) |
| T5 | Kapı sesini kaydedip sonra çalmak | `WINDOW_BLOCKS` + slot başına tek hash | Test et |
| T6 | Kapıdaki suç ortağı kodu anlık olarak uzaktakine iletir | Uzaktaki kişinin ✅'si kapıdaki kişinin telefonunda değil + fotoğraf eşleşmesi | Kısmi, #K2 |
| T7 | Aynı bileti iki kapıdan aynı anda kullanmak | `used` bayrağı | Test et |
| T8 | Sahte kapı cihazı challenge yazar | `isGate[eventId][addr]` | Test et |
| T9 | Mempool'dan kodu kapıp başka bilet için kullanmak | — | Açık, #C1 |
| T10 | Relayer anahtarı çalınır | Kapasite ve kota limitleri, rol iptali | #O3 |
| T11 | **Organizatör biletleri saklayıp kendi karaborsasını kurar** | **v2: organizatör basamaz, kota zincirde sabit ve görünür, davetiyeler de aktarılamaz ve kişiye bağlı** | Kapatıldı |
| T12 | `listForReturn` imzasının tekrar kullanılması | EIP-712 + `nonce` + `deadline` | Test et |
| T13 | Kişisel verinin zincirden çıkarılması | Zincirde yalnızca tuzlu `holderId` | Tuz backend dışına çıkmamalı |
| T14 | **Platform (MINTER) kendine bilet basar** | Kapasite sınırı, tüm basımlar zincirde görünür | Kısmi. Tam çözüm: çekiliş + Merkle basımı (yol haritası) |
| T15 | Kapı cihazı kimlik ucunu kötüye kullanıp fotoğraf toplar | İmza + zincirde `isGate` + "son 60 sn'de redeem" şartı + denetim izi | Test et |
| T16 | Başkasının selfie'siyle kayıt olmak (fotoğraftan fotoğraf çekmek) | Görevli canlı kişiyi fotoğrafla karşılaştırır. Kişi fotoğraftaki kişi değilse giremez | Kayıtta canlılık testi yol haritasında |

---

## 12. Bilinen açıklar ve açık sorular

### Sözleşme
- **#C1 (mempool kopyalama):** `redeem` calldata'sında `code` açık. Mempool'da gören biri pencere içinde aynı kodla **kendi bileti** için `redeem` gönderebilir. Fotoğraf eşleşmesi sayesinde fiziksel olarak giremez ama bileti "kullanıldı" olarak yakmış olur ve kayıtlar kirlenir. Değerlendir ve raporla. Olası çözüm yönü: kapı cihazının bilet bazında ikinci bir onay işlemi yapması.
- **#C3:** EIP-712 nonce'ı her başarılı `listForReturn` sonrası artmalı.
- **#C4:** `_reserveNext` en fazla 10 atlama.
- **#C5:** Kuyruğa giriş sırasını backend belirliyor. Kayırmacılık mümkün. Gerçek üründe kullanıcının kendi imzasıyla giriş.
- **#C7:** `doorsOpen` sonrası havuzda kalan veya rezervasyonu yarıda kalan bilet: satıcıda kalır mı, iade edilir mi? Karar ver, test et.
- **#C8:** Satıcının `heldBy` sayacı yalnızca satış **tamamlanınca** azalır (havuza bırakınca hemen yeni bilet alıp limiti aşma hilesine karşı).
- **#C9 (v2):** `mintInvite` organizatör adına backend tarafından çağrılıyor. Organizatörün gerçekten o etkinliğin organizatörü olduğu backend'de doğrulanmalı. Alternatif: organizatörün EIP-712 imzası sözleşmede doğrulanır.

### Kapı ve ses
- **#K2 (anlık iletim):** Uzaktaki kişi bileti yakabilir ama giremez. %100 güvenlik diye pazarlanmamalı.
- **#K3 (cihaz uyumu):** 18 kHz üstü her cihazda iyi çalışmayabilir. Yedekler: ggwave duyulabilir mod, son çare olarak organizatör yetkili manuel giriş (zincirde ayrı olay).
- **#K4 (gürültü):** Kısa mesafe (turnike üstünde 30-50 cm).
- **#K5 (yan yana kapılar):** `gateId` sayesinde güvenlik sorunu değil, görevli karışıklığına dikkat.
- **#K6 (izinler):** iOS Safari kullanıcı etkileşimi ister, arka plana alınan sekmede dinleme durabilir.
- **#K7 (v2, insan faktörü):** Fotoğraf kontrolü görevlinin dikkatine bağlı. Kalabalıkta atlanabilir. "Reddet" butonu zincire `GateRejected` olayı yazmalı mı? (Bilet yanmış durumda kalır, sahibi itiraz edebilir.) Karar ver.
- **#K8 (v2):** Arkadaşına bilet alan kişinin arkadaşı kayıt olmazsa satın alma yarıda kalır. UX: önce arkadaşa davet linki, sonra satın alma.

### Gizlilik
- **#P1:** `holderId` telefon hash'i değil, tuzlu rastgele kullanıcı ID'sinden türetilir.
- **#P2:** Adresler + giriş zamanları birleştirilerek kişinin hangi konserlere gittiği çıkarılabilir. Gerçek üründe etkinlik başına ayrı adres düşünülebilir.
- **#P3 (v2):** Selfie özel bucket'ta, imzalı URL'ler 60 sn geçerli, etkinlikten sonra erişim kapanır. Kapı cihazının ekran görüntüsü alması engellenemez, denetim izi tutulur.

### Operasyon
- **#O1:** Tek relayer → nonce çakışması. Sıralı kuyruk.
- **#O2:** `getLogs` blok aralığı ve RPC rate limit'leri.
- **#O3:** Anahtarlar düz metin. Hackathonda kabul edilebilir, gerçek üründe KMS/HSM.
- **#O4:** Faucet kötüye kullanımı. Adres + IP limiti, günlük tavan.
- **#O5:** `localStorage` silinirse bilete erişim kaybolur. Gerçek üründe kurtarılabilir gömülü cüzdan.

### Hukuk (gerçek ürün öncesi)
- **#L1:** Ticaret Bakanlığı düzenlemesinin kapsamı ve bilet fiyatından yeniden satışın durumu avukatla teyit edilmeli.
- **#L2:** Ödeme ve iade lisanslı ödeme kuruluşu üzerinden. Kripto ödeme aracı değil.
- **#L3 (v2'de kritik):** Selfie ve ad: KVKK aydınlatma metni, açık rıza, saklama süresi, silme hakkı. Otomatik yüz tanıma **yapılmıyor**, yalnızca görevli gözle karşılaştırıyor. Bu ayrımın hukuken nasıl değerlendirileceği danışılmalı.

---

## 13. Test planı

### Foundry birim testleri
- `test_Mint_RespectsPublicCapacity` (kapasite − kota) / `_BuyerLimit` / `_HolderLimit` / `_OnlyMinter` / `_ClosedAfterDoorsOpen`
- `test_Mint_ToFriend_CountsForPurchaser`
- **v2:** `test_MintInvite_RespectsQuota` / `test_Quota_Immutable` / `test_Organizer_CannotMint` / `test_Invite_IsNonTransferable`
- `test_Transfer_Reverts` (tüm yollar)
- `test_ListForReturn_ValidSig` / `_BadSig` / `_Expired` / `_Replay` / `_UsedTicket`
- `test_Waitlist_FIFO` / `_SkipsInvalid` / `_NoDuplicate` / `_MaxSkips`
- `test_Reservation_Complete` / `_Expire_NextInLine` / `_CompleteAfterExpiry_Reverts`
- `test_Resale_HolderIdUpdated` / `_HeldByUpdated` / `test_Seller_CannotReserveOwnTicket`
- `test_SetChallenge_OnlyGateOfEvent` / `_NoOverwrite` / `_OutsideDoorWindow`
- `test_Redeem_ValidCode` / `_WrongCode` / `_StaleCode` (`vm.roll`) / `_WrongSlot` / `_OtherEventsCode` / `_NotOwner` / `_Twice` / `_ListedTicket`
- Fuzz: rastgele `code`/`slot` ile yanlış hash her zaman revert.
- Invariant testleri: Bölüm 7.6 (handler tabanlı).
- `forge test --gas-report` → sabit gas limitleri.

### Backend testleri
- `/api/gate/holder`: imzasız → 401, `isGate` olmayan adres → 403, son 60 sn'de redeem olmayan bilet → 404, geçerli istek → ad + imzalı URL ve `gate_lookups` kaydı.
- `/api/invite`: başka etkinliğin organizatörü → 403.
- `/api/purchase`: arkadaş hesabı yoksa → 400.

### Uçtan uca (gerçek cihazlarla)
1. Laptop → telefon ultrasonik iletim, 50 cm / 1 m / 2 m. Başarı oranını not et. Aynısı duyulabilir modda.
2. Kayıt (ad + selfie) → satın al → kapıdan gir → görevli ekranında doğru ad + fotoğraf.
3. İade → bekleme listesindeki ikinci telefon alsın → kapıda **ikinci kişinin** fotoğrafı çıksın.
4. Ses kaydını 10 sn sonra başka telefonda çal → `StaleCode`.
5. İki telefondan aynı biletle aynı anda giriş → biri `AlreadyUsed`.
6. Kotası 2 olan etkinlikte 3. davetiye → `QuotaFull`.

---

## 14. Tek günlük MVP sırası

| Sıra | İş | Sahip | Bitti sayılır |
|---|---|---|---|
| 1 | **Ses iletim testi** (ggwave, laptop → telefon, ultrasonik + duyulabilir), ilk saatte | Kişi 3 | Telefonda paket çözülüyor, başarı oranı ölçüldü |
| 2 | Sözleşme (kota dahil) + testler + Monad testnet deploy | Kişi 1 | Testler geçiyor, adres explorer'da |
| 3 | Backend: relayer, sahte ödeme, faucet, Supabase (selfie bucket dahil) | Kişi 2 | `POST /api/purchase` bilet basıyor |
| 4 | Katılımcı web: kayıt (ad + selfie), gömülü cüzdan, satın al, biletlerim | Kişi 2 | Telefondan bilet alınıyor, bilette ad + foto görünüyor |
| 5 | Kapı sayfası (`/gate`) + katılımcı kapı modu (`/enter`) + **kimlik ucu** | Kişi 3 | Ses → `redeem` → ✅ + ad + foto kapı ekranında |
| 6 | İade havuzu + bekleme listesi UI | Kişi 1-2 | Demo sahnesi 2 çalışıyor |
| 7 | Şeffaflık paneli (kota göstergesi dahil) | Kişi 3 | Canlı sayılar + explorer linkleri |
| 8 | Video, sunum, demo provası | Kişi 4 | 90 sn video hazır |

**Kesim çizgisi:** 1-5 olmadan demo yok. 6 demonun en etkileyici sahnesi. Arkadaşa bilet ve organizatör davetiye ekranı vakit kalmazsa sözleşmede kalsın, UI'sız Foundry script'iyle gösterilsin. Çekiliş, gerçek ödeme, gerçek SMS **kapsam dışı**.

---

## 15. Demo senaryosu

1. Jüri telefonundan kayıt olur: ad + selfie. Bilet alır (sahte ödeme). Bilet ekranında kendi adı ve fotoğrafı görünür. Explorer'da `TicketMinted`.
2. **Karaborsacı sahnesi:** Takım arkadaşı bileti "85 bin TL'ye satmak" için başka adrese aktarmaya çalışır → `TransferDisabled` ❌. Havuza bırakmak zorunda kalır → bekleme listesindeki jüri üyesine ayrılır → jüri bilet fiyatıyla öder → `Resold` ✅.
3. **Kapı sahnesi:** Laptop ses yayınlıyor. Jüri telefonu "Girişe hazırım" → ✅ 🟣 "KM". Laptop ekranında 🟣 "KM" + **jürinin adı ve fotoğrafı**.
4. **Hesap satışı sahnesi (v2):** Bir takım arkadaşı, başka birinin hesabının açık olduğu telefonla kapıya gelir. Ses doğrulaması ✅ der ama kapı ekranında **başkasının fotoğrafı** çıkar → görevli "Reddet". *"Botun ya da karaborsacının satabileceği hiçbir şey kalmadı."*
5. **Sahtecilik sahnesi:** Kapı sesinin kaydı dışarıdaki telefonda birkaç saniye sonra çalınır → ❌ "Kod eskidi".
6. Panel: "0 bilet fiyat üstünde el değiştirdi", "Davetiye kotası: 2 / 30 (sabit)", her satırda zincir linki.

Jüri sorusuna hazır cevap: *"Botun kârını fiyat tavanı ve aktarım yasağıyla, hesap satışını kapıda kimlik eşleşmesiyle kapatıyoruz. Organizatörün kotası da zincirde sabit."*

---

## 16. Kapsam dışı (yol haritası)
- **Kayıt penceresi + adil çekiliş:** botun hız avantajını da kaldırır. Kayıt listesinin hash'i çekilişten önce zincire, rastgelelik commit-reveal veya Monad'da mevcut bir VRF ile (dokümantasyondan kontrol edilmeli), basım yalnızca Merkle kökündeki kazananlara. Platformun (MINTER) kendine bilet basmasını da engeller (T14).
- Kayıtta canlılık testi ve güçlü kimlik (kimlik kartı NFC, e-Devlet) için organizatörün açabildiği "yüksek talep modu"
- iyzico ile gerçek ödeme ve iade
- Kurtarılabilir gömülü cüzdan (Privy/Dynamic), gas sponsorluğu (EIP-7702 / relayer meta-tx)
- Envio ile indeksleme, organizatör analitik paneli
- Büyük bilet platformlarına beyaz etiketli "karaborsa karşıtı altyapı"
