// Yuk testi: N telefon (varsayilan 40) ayni anda kayit olur, kapasite kadari bilet alir, kalanlar siraya girer,
// sonra 5 kisi ayni anda bileti birakir (kalabalik sira: aninda takas). Yalnizca sunucu API'si kullanilir.
// Calistirma: BASE_URL=http://localhost:8787 N=40 node --env-file=.env scripts/load.mjs
import { encodeFunctionData, createPublicClient, createWalletClient, custom, defineChain } from 'viem';
import { generatePrivateKey, privateKeyToAccount } from 'viem/accounts';
import { readFileSync } from 'node:fs';
import { createRpc } from '../server/chain.mjs';
import { registerMessage } from '../shared/messages.mjs';
import abiAll from '../shared/abi.json' with { type: 'json' };

const BASE = process.env.BASE_URL || 'http://localhost:8787';
const N = Number(process.env.N || 40);
const CAP = Math.floor(N / 2);
const api = async (path, body) => (await fetch(BASE + path, body ? { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) } : {})).json();
async function send(acc, functionName, args) {
  const data = encodeFunctionData({ abi: abiAll.Siradaki, functionName, args });
  const prep = await api('/api/prepare', { from: acc.address, data });
  if (!prep.ok) return { ok: false, error: prep.error };
  const raw = await acc.signTransaction({ chainId: prep.chainId, type: 'eip1559', to: prep.to, data, nonce: prep.nonce, gas: BigInt(prep.gas), maxFeePerGas: BigInt(prep.maxFeePerGas), maxPriorityFeePerGas: BigInt(prep.maxPriorityFeePerGas) });
  return api('/api/relay', { raw });
}
const pct = (arr, p) => arr.sort((a, b) => a - b)[Math.min(arr.length - 1, Math.floor(arr.length * p))];
async function timed(label, list, fn) {
  const t0 = Date.now();
  const times = [];
  const res = await Promise.all(list.map(async (x, i) => { const s = Date.now(); const r = await fn(x, i); times.push(Date.now() - s); return r; }));
  const ok = res.filter((r) => r.ok).length;
  console.log(`${label.padEnd(28)} ${ok}/${list.length} basarili · toplam ${Date.now() - t0} ms · p50 ${pct(times, 0.5)} ms · p95 ${pct(times, 0.95)} ms`);
  return res;
}

const dep = JSON.parse(readFileSync(new URL('../deployment.json', import.meta.url)));
const rpc = createRpc([process.env.RPC_URL || dep.rpc], 10);
const chain = defineChain({ id: dep.chainId, name: 'c', nativeCurrency: { name: 'MON', symbol: 'MON', decimals: 18 }, rpcUrls: { default: { http: [dep.rpc] } } });
const transport = custom({ request: ({ method, params }) => rpc(method, params) });
const pub = createPublicClient({ chain, transport, pollingInterval: 300 });
const admin = createWalletClient({ account: privateKeyToAccount(process.env.DEPLOYER_KEY), chain, transport });

const phones = Array.from({ length: N }, () => privateKeyToAccount(generatePrivateKey()));
console.log(`${N} telefon, kapasite ${CAP}`);
await timed('kayit (toplu)', phones, async (p, i) => {
  const nick = `yuk${i}`;
  const icon = i % 48;
  const sig = await p.signMessage({ message: registerMessage({ chainId: dep.chainId, siradaki: dep.siradaki, address: p.address, nick, icon }) });
  return api('/api/register', { address: p.address, nick, icon, code: process.env.REGISTER_CODE, sig });
});

const h = await admin.writeContract({ address: dep.siradaki, abi: abiAll.Siradaki, functionName: 'createEvent', args: ['Yuk testi', CAP, 0, 150000n, BigInt(Math.floor(Date.now() / 1000) + 86400)] });
await pub.waitForTransactionReceipt({ hash: h });
await new Promise((r) => setTimeout(r, 1500));
const evs = await api('/api/events');
const E = BigInt(evs[evs.length - 1].id);

const buyRes = await timed('herkes ayni anda bilet al', phones, (p) => send(p, 'buy', [E]));
const buyers = phones.filter((_, i) => buyRes[i].ok);
const losers = phones.filter((_, i) => !buyRes[i].ok);
console.log(`  satilan ${buyers.length} (kapasite ${CAP}), reddedilen ${losers.length}: ${[...new Set(losers.map((_, i) => buyRes[phones.indexOf(losers[i])].error))].join(', ')}`);
const jr = await timed('kalanlar siraya girer', losers, (p) => send(p, 'joinQueue', [E]));
console.log('  hatalar:', [...new Set(jr.filter((r) => !r.ok).map((r) => (r.error || '').slice(0, 160)))]);
await new Promise((r) => setTimeout(r, 1500));
const st = await api(`/api/event/${E}`);
const sellers = buyers.slice(0, 5);
await timed('5 kisi ayni anda birakir', sellers, (p) => send(p, 'returnTicket', [BigInt(st.tickets.find((t) => t.owner.toLowerCase() === p.address.toLowerCase()).id)]));
await new Promise((r) => setTimeout(r, 1500));
const after = await api(`/api/event/${E}`);
const queueHeads = st.queue.slice(0, 5).map((a) => a.toLowerCase());
const got = after.tickets.filter((t) => queueHeads.includes(t.owner.toLowerCase())).length;
console.log(`  siranin ilk 5'i bileti aldi: ${got}/5 · sira ${st.queue.length} -> ${after.queue.length}`);
console.log('sunucu:', JSON.stringify((await api('/api/health')).rpcCalls));
