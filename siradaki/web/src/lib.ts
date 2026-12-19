import { useEffect, useRef, useState, useCallback } from 'react';
import { encodeFunctionData, type Abi, type Hex } from 'viem';
import { generatePrivateKey, privateKeyToAccount, type PrivateKeyAccount } from 'viem/accounts';
import abiAll from '../../shared/abi.json';
import { attemptMessage, cleanNick, registerMessage } from '../../shared/messages.mjs';

export const SIRADAKI_ABI = abiAll.Siradaki as Abi;

// ------------------------------------------------------------------ tipler
export interface Config {
  chainId: number; siradaki: string; masa: string; money: string; explorer: string;
  registerCodeRequired: boolean; windowBlocks: number; drawWindow: number; blockMs: number; head: number;
}
export interface TicketInfo { id: string; eventId: string; owner: string; invite: boolean; used: boolean; returned: boolean; refunded: boolean }
export interface EventState {
  id: string; name: string; organizer: string; capacity: number; quota: number; publicMinted: number; inviteMinted: number;
  status: 'None' | 'Sale' | 'Open' | 'Ended' | 'Cancelled'; withdrawn: boolean; doorsBy: number; price: string; revenue: string;
  drawBlock: number; poolCount: number; queue: string[]; pool: string[]; tickets: TicketInfo[]; head: number;
}
export interface Profile { nick: string; icon: number }
export interface StreamMsg { type: string; [k: string]: any }

// ------------------------------------------------------------------ kucuk yardimcilar
export const ICONS = [
  '🦊', '🐼', '🐸', '🦁', '🐯', '🐨', '🐙', '🦄', '🐝', '🦋', '🐢', '🐬',
  '🦉', '🐧', '🦜', '🐳', '🦖', '🐲', '🌵', '🌻', '🍄', '🌈', '⚡', '🔥',
  '🍉', '🍋', '🍒', '🥑', '🌶️', '🍩', '🎸', '🥁', '🎺', '🎻', '🎧', '🎤',
  '🚀', '🛸', '⚓', '🎈', '🎲', '🧩', '🪐', '⭐', '🌙', '☂️', '🧿', '💎',
];
export const lc = (a?: string) => (a || '').toLowerCase();
export const short = (a: string) => `${a.slice(0, 6)}…${a.slice(-4)}`;
export const tl = (v: string | bigint | number) =>
  (Number(v) / 100).toLocaleString('tr-TR', { minimumFractionDigits: 0, maximumFractionDigits: 2 }) + ' ₺';

const ERRORS: Record<string, string> = {
  TransferDisabled: 'Bilet başkasına gönderilemez. Bırakırsan sıradaki alır, paran sana döner.',
  HasTicket: 'Zaten biletin var. Kişi başı bir bilet.',
  InQueue: 'Zaten sıradasın.',
  NotInQueue: 'Sırada değilsin.',
  SoldOut: 'Biletler tükendi. Sıraya girebilirsin.',
  NotRegistered: 'Önce kayıt ol.',
  SalesClosed: 'Satış kapandı.',
  DrawPending: 'Sırada bekleyen var, kura çekilecek. İadeden artık vazgeçemezsin.',
  DrawNotDue: 'Kuranın zamanı gelmedi.',
  StaleCode: 'Kod eskimiş (18 sn). Kapıdaki güncel kodu okut.',
  FutureCode: 'Kod geçersiz (ileri tarihli).',
  BadGateSig: 'Bu kod bu etkinliğin kapısına ait değil.',
  AlreadyUsed: 'Bu bilet zaten kapıdan geçti.',
  NotOwner: 'Bu bilet senin değil.',
  WrongStatus: 'Etkinlik bu işlem için uygun durumda değil.',
  InviteNotReturnable: 'Davetiye iade edilemez.',
  QuotaFull: 'Davetiye kotası dolu.',
  NotOrganizer: 'Bu cüzdan onaylı organizatör değil.',
  NotEventOrganizer: 'Bu etkinliğin organizatörü değilsin.',
  AlreadyWithdrawn: 'Gelir zaten çekildi.',
  CannotCancel: 'Şu an iptal edilemez.',
  AlreadyRefunded: 'İade zaten alındı.',
  AlreadyReturned: 'Bilet zaten havuzda.',
  NotReturned: 'Bilet havuzda değil.',
  BadParams: 'Geçersiz değerler.',
  InsufficientGas: 'MON bitti. Ekipten iste.',
  RpcDown: 'Ağa ulaşılamıyor. Birkaç saniye sonra tekrar dene.',
  TxUnknown: 'İşlemin sonucu henüz belli değil. Tekrar denemeden önce birkaç saniye bekleyip ekranı kontrol et.',
};
export const explain = (e: string) => ERRORS[e] || e;

/** Kapi QR'i: SRD|etkinlik|blok|imza. Bozuksa null. */
export function parseGateCode(text: string) {
  const m = /^SRD\|(\d{1,18})\|(\d{1,18})\|(0x[0-9a-fA-F]{130})$/.exec(text.trim());
  return m ? { eventId: m[1], block: BigInt(m[2]), sig: m[3] as Hex } : null;
}

// ------------------------------------------------------------------ API
export async function api<T = any>(path: string, body?: unknown): Promise<T> {
  const r = await fetch(path, body ? { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) } : {});
  const j = await r.json();
  if (!r.ok && j?.error) throw new Error(j.error);
  return j;
}

// ------------------------------------------------------------------ yerel cuzdan (her rol ayri anahtar)
export function useWallet(role: string): PrivateKeyAccount {
  const [acc] = useState(() => {
    const k = `siradaki:${role}:key`;
    let key = localStorage.getItem(k) as Hex | null;
    if (!key) {
      key = generatePrivateKey();
      localStorage.setItem(k, key);
    }
    return privateKeyToAccount(key);
  });
  return acc;
}

/** Kayit: ad ve simge cuzdanla imzalanir, boylece kimse baskasinin profilini yazamaz. */
export async function register(acc: PrivateKeyAccount, cfg: Config, p: { nick: string; icon: number; code?: string }) {
  const nick = cleanNick(p.nick);
  const message = registerMessage({ chainId: cfg.chainId, siradaki: cfg.siradaki, address: acc.address, nick, icon: p.icon });
  const r = await api('/api/register', { address: acc.address, nick, icon: p.icon, code: p.code, sig: await acc.signMessage({ message }) });
  if (!r.ok) throw new Error(r.error || 'Kayıt olmadı');
  return r;
}

export interface TxResult { ok: boolean; error?: string; hash?: string; fn?: string; ms?: number; events?: string[] }

/** Telefon islemi: sunucu simule eder (gerekirse hata adini dondurur), telefon imzalar, sunucu iletir. */
export async function sendTx(acc: PrivateKeyAccount, functionName: string, args: unknown[], retry = true): Promise<TxResult> {
  try {
    return await sendOnce(acc, functionName, args);
  } catch (e: any) {
    if (retry && /NonceRetry|nonce/i.test(e?.message || '')) return sendTx(acc, functionName, args, false);
    throw e;
  }
}

async function sendOnce(acc: PrivateKeyAccount, functionName: string, args: unknown[]): Promise<TxResult> {
  const t0 = performance.now();
  const data = encodeFunctionData({ abi: SIRADAKI_ABI, functionName, args } as any);
  const { chainId, siradaki } = await getConfig();
  const ts = Date.now();
  const sig = await acc.signMessage({ message: attemptMessage({ chainId, siradaki, from: acc.address, data, ts }) });
  const prep = await api('/api/prepare', { from: acc.address, data, ts, sig });
  if (!prep.ok) return { ok: false, error: prep.error, fn: prep.fn };
  const raw = await acc.signTransaction({
    chainId: prep.chainId, type: 'eip1559', to: prep.to, data, nonce: prep.nonce,
    gas: BigInt(prep.gas), maxFeePerGas: BigInt(prep.maxFeePerGas), maxPriorityFeePerGas: BigInt(prep.maxPriorityFeePerGas),
  });
  const r = await api('/api/relay', { raw });
  return { ok: r.ok, hash: r.hash, error: r.ok ? undefined : (r.error || 'İşlem geri çevrildi'), fn: r.fn, events: r.events, ms: Math.round(performance.now() - t0) };
}

// ------------------------------------------------------------------ canli akis
type Listener = (m: StreamMsg) => void;
const listeners = new Set<Listener>();
let es: EventSource | null = null;
function ensureStream() {
  if (es) return;
  es = new EventSource('/api/stream');
  es.onmessage = (e) => {
    const m = JSON.parse(e.data);
    listeners.forEach((l) => l(m));
  };
  // Sunucu yeniden baslarken vekil 502 dondururse tarayici bir daha denemez: biz yeniden baglaniriz.
  es.onerror = () => {
    if (es?.readyState !== EventSource.CLOSED) return;
    es = null;
    setTimeout(ensureStream, 2000);
  };
}
export function useStream(fn: Listener) {
  const ref = useRef(fn);
  ref.current = fn;
  useEffect(() => {
    ensureStream();
    const l: Listener = (m) => ref.current(m);
    listeners.add(l);
    return () => { listeners.delete(l); };
  }, []);
}

export function useHead(initial = 0) {
  const [head, setHead] = useState(initial);
  useStream((m) => { if (m.type === 'block') setHead(m.number); });
  return head;
}

let cfgOnce: Promise<Config> | null = null;
function getConfig() {
  cfgOnce ??= api<Config>('/api/config').catch((e) => { cfgOnce = null; throw e; });
  return cfgOnce;
}
export function useConfig() {
  const [cfg, setCfg] = useState<Config | null>(null);
  useEffect(() => { getConfig().then(setCfg).catch(() => setTimeout(() => location.reload(), 3000)); }, []);
  return cfg;
}

export function useProfiles() {
  const [p, setP] = useState<Record<string, Profile>>({});
  useEffect(() => {
    api<Record<string, Profile>>('/api/profiles').then((x) => setP(Object.fromEntries(Object.entries(x).map(([k, v]) => [lc(k), v]))));
  }, []);
  useStream((m) => { if (m.type === 'profile') setP((o) => ({ ...o, [lc(m.address)]: { nick: m.nick, icon: m.icon } })); });
  return p;
}

/** Etkinlik listesi; zincirde olay oldukca ve 5 sn'de bir yenilenir. */
export function useEvents() {
  const [list, setList] = useState<EventState[]>([]);
  const [ready, setReady] = useState(false); // ilk liste gelene kadar "Yukleniyor"
  const load = useCallback(() => api<EventState[]>('/api/events').then((l) => { setList(l); setReady(true); }).catch(() => {}), []);
  const timer = useRef<number | undefined>(undefined);
  useEffect(() => { load(); const t = setInterval(load, 5000); return () => clearInterval(t); }, [load]);
  useStream((m) => {
    if (m.type === 'log' || m.type === 'keeper' || m.type === 'ready') {
      clearTimeout(timer.current);
      timer.current = window.setTimeout(load, 120);
    }
  });
  return { list, ready, reload: load };
}

/** Kura blogu gecti ama kimse cekmedi: sunucu takilmis olabilir, "Kurayi cek" dugmesi gosterilir. */
export const drawOverdue = (ev: EventState | null, head: number) => !!ev && ev.status === 'Sale' && ev.drawBlock > 0 && head > ev.drawBlock + 20;

const isLive = (e: EventState) => e.status === 'Sale' || e.status === 'Open';
export const ticketOf = (e: EventState, my: string) => e.tickets.find((t) => lc(t.owner) === lc(my));
export const queuePosOf = (e: EventState, my: string) => e.queue.findIndex((a) => lc(a) === lc(my));

/** Kisinin bu etkinlikte yapacak isi var mi? (kilitli para, kullanilmamis bilet, alinmamis iade) */
function hasBusiness(e: EventState, my: string) {
  if (queuePosOf(e, my) >= 0) return true;
  const t = ticketOf(e, my);
  return !!t && ((isLive(e) && !t.used) || (e.status === 'Cancelled' && !t.invite && !t.refunded));
}

/** Secili etkinlik: URL'deki ?e=; telefonda once kisinin biletinin/sirasinin oldugu; yoksa satistaki/acik son etkinlik. */
export function pickEvent(list: EventState[], wanted?: string | null, my?: string) {
  if (wanted) return list.find((e) => e.id === wanted) || null;
  const last = (f: (e: EventState) => boolean) => list.filter(f).pop();
  return (my && (last((e) => hasBusiness(e, my)) || last((e) => isLive(e) && !!ticketOf(e, my))))
    || last(isLive) || list[list.length - 1] || null;
}

/** Telefondaki listeler, yeniden eskiye: kisinin bileti/sirasi olanlar ve satistaki digerleri. */
export function splitEvents(list: EventState[], my: string) {
  const isMine = (e: EventState) => !!ticketOf(e, my) || queuePosOf(e, my) >= 0;
  return { mine: list.filter(isMine).reverse(), others: list.filter((e) => !isMine(e) && e.status === 'Sale').reverse() };
}

export function txLink(cfg: Config | null, hash?: string) {
  return cfg?.explorer && hash ? `${cfg.explorer}/tx/${hash}` : undefined;
}

export const STATUS_TR: Record<string, string> = { Sale: 'Satışta', Open: 'Kapılar açık', Ended: 'Bitti', Cancelled: 'İptal', None: '-' };
