# Monad Blitz: Sıradaki

> **Satıcı alıcıyı seçemez, fiyatı değiştiremez.**
> Karaborsaya geçit vermeyen etkinlik bileti: gidemeyen bileti kontrata bırakır, kontrat aynı fiyattan sıradakine verir, parayı aynı işlemde bırakana gönderir.

| | |
|---|---|
| Canlı site | https://siradaki-production-a8a01700.up.railway.app |
| Siradaki kontratı (Monad testnet) | [`0xdbec149bac8482e2160502f1cca276e354820f8b`](https://testnet.monadvision.com/address/0xdbec149bac8482e2160502f1cca276e354820f8b) |
| Ayrıntı, kurulum, adresler | [`siradaki/README.md`](siradaki/README.md) |
| Teknik tasarım (v4) | [`SIRADAKI_BILET_TEKNIK_v4.md`](SIRADAKI_BILET_TEKNIK_v4.md) |

## Hızlı başlangıç

```bash
git clone https://github.com/ahmtuluu/monad-blitz.git
cd monad-blitz/siradaki
npm install
npm run contracts:test     # Foundry gerekir: 54 test
npm run keys && npm run deploy
npm run build && npm start # http://localhost:8787
```

## Klasörler

| Yol | İçerik |
|---|---|
| `siradaki/` | **Ana proje**: kontratlar, sunucu, web, betikler |
| `SIRADAKI_BILET_TEKNIK_v4.md` | Tasarım dokümanı |
| `arsiv/` | Önceki fikirler (Yankı yoklama, Yankı Bilet v2: ses kapısı). Kullanılmıyor |
