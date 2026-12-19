# Sıradaki

Satıcı alıcıyı seçemez, fiyatı değiştiremez. Teknik tasarım dokümanı v3'e göre yazılmıştır.

**Durum:** kontrat ve testler hazır. Testnet'e deploy edilmedi. Sunucu ve web ekranları henüz yok.

## Testler

[Foundry](https://getfoundry.sh) gerekir. Kütüphaneler `../yanki-bilet/contracts/lib` klasöründen okunur.

```bash
cd siradaki/contracts
forge test
```

39 birim testi ve 5 değişmez (invariant) çalışır. Yeni Foundry sürümleri değişmezleri tek test sayar ve toplamı 40 gösterir.

## Deploy

Ağ değerlerini önce https://docs.monad.xyz adresinden doğrulayın. `REGISTRAR_ADDRESS`, sunucu cüzdanının adresidir ve sonradan değiştirilemez.

```bash
REGISTRAR_ADDRESS=0x... WINDOW_BLOCKS=30 \
  forge script script/Deploy.s.sol --rpc-url $RPC_URL --private-key $DEPLOYER_KEY --broadcast
```

`TestTRY`, `Siradaki` kurulurken otomatik oluşur. Adresini script yazdırır.

## Dokümanın açık bıraktığı yerlerde alınan kararlar

- Kayıtta kişi başı 5.000 tTRY verilir (`ONBOARD_TTRY`). Doküman tutar belirtmiyor.
- Havuzdaki bilet kapıda kullanılınca havuzdan da çıkarılır.
- Hiç yazılmamış slot için `redeem`, `BadCode` döner.
- `queueOf`, `poolOf` ve `inQueue` yalnızca okuma içindir. Sunucu canlı sırayı bunlarla okur.

## Bilinen sınırlar

- `setChallenge` kapı numarasını parametre olarak alır. Aynı etkinliğin yetkili bir kapısı, başka kapının slotunu doldurabilir.
- Organizatör kapıları açmaz veya etkinliği bitirmezse bilet parası kontratta kalır. Sıradaki kişi ise parasını her zaman geri alabilir. Gerçek paradan önce süre sınırı zorunludur.
