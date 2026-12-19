// Zincir katmani: hiz sinirli RPC, sunucu islem kuyrugu, imzali islem iletimi, log izleme.
// Monad notlari (docs.monad.xyz):
//  - Herkese acik RPC ~20 istek/sn: burada 16/sn ile sinirliyoruz, hata alinca yedek uca geciyoruz.
//  - eth_getLogs en cok 100 blok: 99 blokluk parcalar.
//  - Ucret gas LIMITINDEN kesilir: limit = tahmin x carpan.
//  - eth_sendRawTransactionSync varsa gonderim + makbuz tek istek; yoksa eski yol.
import {
  createPublicClient, custom, defineChain, decodeEventLog, decodeErrorResult, encodeFunctionData,
  parseTransaction, toFunctionSelector, toEventSelector, recoverTransactionAddress, keccak256,
} from 'viem';
import { privateKeyToAccount } from 'viem/accounts';
import { readFileSync } from 'node:fs';
import { EventEmitter } from 'node:events';

const ABI = JSON.parse(readFileSync(new URL('../shared/abi.json', import.meta.url)));
export const abi = ABI;
const ALL_ABI = [...ABI.Siradaki, ...ABI.KayitMasasi.filter((x) => x.type === 'event')];
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const hex = (n) => '0x' + BigInt(n).toString(16);

// ------------------------------------------------------------------ hiz sinirli RPC + yedek uc
export function createRpc(urls, rps = 16) {
  let tokens = rps;
  let last = Date.now();
  let idx = 0;
  let id = 0;
  let stats = { calls: 0, retries: 0 };
  async function take() {
    for (;;) {
      const now = Date.now();
      tokens = Math.min(rps, tokens + ((now - last) / 1000) * rps);
      last = now;
      if (tokens >= 1) { tokens -= 1; return; }
      await sleep(Math.ceil(((1 - tokens) / rps) * 1000));
    }
  }
  async function call(method, params = []) {
    let lastErr;
    for (let attempt = 0; attempt < Math.max(3, urls.length * 2); attempt++) {
      await take();
      stats.calls++;
      const used = idx;
      const url = urls[used % urls.length];
      const nextUrl = () => { if (idx === used) idx++; stats.retries++; }; // ayni anda hata alanlar ucu bir kez degistirir
      let j;
      try {
        const res = await fetch(url, {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({ jsonrpc: '2.0', id: ++id, method, params }),
          signal: AbortSignal.timeout(8000),
        });
        if (res.status === 429 || res.status >= 500) throw new Error(`RPC ${res.status}`);
        j = await res.json();
      } catch (e) {
        lastErr = e; nextUrl(); await sleep(300); continue;
      }
      if (j.error) {
        const e = new Error(j.error.message);
        e.code = j.error.code;
        e.data = j.error.data;
        throw e;
      }
      return j.result;
    }
    throw Object.assign(new Error(`RPC yanit vermiyor: ${lastErr?.message}`), { network: true });
  }
  call.stats = stats;
  return call;
}

// ------------------------------------------------------------------ hata adini cozmek
const ERROR_ABI = [...ABI.Siradaki, ...ABI.KayitMasasi, ...ABI.TestTRY].filter((x) => x.type === 'error');
const ERROR_NAMES = new Set(ERROR_ABI.map((e) => e.name));
const ERROR_BY_SELECTOR = new Map(ERROR_ABI.map((e) => [toFunctionSelector(e), e.name]));

export function revertName(err) {
  let x = err;
  for (let i = 0; i < 10 && x; i++) {
    const d = typeof x.data === 'string' ? x.data : x.data?.data;
    if (typeof d === 'string' && d.startsWith('0x') && d.length >= 10) {
      try {
        return decodeErrorResult({ abi: ERROR_ABI, data: d }).errorName;
      } catch {
        return ERROR_BY_SELECTOR.get(d.slice(0, 10)) || d.slice(0, 10);
      }
    }
    if (x.errorName) return x.errorName;
    if (x.network) return 'RpcDown';
    x = x.cause;
  }
  const text = `${err?.message || ''} ${err?.details || ''}`;
  const sel = text.match(/custom error (0x[0-9a-fA-F]{8})/)?.[1];
  if (sel) return ERROR_BY_SELECTOR.get(sel.toLowerCase()) || sel;
  if (/insufficient (funds|balance)/i.test(text)) return 'InsufficientGas';
  return err?.shortMessage || err?.message || String(err);
}

// Yolu degisebilen cagrilar (zamani gelen kurayi da cekebilir) daha genis limit alir.
const WIDE = new Set(['joinQueue', 'leaveQueue', 'returnTicket', 'draw', 'openDoors', 'registerBatch']);
const SELECTORS = new Map(
  ABI.Siradaki.filter((x) => x.type === 'function').map((f) => [toFunctionSelector(f), f.name]),
);
const EVENT_NAMES = new Map(ABI.Siradaki.filter((x) => x.type === 'event').map((e) => [toEventSelector(e), e.name]));
export const fnNameOf = (data) => SELECTORS.get((data || '').slice(0, 10)) || 'bilinmiyor';
export const gasMultiplier = (name) => (WIDE.has(name) ? 190n : 115n);

export async function createChain(cfg) {
  const rpc = createRpc(cfg.rpcUrls, cfg.rps ?? 16);
  const chainId = Number(await rpc('eth_chainId'));
  const chain = defineChain({
    id: chainId, name: `monad-${chainId}`,
    nativeCurrency: { name: 'MON', symbol: 'MON', decimals: 18 },
    rpcUrls: { default: { http: cfg.rpcUrls } },
  });
  const pub = createPublicClient({ chain, transport: custom({ request: ({ method, params }) => rpc(method, params) }, { retryCount: 0 }) }); // yeniden denemeyi rpc() yapar
  const server = privateKeyToAccount(cfg.serverKey);
  const bus = new EventEmitter();
  bus.setMaxListeners(1000);

  // ---------------------------------------------------------------- ucretler (5 sn onbellek)
  let feeCache = { at: 0, v: null };
  async function fees() {
    if (Date.now() - feeCache.at < 5000 && feeCache.v) return feeCache.v;
    const f = await pub.estimateFeesPerGas();
    feeCache = { at: Date.now(), v: { maxFeePerGas: f.maxFeePerGas, maxPriorityFeePerGas: f.maxPriorityFeePerGas } };
    return feeCache.v;
  }

  // ---------------------------------------------------------------- gonderim + makbuz
  let syncSupported = true;
  async function broadcast(raw) {
    const hash = keccak256(raw);
    try {
      if (syncSupported) {
        try {
          const r = await rpc('eth_sendRawTransactionSync', [raw]);
          if (r && r.status) return normalizeReceipt(r);
        } catch (e) {
          if (e.code === -32601 || /not (found|supported)|does not exist|unsupported/i.test(e.message)) syncSupported = false;
          else throw e;
        }
      }
      if (!syncSupported) await rpc('eth_sendRawTransaction', [raw]);
    } catch (e) {
      // Hata, islemin zincire GIRMEDIGI anlamina gelmeyebilir (zaman asimi, yeniden gonderimde "nonce too low").
      const maybeSent = e.network || /already|known|timed? ?out|mempool/i.test(e.message);
      if (!maybeSent && !/nonce/i.test(e.message)) throw e;
      const r = await waitReceipt(hash, maybeSent ? 10_000 : 1000);
      if (r) return r;
      throw maybeSent ? new Error('TxUnknown') : e;
    }
    const r = await waitReceipt(hash, 40_000);
    if (!r) throw new Error('TxUnknown');
    return r;
  }
  /** Makbuzu bekler; sure dolarsa null. RPC kesintisi beklemeyi bozmaz. */
  async function waitReceipt(hash, ms) {
    const end = Date.now() + ms;
    do {
      const r = await rpc('eth_getTransactionReceipt', [hash]).catch(() => null);
      if (r) return normalizeReceipt(r);
      await sleep(300);
    } while (Date.now() < end);
    return null;
  }
  function normalizeReceipt(r) {
    return {
      hash: r.transactionHash,
      status: r.status === '0x1' || r.status === 'success' ? 'success' : 'reverted',
      blockNumber: Number(r.blockNumber),
      gasUsed: Number(r.gasUsed),
      events: (r.logs || []).map((l) => EVENT_NAMES.get(l.topics[0])).filter(Boolean),
    };
  }

  // ---------------------------------------------------------------- sunucu islem kuyrugu (tek nonce)
  let nonce = null;
  let queue = Promise.resolve();
  function serverTx(to, contractAbi, functionName, args) {
    const p = queue.then(() => sendServerTx(to, contractAbi, functionName, args));
    queue = p.catch(() => {});
    return p;
  }
  async function sendServerTx(to, contractAbi, functionName, args, retry = true) {
    const data = encodeFunctionData({ abi: contractAbi, functionName, args });
    if (nonce === null) nonce = await pub.getTransactionCount({ address: server.address, blockTag: 'pending' });
    let gas;
    try {
      gas = await pub.estimateGas({ account: server.address, to, data });
    } catch (e) {
      const err = new Error(revertName(e));
      err.revert = true;
      throw err;
    }
    const f = await fees();
    const raw = await server.signTransaction({
      chainId, type: 'eip1559', to, data, nonce,
      gas: (gas * gasMultiplier(functionName)) / 100n, ...f,
    });
    try {
      const r = await broadcast(raw);
      nonce++;
      return r;
    } catch (e) {
      nonce = null; // sonuc belirsiz olabilir: siradaki islemden once zincirden yeniden okunur
      if (retry && /nonce/i.test(e.message)) {
        return sendServerTx(to, contractAbi, functionName, args, false);
      }
      throw e;
    }
  }

  // ---------------------------------------------------------------- telefon islemleri: hazirla + ilet
  /** Islemi simule eder (gas tahmini = simulasyon). Geri cevrilecekse zincire hic gitmez, hata adini dondurur. */
  const nonces = new Map(); // telefon adresi -> siradaki nonce (RPC butcesi icin)
  async function prepare(from, data) {
    const to = cfg.siradaki;
    const name = fnNameOf(data);
    let gas;
    try {
      gas = await pub.estimateGas({ account: from, to, data });
    } catch (e) {
      const error = revertName(e);
      return { ok: false, error, revert: ERROR_NAMES.has(error), fn: name };
    }
    const key = from.toLowerCase();
    const [n, f] = await Promise.all([
      nonces.has(key) ? nonces.get(key) : pub.getTransactionCount({ address: from, blockTag: 'pending' }),
      fees(),
    ]);
    return {
      ok: true, fn: name, chainId, to, nonce: n,
      gas: ((gas * gasMultiplier(name)) / 100n).toString(),
      maxFeePerGas: f.maxFeePerGas.toString(),
      maxPriorityFeePerGas: f.maxPriorityFeePerGas.toString(),
    };
  }

  async function relay(raw) {
    const tx = parseTransaction(raw);
    if (!tx.to || tx.to.toLowerCase() !== cfg.siradaki.toLowerCase()) throw new Error('Yalnizca Siradaki kontratina islem iletilir');
    if (tx.value && tx.value > 0n) throw new Error('MON gonderen islem iletilmez');
    const from = await recoverTransactionAddress({ serializedTransaction: raw });
    const fn = fnNameOf(tx.data);
    let r;
    try {
      r = await broadcast(raw);
    } catch (e) {
      if (from) nonces.delete(from.toLowerCase());
      const name = revertName(e);
      throw new Error(/nonce/i.test(name) ? 'NonceRetry' : name);
    }
    if (from) nonces.set(from.toLowerCase(), tx.nonce + 1);
    if (r.status !== 'success' && from) {
      // Yaris: simulasyonda gecti ama zincirde baskasi once davrandi (or. son bilet). Nedeni bul.
      try {
        await pub.call({ account: from, to: tx.to, data: tx.data });
        r.error = 'Reverted';
      } catch (e) {
        r.error = revertName(e);
      }
    }
    return { fn, ...r };
  }

  // ---------------------------------------------------------------- log izleme ve durum
  const feed = []; // son olaylar
  const tickets = new Map(); // tokenId -> {eventId, owner, invite, used, returned}
  const events = new Map(); // eventId -> {name, organizer, drawBlock}
  let head = 0;
  let ready = false;
  let firstBlock = 0;
  let lastScanned = 0;
  // Yuk dengeli RPC'de geride kalan bir dugum eksik log dondurebilir: son 10 blok tekrar taranir, gorulenler atlanir.
  const OVERLAP = 10;
  const seen = new Map(); // islem:logIndex -> blok
  let organizersVersion = 0;
  const draws = new Map(); // eventId -> {next: en erken yeniden deneme zamani, inflight: suren gonderim}

  function plain(v) {
    if (typeof v === 'bigint') return v.toString();
    if (Array.isArray(v)) return v.map(plain);
    if (v && typeof v === 'object') return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, plain(x)]));
    return v;
  }

  function apply(name, a) {
    const t = (id) => tickets.get(String(id));
    const known = a.eventId !== undefined && events.get(String(a.eventId));
    if (known) known.seq++;
    if (name === 'OrganizerSet') organizersVersion++;
    switch (name) {
      case 'EventCreated': events.set(String(a.eventId), { name: a.name, organizer: a.organizer, drawBlock: 0, seq: 1 }); break;
      case 'Bought': tickets.set(String(a.tokenId), { eventId: String(a.eventId), owner: a.buyer, invite: false, used: false, returned: false, refunded: false }); break;
      case 'Invited': tickets.set(String(a.tokenId), { eventId: String(a.eventId), owner: a.to, invite: true, used: false, returned: false, refunded: false }); break;
      case 'Returned': if (t(a.tokenId)) t(a.tokenId).returned = true; break;
      case 'ReturnCancelled': if (t(a.tokenId)) t(a.tokenId).returned = false; break;
      case 'Swapped': if (t(a.tokenId)) Object.assign(t(a.tokenId), { owner: a.buyer, returned: false }); break;
      case 'Redeemed': if (t(a.tokenId)) t(a.tokenId).used = true; break;
      case 'Refunded': if (t(a.tokenId)) t(a.tokenId).refunded = true; break;
      case 'DrawScheduled': case 'DrawRescheduled': if (events.get(String(a.eventId))) events.get(String(a.eventId)).drawBlock = Number(a.drawBlock); break;
      case 'Drawn': case 'DoorsOpened': case 'EventCancelled': case 'QueueLeft': case 'Swapped_': break;
    }
    if (['Drawn', 'DoorsOpened', 'EventCancelled', 'QueueLeft', 'ReturnCancelled'].includes(name)) refreshDraw(String(a.eventId));
  }

  /** Kura blogunu zincirden okur. Okuma surerken yeni olay islendiyse sonuc eskimistir: yeniden okunur. */
  async function refreshDraw(eventId) {
    for (let i = 0; i < 5; i++) {
      const ev = events.get(eventId);
      if (!ev) return;
      const seq = ev.seq;
      try {
        const e = await pub.readContract({ address: cfg.siradaki, abi: ABI.Siradaki, functionName: 'getEvent', args: [BigInt(eventId)] });
        if (ev.seq !== seq) continue;
        ev.drawBlock = Number(e.drawBlock);
      } catch {} // drawBlock eski kalirsa keeper yeniden dener ve burasi tekrar cagrilir
      return;
    }
  }

  /** Acilis: gecmisi taramak yerine durumu tek bir bloktan (H) kontrattan kurar; log taramasi H+1'den baslar. */
  async function bootstrap() {
    const H = Number(await rpc('eth_blockNumber'));
    const at = (functionName, args = []) =>
      pub.readContract({ address: cfg.siradaki, abi: ABI.Siradaki, functionName, args, blockNumber: BigInt(H) });
    const [eventCount, ticketCount] = await Promise.all([at('eventCount'), at('ticketCount')]);
    const ids = (n) => Array.from({ length: Number(n) }, (_, i) => BigInt(i + 1));
    const [evs, tks] = await Promise.all([
      Promise.all(ids(eventCount).map((id) => at('getEvent', [id]))),
      Promise.all(ids(ticketCount).map((id) => Promise.all([at('tickets', [id]), at('ownerOf', [id])]))),
    ]);
    evs.forEach((e, i) => events.set(String(i + 1), { name: e.name, organizer: e.organizer, drawBlock: Number(e.drawBlock), seq: 1 }));
    tks.forEach(([[eventId, invite, used, returned, refunded], owner], i) =>
      tickets.set(String(i + 1), { eventId: String(eventId), owner, invite, used, returned, refunded }));
    head = H;
    firstBlock = H + 1;
    lastScanned = H;
    ready = true;
    console.log(`Durum kuruldu: blok ${H}, ${evs.length} etkinlik, ${tks.length} bilet`);
    bus.emit('msg', { type: 'ready' });
  }

  async function scan() {
    head = Number(await rpc('eth_blockNumber'));
    bus.emit('msg', { type: 'block', number: head });
    while (lastScanned < head) {
      const from = Math.max(firstBlock, lastScanned + 1 - OVERLAP);
      const to = Math.min(head, from + 98);
      const logs = await rpc('eth_getLogs', [{ address: [cfg.siradaki, cfg.masa], fromBlock: hex(from), toBlock: hex(to) }]);
      // Bu dongude await yok: tickets, seq ve lastScanned tek parca degisir, ekranlar ondan sonra haberdar edilir.
      const fresh = [];
      for (const l of logs) {
        const key = `${l.transactionHash}:${l.logIndex}`;
        if (seen.has(key)) continue;
        seen.set(key, Number(l.blockNumber));
        let d;
        try { d = decodeEventLog({ abi: ALL_ABI, data: l.data, topics: l.topics }); } catch { continue; }
        apply(d.eventName, d.args);
        const item = { type: 'log', id: key, name: d.eventName, args: plain(d.args), block: Number(l.blockNumber), tx: l.transactionHash };
        feed.push(item);
        if (feed.length > 400) feed.shift();
        fresh.push(item);
      }
      lastScanned = to;
      for (const [key, block] of seen) if (block < to - OVERLAP * 2) seen.delete(key);
      for (const item of fresh) bus.emit('msg', item);
    }
    keeper();
  }

  // Zamani gelen kurayi sunucu ceker (draw herkese acik; sunucu yalnizca hizlandirir).
  // Basarisiz olursa 2 sn sonra yeniden dener; ayni etkinlik icin ayni anda tek islem gonderir.
  const DRAW_RETRY_MS = 2000;
  function keeper() {
    for (const id of events.keys()) drawIfDue(id);
  }
  /** Zamani gelmis kurayi ceker. Zaten gonderiliyorsa ayni sozu dondurur; zamani degilse null. */
  function drawIfDue(id) {
    const e = events.get(id);
    if (!e || !e.drawBlock || head <= e.drawBlock) return null;
    const d = draws.get(id) || { next: 0, inflight: null };
    draws.set(id, d);
    if (d.inflight) return d.inflight;
    if (Date.now() < d.next) return null;
    d.inflight = (async () => {
      try {
        const r = await serverTx(cfg.siradaki, ABI.Siradaki, 'draw', [BigInt(id)]);
        bus.emit('msg', { type: 'keeper', eventId: id, hash: r.hash, status: r.status });
        return r.status === 'success';
      } catch (err) {
        // DrawNotDue hata degildir: kurayi baskasi cekmis olabilir, durumu yenilemek yeter.
        if (err.message !== 'DrawNotDue') console.error(`Kura #${id} cekilemedi, yeniden denenecek: ${err.message}`);
        return false;
      } finally {
        await refreshDraw(id);
        d.next = Date.now() + DRAW_RETRY_MS;
        d.inflight = null;
      }
    })();
    return d.inflight;
  }

  let stopped = false;
  (async function loop() {
    while (!stopped) {
      try { if (!ready) await bootstrap(); await scan(); } catch (e) { console.error('Zincir okunamadi:', revertName(e)); await sleep(1500); }
      await sleep(cfg.pollMs ?? 700);
    }
  })();

  return {
    chainId, pub, server, rpc, bus, feed, tickets, events,
    head: () => head,
    ready: () => ready,
    /** Etkinligin surumu: durumunu degistiren her olayda artar. */
    version: (id) => events.get(String(id))?.seq,
    organizersVersion: () => organizersVersion,
    /** Siradaki'den, bilet listesiyle AYNI bloktan okur. Dugum o blogu henuz gormediyse son bloktan okur. */
    read: async (functionName, args) => {
      const q = { address: cfg.siradaki, abi: ABI.Siradaki, functionName, args };
      const blockNumber = BigInt(lastScanned);
      try { return await pub.readContract({ ...q, blockNumber }); } catch { return pub.readContract(q); }
    },
    serverTx, prepare, relay, drawIfDue,
    /** Yeni kaydolan taze cuzdan: nonce 0 (bir RPC cagrisi tasarrufu; yanlissa relay hatasiyla temizlenir). */
    seedNonce: (a) => { if (!nonces.has(a.toLowerCase())) nonces.set(a.toLowerCase(), 0); },
    stop: () => { stopped = true; },
  };
}
