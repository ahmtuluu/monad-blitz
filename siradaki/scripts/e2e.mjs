// Uctan uca test: telefonlari taklit eder, YALNIZCA sunucu API'si uzerinden calisir (telefonlar gibi).
// Akis: kayit -> alim -> kisa sirada iade + kura -> kalabalik sirada aninda takas -> reddedilen aktarim
//       -> davetiye -> kapi (imzali QR) -> eski QR -> gelir cekme.
// Calistirma: sunucu acikken  BASE_URL=http://localhost:8787 npm run e2e
import { encodeFunctionData, encodeAbiParameters, keccak256, createPublicClient, createWalletClient, custom, defineChain } from 'viem';
import { generatePrivateKey, privateKeyToAccount } from 'viem/accounts';
import { readFileSync } from 'node:fs';
import { createRpc } from '../server/chain.mjs';
import { attemptMessage, registerMessage } from '../shared/messages.mjs';
import abiAll from '../shared/abi.json' with { type: 'json' };

const BASE = process.env.BASE_URL || 'http://localhost:8787';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let pass = 0, fail = 0;
const check = (cond, msg) => { if (cond) { pass++; console.log('  ✓', msg); } else { fail++; console.log('  ✗', msg); } };
const api = async (path, body) => {
  const r = await fetch(BASE + path, body ? { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) } : {});
  return r.json();
};

const cfg = await api('/api/config');
const phone = (label) => ({ label, acc: privateKeyToAccount(generatePrivateKey()) });

async function send(p, functionName, args, { unsigned = false } = {}) {
  const data = encodeFunctionData({ abi: abiAll.Siradaki, functionName, args });
  const ts = Date.now();
  const sig = unsigned ? undefined : await p.acc.signMessage({ message: attemptMessage({ chainId: cfg.chainId, siradaki: cfg.siradaki, from: p.acc.address, data, ts }) });
  const prep = await api('/api/prepare', { from: p.acc.address, data, ts, sig });
  if (!prep.ok) return { ok: false, error: prep.error };
  const raw = await p.acc.signTransaction({
    chainId: prep.chainId, type: 'eip1559', to: prep.to, data, nonce: prep.nonce,
    gas: BigInt(prep.gas), maxFeePerGas: BigInt(prep.maxFeePerGas), maxPriorityFeePerGas: BigInt(prep.maxPriorityFeePerGas),
  });
  return api('/api/relay', { raw });
}
/** signer: imzayi atan cuzdan (normalde adresin kendisi). unsigned: imzasiz istek. */
async function register(acc, nick, icon, { signer = acc, unsigned = false } = {}) {
  const message = registerMessage({ chainId: cfg.chainId, siradaki: cfg.siradaki, address: acc.address, nick, icon });
  const sig = unsigned ? undefined : await signer.signMessage({ message });
  return api('/api/register', { address: acc.address, nick, icon, code: process.env.REGISTER_CODE, sig });
}
const ev = (id) => api(`/api/event/${id}`);
const ownerOf = async (id, tokenId) => (await ev(id)).tickets.find((t) => t.id === String(tokenId))?.owner?.toLowerCase();

console.log(`Sunucu ${BASE} | zincir ${cfg.chainId}`);

// ------------------------------------------------------------------ kayit
console.log('\n1) Toplu kayit');
const P = Array.from({ length: 9 }, (_, i) => phone(`kisi${i}`));
const org = phone('organizator');
const t0 = Date.now();
const regs = await Promise.all([...P, org].map((p, i) => register(p.acc, p.label, i)));
check(regs.every((r) => r.ok), `10 kayit (${Date.now() - t0} ms, toplu islemle)`);
const me = await api(`/api/me?address=${P[0].acc.address}`);
check(BigInt(me.mon) > 0n && BigInt(me.money) > 0n, 'kayitla MON ve tTRY geldi');

// profil korumasi: ad ve simgeyi yalnizca adresin sahibi, yalnizca bir kez belirler
const victim = P[0].acc;
const noSig = await register(victim, 'sahte', 9, { unsigned: true });
check(!noSig.ok && noSig.error === 'Imza gecersiz', `imzasiz kayit: ${noSig.error}`);
const wrongSig = await register(victim, 'sahte', 9, { signer: P[1].acc });
check(!wrongSig.ok && wrongSig.error === 'Imza gecersiz', `baska cuzdanin imzasi: ${wrongSig.error}`);
await register(victim, 'yeni ad', 9);
const prof = (await api(`/api/me?address=${victim.address}`)).profile;
check(prof?.nick === P[0].label && prof?.icon === 0, `ikinci kayit profili degistirmez: ${prof?.nick}`);

// organizator onayi (deployer anahtariyla, dogrudan zincire)
const dep = JSON.parse(readFileSync(new URL('../deployment.json', import.meta.url)));
const rpc = createRpc([process.env.RPC_URL || dep.rpc], 10);
const chain = defineChain({ id: dep.chainId, name: 'c', nativeCurrency: { name: 'MON', symbol: 'MON', decimals: 18 }, rpcUrls: { default: { http: [dep.rpc] } } });
const transport = custom({ request: ({ method, params }) => rpc(method, params) });
const pub = createPublicClient({ chain, transport, pollingInterval: 300 });
const admin = createWalletClient({ account: privateKeyToAccount(process.env.DEPLOYER_KEY), chain, transport });
await pub.waitForTransactionReceipt({ hash: await admin.writeContract({ address: dep.siradaki, abi: abiAll.Siradaki, functionName: 'setOrganizer', args: [org.acc.address, true] }) });

// ------------------------------------------------------------------ etkinlik + alim
console.log('\n2) Etkinlik ve alim');
const doorsBy = BigInt(Math.floor(Date.now() / 1000) + 86400);
const c = await send(org, 'createEvent', ['E2E konseri', 5, 1, 150000n, doorsBy]);
check(c.ok, 'createEvent');
await sleep(1500);
const events = await api('/api/events');
const E = BigInt(events[events.length - 1].id);
for (const i of [0, 1, 2, 3]) check((await send(P[i], 'buy', [E])).ok, `${P[i].label} bilet aldi`);
const sold = await send(P[4], 'buy', [E]);
check(!sold.ok && sold.error === 'SoldOut', `halka acik biletler bitti: ${sold.error}`);
const again = await send(P[0], 'buy', [E]);
check(!again.ok && again.error === 'HasTicket', `kisi basi bir bilet: ${again.error}`);
await sleep(1500);
let st = await ev(E);
const tokenOf = (p) => st.tickets.find((t) => t.owner.toLowerCase() === p.acc.address.toLowerCase())?.id;

// ------------------------------------------------------------------ reddedilen aktarim
console.log('\n3) Karaborsa: dogrudan aktarim');
const alerts = [];
const stream = new AbortController();
const sse = await fetch(BASE + '/api/stream', { signal: stream.signal });
(async () => {
  let buf = '';
  for await (const chunk of sse.body.pipeThrough(new TextDecoderStream())) {
    const parts = (buf + chunk).split('\n\n');
    buf = parts.pop();
    for (const x of parts) if (x.startsWith('data: ')) { const m = JSON.parse(x.slice(6)); if (m.type === 'rejected') alerts.push(m); }
  }
})().catch(() => {});
const resale = [P[0].acc.address, P[8].acc.address, BigInt(tokenOf(P[0]))];
await send(P[0], 'transferFrom', resale, { unsigned: true });
await sleep(300);
check(alerts.length === 0, 'imzasiz deneme sahneye uyari dusurmez');
const tr = await send(P[0], 'transferFrom', resale);
await sleep(300);
check(alerts.length === 1 && alerts[0].from === P[0].acc.address, 'imzali deneme sahnede gorunur');
stream.abort();
check(!tr.ok && tr.error === 'TransferDisabled', `transferFrom reddedildi: ${tr.error}`);

// ------------------------------------------------------------------ kisa sira: kura
console.log('\n4) Kisa sira: iade havuza, 100 blok sonra kura');
check((await send(P[5], 'joinQueue', [E])).ok, `${P[5].label} siraya girdi`);
const t1 = tokenOf(P[1]);
check((await send(P[1], 'returnTicket', [BigInt(t1)])).ok, `${P[1].label} bileti birakti (havuza)`);
await sleep(1500);
st = await ev(E);
check(st.drawBlock > 0, `kura kuruldu: blok ${st.drawBlock} (su an ${st.head})`);
const cr = await send(P[1], 'cancelReturn', [BigInt(t1)]);
check(!cr.ok && cr.error === 'DrawPending', `alici varken iadeden vazgecilemez: ${cr.error}`);
console.log(`  ... kura bekleniyor (~${st.drawBlock - st.head} blok, sunucu kendisi cekecek)`);
for (let i = 0; i < 600; i++) {
  await sleep(1000);
  st = await ev(E);
  if (st.drawBlock === 0 && st.poolCount === 0) break;
}
check((await ownerOf(E, t1)) === P[5].acc.address.toLowerCase(), 'kurayi tek aday kazandi, bilet ve para tek islemde');

// ------------------------------------------------------------------ kalabalik sira: aninda takas
console.log('\n5) Kalabalik sira: aninda siranin basina');
for (const i of [6, 7, 8]) check((await send(P[i], 'joinQueue', [E])).ok, `${P[i].label} siraya girdi`);
const t2 = tokenOf(P[2]);
check((await send(P[2], 'returnTicket', [BigInt(t2)])).ok, `${P[2].label} bileti birakti`);
await sleep(1500);
check((await ownerOf(E, t2)) === P[6].acc.address.toLowerCase(), 'bilet ANINDA siranin basindakine (kisi6) gecti');

// ------------------------------------------------------------------ davetiye + kapi
console.log('\n6) Davetiye, kapi');
check((await send(org, 'invite', [E, P[4].acc.address])).ok, 'davetiye (kota 1)');
const gate = privateKeyToAccount(generatePrivateKey());
check((await send(org, 'setGate', [E, gate.address, true])).ok, 'kapi cihazi yetkilendirildi');
check((await send(org, 'openDoors', [E])).ok, 'kapilar acildi');
for (const i of [7, 8]) await send(P[i], 'leaveQueue', [E]);
const qr = async (block) => {
  const digest = keccak256(encodeAbiParameters(
    [{ type: 'address' }, { type: 'uint256' }, { type: 'uint256' }, { type: 'uint64' }],
    [dep.siradaki, BigInt(cfg.chainId), E, BigInt(block)],
  ));
  return gate.signMessage({ message: { raw: digest } });
};
const head = (await api('/api/config')).head;
const sig = await qr(head);
await sleep(1500);
st = await ev(E);
const t0tok = tokenOf(P[0]);
check((await send(P[0], 'redeem', [BigInt(t0tok), BigInt(head), sig])).ok, 'kisi0 kapidan girdi (imzali QR)');
const twice = await send(P[0], 'redeem', [BigInt(t0tok), BigInt(head), sig]);
check(!twice.ok && twice.error === 'AlreadyUsed', `ayni bilet ikinci kez: ${twice.error}`);
const oldSig = await qr(Math.max(1, head - 70));
const stale = await send(P[3], 'redeem', [BigInt(tokenOf(P[3])), BigInt(Math.max(1, head - 70)), oldSig]);
check(!stale.ok && stale.error === 'StaleCode', `60 bloktan eski QR: ${stale.error}`);

// ------------------------------------------------------------------ gelir
console.log('\n7) Gelir');
check((await send(org, 'withdraw', [E])).ok, 'organizator geliri cekti');
const w2 = await send(org, 'withdraw', [E]);
check(!w2.ok && w2.error === 'AlreadyWithdrawn', `gelir bir kez: ${w2.error}`);

const health = await api('/api/health');
console.log(`\nSonuc: ${pass} gecti, ${fail} kaldi | sunucunun RPC cagrisi: ${JSON.stringify(health.rpcCalls)}`);
process.exit(fail ? 1 : 0);
