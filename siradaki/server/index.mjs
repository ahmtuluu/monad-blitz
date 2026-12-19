// Siradaki sunucusu: API + SSE + on yuzu ayni adresten yayinlar. TEK KOPYA calismalidir (nonce sirasi).
import express from 'express';
import { readFileSync, writeFileSync, existsSync, mkdirSync, rmSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { isAddress, getAddress, parseEther, verifyMessage } from 'viem';
import { createChain, abi } from './chain.mjs';
import { attemptMessage, cleanNick, registerMessage } from '../shared/messages.mjs';

const env = process.env;
const DEPLOYMENT = new URL('../deployment.json', import.meta.url);
if (!existsSync(DEPLOYMENT)) {
  console.error('deployment.json yok. Once: npm run deploy');
  process.exit(1);
}
const deployment = JSON.parse(readFileSync(DEPLOYMENT));
const rpcUrls = (env.RPC_URLS || env.RPC_URL || deployment.rpc || '').split(',').map((s) => s.trim()).filter(Boolean);
if (!rpcUrls.length) {
  console.error('RPC adresi yok. RPC_URLS ortam degiskenini girin.');
  process.exit(1);
}
if (!env.SERVER_KEY) {
  console.error('SERVER_KEY yok. Once: npm run keys');
  process.exit(1);
}

const chain = await createChain({
  rpcUrls,
  rps: Number(env.RPC_RPS || 16),
  serverKey: env.SERVER_KEY,
  siradaki: deployment.siradaki,
  masa: deployment.masa,
  pollMs: Number(env.POLL_MS || 700),
});
console.log(`Zincir ${chain.chainId} | sunucu ${chain.server.address} | RPC ${rpcUrls.map((u) => new URL(u).host).join(', ')}`); // yol/anahtar yazilmaz
if (rpcUrls.length < 2) console.warn('!  Tek RPC adresi var, yedek yok. Canlida RPC_URLS icine en az iki adres yazin.');

// ------------------------------------------------------------------ MON havuzu korumasi
const PROD = env.NODE_ENV === 'production';
const REGISTER_CODE = (env.REGISTER_CODE || '').trim();
const MAX_PER_HOUR = Number(env.REGISTER_MAX_PER_HOUR || 60);
if (!REGISTER_CODE) {
  console.warn(PROD
    ? '!! REGISTER_CODE bos: canlida yeni kayitlar KAPALI. Ortam degiskenini girip yeniden baslatin.'
    : '!  REGISTER_CODE bos: herkes kodsuz kayit olabilir (canlida kabul edilmez).');
}
/** Kayan pencere sayaci: pencere icinde en cok max kayit. */
function limiter(max, windowMs) {
  const hits = new Map();
  const recent = (key) => {
    const list = (hits.get(key) || []).filter((t) => Date.now() - t < windowMs);
    if (list.length) hits.set(key, list); else hits.delete(key);
    return list;
  };
  return {
    full: (key) => recent(key).length >= max,
    add: (key) => { hits.set(key, [...recent(key), Date.now()]); },
    undo: (key) => { hits.get(key)?.pop(); },
  };
}
const registrations = limiter(MAX_PER_HOUR, 3600_000); // toplam: salon ayni IP'den cikabilir
const wrongCodes = limiter(50, 600_000); // IP basina 10 dakikada 50 yanlis kod

// ------------------------------------------------------------------ takma ad + simge (zincire yazilmaz)
const DATA_DIR = new URL('../data/', import.meta.url);
mkdirSync(DATA_DIR, { recursive: true });
const PROFILES = new URL('profiles.json', DATA_DIR);
// Demo sifirlama: DATA_RESET degeri her degistiginde BIR KEZ takma adlar silinir ve o ana kadarki etkinlikler gizlenir.
// (Zincirdeki kayitlar silinemez; yalnizca ekranlarda gosterilmez.)
const RESET = new URL('reset.json', DATA_DIR);
let reset = existsSync(RESET) ? JSON.parse(readFileSync(RESET)) : { label: '', firstEvent: 1 };
let resetPending = Boolean(env.DATA_RESET) && env.DATA_RESET !== reset.label;
if (resetPending) rmSync(PROFILES, { force: true });
/** Etkinlik listesi kurulduktan sonra cagrilir. */
function finishReset() {
  if (!resetPending) return;
  reset = { label: env.DATA_RESET, firstEvent: Math.max(0, ...[...chain.events.keys()].map(Number)) + 1 };
  writeFileSync(RESET, JSON.stringify(reset));
  resetPending = false;
  console.log(`Sifirlandi (${reset.label}): takma adlar silindi, #${reset.firstEvent} oncesi etkinlikler gizli`);
}
const visible = (id) => Number(id) >= reset.firstEvent;
const profiles = existsSync(PROFILES) ? JSON.parse(readFileSync(PROFILES)) : {};
let saveTimer = null;
const saveProfiles = () => {
  clearTimeout(saveTimer);
  saveTimer = setTimeout(() => writeFileSync(PROFILES, JSON.stringify(profiles, null, 1)), 200);
};

// ------------------------------------------------------------------ toplu kayit (20 kisi tek islemde)
const pending = [];
let flushTimer = null;
function enqueueRegistration(address) {
  return new Promise((resolve, reject) => {
    pending.push({ address, resolve, reject });
    if (pending.length >= 20) flush();
    else if (!flushTimer) flushTimer = setTimeout(flush, Number(env.BATCH_MS || 1200));
  });
}
async function flush() {
  clearTimeout(flushTimer);
  flushTimer = null;
  const batch = pending.splice(0, 20);
  if (!batch.length) return;
  try {
    const r = await chain.serverTx(deployment.masa, abi.KayitMasasi, 'registerBatch', [batch.map((b) => b.address)]);
    batch.forEach((b) => b.resolve(r));
  } catch (e) {
    batch.forEach((b) => b.reject(e));
  }
  if (pending.length) flush();
}

/** Metni gercekten bu adres mi imzaladi? Bozuk imza hata firlatmaz, false doner. */
async function signedBy(address, message, signature) {
  if (!/^0x[0-9a-fA-F]{130}$/.test(String(signature || ''))) return false;
  return verifyMessage({ address, message, signature }).catch(() => false);
}

// ------------------------------------------------------------------ uygulama
const app = express();
app.set('trust proxy', Number(env.TRUST_PROXY ?? (PROD ? 1 : 0))); // Railway/Render vekilinin arkasinda gercek IP
app.use(express.json({ limit: '32kb' }));
const wrap = (fn) => (req, res) => fn(req, res).catch((e) => res.status(400).json({ ok: false, error: e.message || String(e) }));
const addr = (a) => {
  if (!isAddress(a || '')) throw new Error('Gecersiz adres');
  return getAddress(a);
};

app.get('/api/config', (req, res) => {
  res.json({
    chainId: chain.chainId,
    siradaki: deployment.siradaki,
    masa: deployment.masa,
    money: deployment.money,
    explorer: deployment.explorer || env.EXPLORER_URL || '',
    registerCodeRequired: Boolean(REGISTER_CODE) || PROD,
    windowBlocks: 60,
    drawWindow: 100,
    blockMs: Number(env.BLOCK_MS || 300),
    head: chain.head(),
  });
});

app.post('/api/register', wrap(async (req, res) => {
  const address = addr(req.body.address);
  const nick = cleanNick(req.body.nick);
  const icon = Math.max(0, Math.min(47, Number(req.body.icon) | 0));
  if (nick.length < 2) throw new Error('Takma ad en az 2 karakter');
  if (PROD && !REGISTER_CODE) throw new Error('Kayit kapali: sunucuda REGISTER_CODE ayarlanmamis');
  if (REGISTER_CODE) {
    if (wrongCodes.full(req.ip)) throw new Error('Cok fazla yanlis kod denendi, 10 dakika sonra tekrar deneyin');
    if (String(req.body.code || '').trim() !== REGISTER_CODE) {
      wrongCodes.add(req.ip);
      throw new Error('Kayit kodu yanlis');
    }
  }
  const message = registerMessage({ chainId: chain.chainId, siradaki: deployment.siradaki, address, nick, icon });
  if (!(await signedBy(address, message, req.body.sig))) throw new Error('Imza gecersiz');
  // Profil bir kez yazilir, degismez: yoksa bilet satan kisi kendini alici gibi gosterebilir (v4 Bolum 12, T4).
  const saveProfile = () => {
    if (!profiles[address]) {
      profiles[address] = { nick, icon };
      saveProfiles();
      chain.bus.emit('msg', { type: 'profile', address, nick, icon });
    }
    return profiles[address];
  };
  const registered = await chain.pub.readContract({ address: deployment.masa, abi: abi.KayitMasasi, functionName: 'registered', args: [address] });
  if (registered) return res.json({ ok: true, already: true, profile: saveProfile() });
  if (registrations.full('all')) throw new Error('Saatlik kayit siniri doldu, ekibe haber verin');
  registrations.add('all');
  const r = await enqueueRegistration(address).catch((e) => { registrations.undo('all'); throw e; });
  if (r.status !== 'success') throw new Error('Kayit islemi zincirde basarisiz oldu, tekrar deneyin');
  const profile = saveProfile();
  if ((await chain.pub.getTransactionCount({ address })) === 0) chain.seedNonce(address);
  const mon = await chain.pub.getBalance({ address });
  if (mon === 0n) chain.bus.emit('msg', { type: 'warning', message: 'KayitMasasi MON havuzu bos: yeni kayitlara gas gitmiyor' });
  res.json({ ok: true, hash: r.hash, gasSent: mon > 0n, profile });
}));

app.get('/api/profiles', (req, res) => res.json(profiles));

const LOW_MON = parseEther(env.LOW_MON || '0.05'); // yaklasik bir siraya giris + cikis
app.get('/api/me', wrap(async (req, res) => {
  const address = addr(req.query.address);
  const [mon, money, registered] = await Promise.all([
    chain.pub.getBalance({ address }),
    chain.pub.readContract({ address: deployment.money, abi: abi.TestTRY, functionName: 'balanceOf', args: [address] }),
    chain.pub.readContract({ address: deployment.masa, abi: abi.KayitMasasi, functionName: 'registered', args: [address] }),
  ]);
  const myTickets = [...chain.tickets].filter(([, t]) => t.owner.toLowerCase() === address.toLowerCase()).map(([id, t]) => ({ id, ...t }));
  res.json({ address, lowMon: mon < LOW_MON, mon: mon.toString(), money: money.toString(), registered, profile: profiles[address] || null, tickets: myTickets });
}));

/** Surume bagli onbellek: surum degismedikce zincire gidilmez. Hatayla biten okuma saklanmaz. */
const cache = new Map(); // anahtar -> {version, p}
function cached(key, version, load) {
  const hit = cache.get(key);
  if (hit && hit.version === version) return hit.p;
  const p = load();
  cache.set(key, { version, p });
  p.catch(() => { if (cache.get(key)?.p === p) cache.delete(key); });
  if (cache.size > 2000) cache.delete(cache.keys().next().value);
  return p;
}

// Etkinlik durumu: kontrattaki her degisiklik olay yazar, olay islenince surum artar.
async function eventState(id) {
  const version = chain.version(id);
  if (!version || !visible(id)) throw new Error('Etkinlik bulunamadi');
  const state = await cached(`event:${id}`, version, async () => {
    const tickets = [...chain.tickets].filter(([, t]) => t.eventId === String(id)).map(([tid, t]) => ({ id: tid, ...t }));
    const [e, queue, pool] = await Promise.all(['getEvent', 'queue', 'pool'].map((fn) => chain.read(fn, [BigInt(id)])));
    return {
      id: String(id), name: e.name, organizer: e.organizer, capacity: e.capacity, quota: e.quota,
      publicMinted: e.publicMinted, inviteMinted: e.inviteMinted, status: ['None', 'Sale', 'Open', 'Ended', 'Cancelled'][e.status],
      withdrawn: e.withdrawn, doorsBy: Number(e.doorsBy), price: e.price.toString(), revenue: e.revenue.toString(),
      drawBlock: Number(e.drawBlock), poolCount: e.poolCount, queue, pool: pool.map(String), tickets,
    };
  });
  return { ...state, head: chain.head() };
}

// Acilista durum kontrattan kurulana kadar bos liste yerine "hazir degil" doner; ekranlar "Yukleniyor" yazar.
app.use(['/api/events', '/api/event', '/api/gate'], (req, res, next) =>
{
  if (!chain.ready()) return res.status(503).json({ ok: false, error: 'Yukleniyor' });
  finishReset();
  next();
});

app.get('/api/events', wrap(async (req, res) => {
  const ids = [...chain.events.keys()].filter(visible);
  res.json(await Promise.all(ids.map(eventState)));
}));

app.get('/api/event/:id', wrap(async (req, res) => res.json(await eventState(Number(req.params.id)))));

app.get('/api/gate', wrap(async (req, res) => {
  const id = BigInt(req.query.event);
  const who = addr(req.query.address);
  const ok = await cached(`gate:${id}:${who}`, chain.version(id), () => chain.read('isGate', [id, who]));
  res.json({ ok });
}));

app.get('/api/organizer', wrap(async (req, res) => {
  const who = addr(req.query.address);
  const ok = await cached(`organizer:${who}`, chain.organizersVersion(), () => chain.read('isOrganizer', [who]));
  res.json({ ok });
}));

app.get('/api/feed', (req, res) => res.json(chain.feed.slice(-100)));

// Sahneye uyari: kayitli kisi, kendi imzasi, en cok 30 sn'lik; ayni imza bir kez, kisi basi 3 sn'de bir.
const ATTEMPT_MS = 30_000;
const usedAttempts = new Map(); // adres:zaman:veri -> gorulme
const lastAlert = new Map(); // adres -> zaman
async function announceRejection(from, data, { ts, sig }, r) {
  const now = Date.now();
  if (r.error !== 'TransferDisabled' && !(r.revert && r.fn === 'redeem')) return; // sahne yalnizca bunlari gosterir
  if (!profiles[from] || !Number.isInteger(ts) || Math.abs(now - ts) > ATTEMPT_MS) return;
  for (const [s, at] of usedAttempts) if (now - at > ATTEMPT_MS * 2) usedAttempts.delete(s);
  const message = attemptMessage({ chainId: chain.chainId, siradaki: deployment.siradaki, from, data, ts });
  if (!(await signedBy(from, message, sig))) return;
  const id = `${from}:${ts}:${data}`;
  if (usedAttempts.has(id) || now - (lastAlert.get(from) || 0) < 3000) return;
  usedAttempts.set(id, now);
  lastAlert.set(from, now);
  chain.bus.emit('msg', { type: 'rejected', from, fn: r.fn, error: r.error });
}

app.post('/api/prepare', wrap(async (req, res) => {
  const from = addr(req.body.from);
  const data = String(req.body.data || '');
  if (!/^0x[0-9a-fA-F]*$/.test(data)) throw new Error('Gecersiz veri');
  const r = await chain.prepare(from, data);
  if (!r.ok) await announceRejection(from, data, req.body, r);
  res.json(r);
}));

app.post('/api/relay', wrap(async (req, res) => {
  const r = await chain.relay(String(req.body.raw || ''));
  res.json({ ok: r.status === 'success', ...r });
}));

// Sahnedeki "Kurayi cek": sahnenin cuzdani yok, islemi sunucu gonderir. Zamani gelmemisse hicbir sey yapmaz.
app.post('/api/draw', wrap(async (req, res) => {
  const p = chain.drawIfDue(String(req.body.event || ''));
  res.json({ ok: p ? await p : false });
}));

app.get('/api/stream', (req, res) => {
  res.writeHead(200, { 'content-type': 'text/event-stream', 'cache-control': 'no-cache', connection: 'keep-alive', 'x-accel-buffering': 'no' });
  const send = (m) => res.write(`data: ${JSON.stringify(m)}\n\n`);
  send({ type: 'block', number: chain.head() });
  chain.bus.on('msg', send);
  const ping = setInterval(() => res.write(': ping\n\n'), 15000);
  req.on('close', () => { chain.bus.off('msg', send); clearInterval(ping); });
});

app.get('/api/health', wrap(async (req, res) => {
  const [masaMon, serverMon] = await Promise.all([
    chain.pub.getBalance({ address: deployment.masa }),
    chain.pub.getBalance({ address: chain.server.address }),
  ]);
  res.json({
    ok: true, ready: chain.ready(), head: chain.head(), rpcCalls: chain.rpc.stats,
    masaMon: Number(masaMon) / 1e18, serverMon: Number(serverMon) / 1e18,
  });
}));

// on yuz (vite build ciktisi)
const dist = fileURLToPath(new URL('../dist/', import.meta.url));
if (existsSync(dist)) {
  app.use(express.static(dist));
  app.get('*', (req, res) => res.sendFile('index.html', { root: dist }));
}

const port = Number(env.PORT || 8787);
app.listen(port, () => console.log(`Siradaki http://localhost:${port}`));
