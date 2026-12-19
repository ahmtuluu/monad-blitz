// Yanki zincir testi: gercek Monad testnet uzerinde uctan uca akis + gecikme olcumu.
//
// Her tur (ROUNDS kez):
//   1. Verici yeni oda acar ve setCode gonderir (kodun hash'i zincire).
//   2. AUDIO_DELAY_MS kadar beklenir (sesle iletim suresini taklit eder).
//   3. STUDENTS ogrenci AYNI ANDA checkIn gonderir (dogru kodla).
//      + 1 "hileci" yanlis kodla, + 1 "gec kalan" pencere kapandiktan sonra dener.
//   4. Pencere kapaninca verici revealCode gonderir.
//   5. Ogrenciler confirm ile katilimi kesinlestirir.
// Sonunda: gecikmeler (ort/p50/p95/max), kac blokta zincire girdi, dogru/yanlis sonuclar.
//
// Calistirma: node --env-file=.env simulate.mjs   (ayrinti: ../TEST_PLANI.md)

import { readFileSync } from 'node:fs';
import {
  createPublicClient, createWalletClient, http, defineChain,
  keccak256, encodePacked, toHex, formatEther, parseEther, ContractFunctionRevertedError,
} from 'viem';
import { privateKeyToAccount, generatePrivateKey } from 'viem/accounts';

const env = process.env;
const RPC_URL = env.RPC_URL;
const PRIVATE_KEY = env.PRIVATE_KEY;
const STUDENTS = +(env.STUDENTS ?? 10);
const ROUNDS = +(env.ROUNDS ?? 2);
const AUDIO_DELAY_MS = +(env.AUDIO_DELAY_MS ?? 1000);
const WINDOW_BLOCKS = BigInt(env.WINDOW_BLOCKS ?? 15);
let CONTRACT = env.CONTRACT || '';

if (!RPC_URL || !PRIVATE_KEY) {
  console.error('RPC_URL ve PRIVATE_KEY gerekli. .env.example dosyasini .env olarak kopyalayip doldurun.');
  process.exit(1);
}

const artifact = JSON.parse(readFileSync(new URL('../contracts/out/Yanki.sol/Yanki.json', import.meta.url)));
const abi = artifact.abi;

// Chain ID'yi uydurmuyoruz, RPC'den okuyoruz.
const probe = createPublicClient({ transport: http(RPC_URL) });
const chainId = await probe.getChainId();
const chain = defineChain({
  id: chainId, name: `monad-${chainId}`,
  nativeCurrency: { name: 'MON', symbol: 'MON', decimals: 18 },
  rpcUrls: { default: { http: [RPC_URL] } },
});
const pub = createPublicClient({ chain, transport: http(RPC_URL), pollingInterval: 200 });
const beacon = privateKeyToAccount(PRIVATE_KEY);
const beaconWallet = createWalletClient({ account: beacon, chain, transport: http(RPC_URL) });

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const now = () => performance.now();
const stats = (arr) => {
  if (!arr.length) return 'veri yok';
  const s = [...arr].sort((a, b) => a - b);
  const q = (p) => s[Math.min(s.length - 1, Math.floor(p * s.length))];
  const avg = s.reduce((a, b) => a + b, 0) / s.length;
  return `ort ${avg.toFixed(0)} | p50 ${q(0.5).toFixed(0)} | p95 ${q(0.95).toFixed(0)} | max ${s[s.length - 1].toFixed(0)}`;
};
const randomCode = () => {
  const a = 'abcdefghijkmnpqrstuvwxyz23456789';
  return Array.from(crypto.getRandomValues(new Uint8Array(6)), (x) => a[x % a.length]).join('');
};
const codeHash = (roomId, slot, codeHex) =>
  keccak256(encodePacked(['uint256', 'uint64', 'bytes'], [roomId, slot, codeHex]));
const commitment = (roomId, slot, codeHex, who) =>
  keccak256(encodePacked(['uint256', 'uint64', 'bytes', 'address'], [roomId, slot, codeHex, who]));

async function send(wallet, functionName, args, gas) {
  const t0 = now();
  const hash = await wallet.writeContract({ address: CONTRACT, abi, functionName, args, ...(gas ? { gas } : {}) });
  const receipt = await pub.waitForTransactionReceipt({ hash });
  const ms = now() - t0;
  if (receipt.status !== 'success') throw new Error(`${functionName} basarisiz: ${hash}`);
  return { receipt, ms, hash };
}

// ------------------------------------------------------------------ hazirlik
console.log(`Zincir ID: ${chainId}`);
console.log(`Verici: ${beacon.address}  bakiye: ${formatEther(await pub.getBalance({ address: beacon.address }))} MON`);

if (!CONTRACT) {
  console.log(`CONTRACT bos, yeni sozlesme deploy ediliyor (window=${WINDOW_BLOCKS} blok)...`);
  const hash = await beaconWallet.deployContract({ abi, bytecode: artifact.bytecode.object, args: [WINDOW_BLOCKS] });
  const r = await pub.waitForTransactionReceipt({ hash });
  CONTRACT = r.contractAddress;
  console.log(`Deploy edildi: ${CONTRACT}  (.env icine CONTRACT=${CONTRACT} yazarak tekrar kullanabilirsiniz)`);
}
const window = await pub.readContract({ address: CONTRACT, abi, functionName: 'window' });
console.log(`Sozlesme: ${CONTRACT}  pencere: ${window} blok`);

// Ogrenci cuzdanlari (+1 hileci, +1 gec kalan)
const accounts = Array.from({ length: STUDENTS + 2 }, () => privateKeyToAccount(generatePrivateKey()));
const wallets = accounts.map((account) => createWalletClient({ account, chain, transport: http(RPC_URL) }));
const students = wallets.slice(0, STUDENTS);
const [cheater, late] = wallets.slice(STUDENTS);

// Fonlama: gas fiyatindan hesapla, tahmin etme. Her cuzdan tur basina en fazla 2 islem gonderir.
const gasPrice = await pub.getGasPrice();
const perWallet = env.FUND ? parseEther(env.FUND) : (gasPrice * 2n) * 150_000n * BigInt(2 * ROUNDS + 1);
const total = perWallet * BigInt(accounts.length);
console.log(`Gas fiyati: ${formatEther(gasPrice * 1_000_000_000n)} MON/Ggas | cuzdan basina ${formatEther(perWallet)} MON | toplam ${formatEther(total)} MON`);

let nonce = await pub.getTransactionCount({ address: beacon.address, blockTag: 'pending' });
const fundHashes = await Promise.all(
  accounts.map((a) => beaconWallet.sendTransaction({ to: a.address, value: perWallet, nonce: nonce++ })),
);
await Promise.all(fundHashes.map((hash) => pub.waitForTransactionReceipt({ hash })));
console.log(`${accounts.length} test cuzdani fonlandi.\n`);

// Monad gas LIMITI uzerinden ucret keser: limitleri bir kez olcup %30 pay ile sabitliyoruz.
let gasCheckIn = null, gasConfirm = null;

// ------------------------------------------------------------------ turlar
const all = { setCode: [], checkIn: [], confirm: [], blocksToInclusion: [], reveal: [] };
let okPresent = 0, expectedPresent = 0, cheaterBlocked = 0, lateBlocked = 0;

for (let round = 1; round <= ROUNDS; round++) {
  console.log(`--- Tur ${round}/${ROUNDS} ---`);
  const created = await send(beaconWallet, 'createRoom', [`test-${Date.now()}`]);
  const roomCreatedLog = created.receipt.logs.find((l) => l.address.toLowerCase() === CONTRACT.toLowerCase());
  const roomId = BigInt(roomCreatedLog.topics[1]);
  const slot = 1n;
  const code = randomCode();
  const codeHex = toHex(code);

  const sc = await send(beaconWallet, 'setCode', [roomId, slot, codeHash(roomId, slot, codeHex)]);
  const setBlock = sc.receipt.blockNumber;
  all.setCode.push(sc.ms);
  console.log(`oda ${roomId} | kod "${code}" | setCode ${sc.ms.toFixed(0)} ms (blok ${setBlock})`);

  await sleep(AUDIO_DELAY_MS); // ses iletimi

  if (!gasCheckIn) {
    const est = await pub.estimateContractGas({
      address: CONTRACT, abi, functionName: 'checkIn',
      args: [roomId, slot, commitment(roomId, slot, codeHex, students[0].account.address)],
      account: students[0].account,
    });
    gasCheckIn = (est * 13n) / 10n;
  }

  // Herkes ayni anda check-in (gercek sinif senaryosu)
  const burstStart = now();
  const results = await Promise.allSettled([
    ...students.map((w) => send(w, 'checkIn', [roomId, slot, commitment(roomId, slot, codeHex, w.account.address)], gasCheckIn)),
    send(cheater, 'checkIn', [roomId, slot, commitment(roomId, slot, toHex('yanlis'), cheater.account.address)], gasCheckIn),
  ]);
  const burstMs = now() - burstStart;
  const studentResults = results.slice(0, STUDENTS);
  for (const r of studentResults) {
    if (r.status === 'fulfilled') {
      all.checkIn.push(r.value.ms);
      all.blocksToInclusion.push(Number(r.value.receipt.blockNumber - setBlock));
    } else console.log('  checkIn hatasi:', r.reason?.shortMessage ?? r.reason?.message);
  }
  const okCount = studentResults.filter((r) => r.status === 'fulfilled').length;
  console.log(`checkIn: ${okCount}/${STUDENTS} basarili | ${burstMs.toFixed(0)} ms icinde | ${((okCount + 1) / (burstMs / 1000)).toFixed(1)} islem/sn`);

  // Pencerenin kapanmasini bekle
  while ((await pub.getBlockNumber()) <= setBlock + window) await sleep(200);

  // Gec kalan: artik reddedilmeli
  try {
    await pub.simulateContract({
      address: CONTRACT, abi, functionName: 'checkIn', account: late.account,
      args: [roomId, slot, commitment(roomId, slot, codeHex, late.account.address)],
    });
    console.log('  ❌ HATA: gec kalan kabul edildi!');
  } catch (e) {
    const reverted = typeof e.walk === 'function' ? e.walk((x) => x instanceof ContractFunctionRevertedError) : null;
    const errorName = reverted?.data?.errorName ?? (String(e.message).includes('WindowClosed') ? 'WindowClosed' : null);
    if (errorName === 'WindowClosed') { lateBlocked++; console.log('  ✅ gec kalan reddedildi (WindowClosed)'); }
    else console.log('  ? gec kalan beklenmedik hata:', errorName ?? e.shortMessage ?? e.message);
  }

  const rv = await send(beaconWallet, 'revealCode', [roomId, slot, codeHex]);
  all.reveal.push(rv.ms);

  // Hileci: isPresent false olmali
  const cheaterPresent = await pub.readContract({ address: CONTRACT, abi, functionName: 'isPresent', args: [roomId, cheater.account.address] });
  if (!cheaterPresent) { cheaterBlocked++; console.log('  ✅ yanlis kodlu hileci gecersiz'); }
  else console.log('  ❌ HATA: hileci gecerli sayildi!');

  // Ogrenciler kendi katilimini kesinlestirir
  if (!gasConfirm) {
    const est = await pub.estimateContractGas({
      address: CONTRACT, abi, functionName: 'confirm', args: [roomId, students[0].account.address], account: students[0].account,
    });
    gasConfirm = (est * 13n) / 10n;
  }
  const checkedIn = students.filter((_, i) => studentResults[i].status === 'fulfilled');
  expectedPresent += checkedIn.length;
  const conf = await Promise.allSettled(checkedIn.map((w) => send(w, 'confirm', [roomId, w.account.address], gasConfirm)));
  for (const c of conf) if (c.status === 'fulfilled') { okPresent++; all.confirm.push(c.value.ms); }
  const room = await pub.readContract({ address: CONTRACT, abi, functionName: 'rooms', args: [roomId] });
  console.log(`confirm: ${conf.filter((c) => c.status === 'fulfilled').length}/${checkedIn.length} | sozlesmedeki katilimci sayisi: ${room[2]}\n`);
}

// ------------------------------------------------------------------ rapor
console.log('================ SONUC ================');
console.log(`setCode gecikmesi (ms):  ${stats(all.setCode)}`);
console.log(`checkIn gecikmesi (ms):  ${stats(all.checkIn)}`);
console.log(`confirm gecikmesi (ms):  ${stats(all.confirm)}`);
console.log(`revealCode gecikme (ms): ${stats(all.reveal)}`);
console.log(`setCode -> checkIn blok farki: ${stats(all.blocksToInclusion)}  (pencere: ${window} blok)`);
console.log(`Kesinlesen katilim: ${okPresent}/${expectedPresent}`);
console.log(`Hileci engellendi: ${cheaterBlocked}/${ROUNDS} | Gec kalan engellendi: ${lateBlocked}/${ROUNDS}`);
const maxBlocks = Math.max(0, ...all.blocksToInclusion);
if (maxBlocks > Number(window) * 0.7) {
  console.log(`⚠️ En yavas check-in pencerenin %70'ini asti (${maxBlocks}/${window} blok). WINDOW_BLOCKS'u buyutmeyi dusunun.`);
} else {
  console.log('✅ Check-in\'ler pencerenin rahatca icinde kaldi.');
}
