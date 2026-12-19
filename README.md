# Monad Blitz

Monad Blitz hackathonu için ekip deposu.

## Nerede ne var?

| Yol | İçerik |
|---|---|
| `siradaki/` | **v3: Sıradaki** kontratı, test parası ve testleri. Güncel sürüm budur |
| `YANKI_BILET_TEKNIK_v2.md` | **Ana proje: Yankı Bilet** teknik tasarım dokümanı (tek doğruluk kaynağı) |
| `yanki-bilet/contracts/` | Yankı Bilet akıllı sözleşmesi + 56 birim testi + 5 değişmez (invariant) testi |
| `YANKI_OZET.txt` | Yankı (yoklama) fikrinin ekip özeti |
| `YANKI_PROMPT.md` | Yankı (yoklama) için yapay zeka asistanı brifingi |
| `yanki/contracts/` | Yankı (yoklama) sözleşmesi + 23 test |
| `yanki/sound-test/` | **Ses iletim test sayfası** (ggwave): her iki proje için de kullanılır |
| `yanki/chain-test/` | Monad testnet uçtan uca gecikme testi (Yankı yoklama sözleşmesi için) |
| `yanki/TEST_PLANI.md` | Ses + zincir test planı, cihaz tabloları, karar kriterleri |

## Hızlı başlangıç

Gerekenler: [Foundry](https://book.getfoundry.sh/getting-started/installation), Node.js 20+.

```bash
git clone https://github.com/ahmtuluu/monad-blitz.git
cd monad-blitz/yanki-bilet/contracts
forge test            # 61 test geçmeli
forge test --gas-report
```

Bağımlılıklar (`forge-std`, `openzeppelin-contracts` v5.1.0) `lib/` klasöründe hazır, `forge install` gerekmez.

### Ses testi (hackathon sabahı ilk iş)
Telefon mikrofonu yalnızca HTTPS'te çalışır:
```bash
cd yanki/sound-test
npx serve -l 3000 .
cloudflared tunnel --url http://localhost:3000   # ya da: ngrok http 3000
```
Ayrıntılar: `yanki/TEST_PLANI.md`.

### Testnet'e deploy (Yankı Bilet)
Değerleri https://docs.monad.xyz adresinden doğrulayın.
```bash
cd yanki-bilet/contracts
forge script script/Deploy.s.sol --rpc-url $RPC_URL --private-key $DEPLOYER_KEY --broadcast
```

## Çalışma kuralları
- **Gizli anahtarları, `.env` dosyalarını asla commit etmeyin.** `.gitignore` bunları dışarıda bırakır, yine de dikkat.
- Herkes kendi klasöründe çalışsın: `yanki-bilet/contracts/`, `yanki-bilet/server/`, `yanki-bilet/web/`.
- Başlamadan önce `git pull`, bir şey çalışınca hemen `git add . && git commit -m "..." && git push`.
