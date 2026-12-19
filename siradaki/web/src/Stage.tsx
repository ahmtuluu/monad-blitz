import { useEffect, useRef, useState } from 'react';
import QRCode from 'qrcode';
import { api, drawOverdue, useConfig, useEvents, useHead, useProfiles, useStream, pickEvent, ICONS, lc, short, tl, STATUS_TR, type Profile, type StreamMsg } from './lib';

interface FeedLine { icon: string; text: string; tone: string }

/** Sahne / projeksiyon: sira, havuz, kura geri sayimi, kura animasyonu, canli zincir akisi. */
export function Stage() {
  const cfg = useConfig();
  const head = useHead();
  const profiles = useProfiles();
  const { list, ready } = useEvents();
  const wanted = new URLSearchParams(location.hash.split('?')[1] || '').get('e');
  const ev = pickEvent(list, wanted);
  const [feed, setFeed] = useState<StreamMsg[]>([]);
  const [blocked, setBlocked] = useState(0);
  const [drawing, setDrawing] = useState(false);
  const [draw, setDraw] = useState<{ cands: string[]; winner: string; started: number } | null>(null);
  const [swap, setSwap] = useState<{ seller: string; buyer: string; instant: boolean } | null>(null);
  const lastQueue = useRef<string[]>([]);
  const n = useRef(0);
  useEffect(() => {
    // sahne yenilenince akis bos baslamasin; canli gelenlerle cakisan kayitlar id ile ayiklanir
    api<StreamMsg[]>('/api/feed').then((old) => setFeed((f) => {
      const ids = new Set(f.map((m) => m.id));
      return [...f, ...old.reverse().filter((m) => !ids.has(m.id))];
    })).catch(() => {});
  }, []);
  if (ev) lastQueue.current = ev.queue.length ? ev.queue : lastQueue.current;

  const who = (a?: string) => {
    const p: Profile | undefined = profiles[lc(a)];
    return p ? `${ICONS[p.icon]} ${p.nick}` : short(a || '0x0000000000');
  };

  const line = (m: StreamMsg): FeedLine | null => {
    const L = (icon: string, text: string, tone = ''): FeedLine => ({ icon, text, tone });
    if (m.type === 'rejected') {
      if (m.error === 'TransferDisabled') return L('⛔', `${who(m.from)} bileti elden satmaya çalıştı: TransferDisabled`, 'bad');
      if (m.fn === 'redeem') return L('⛔', `${who(m.from)} kapıda geri çevrildi: ${m.error}`, 'bad');
      return null;
    }
    const a = m.args;
    if (ev && a.eventId !== undefined && a.eventId !== ev.id) return null;
    switch (m.name) {
      case 'Registered': return L('👋', `${who(a.user)} katıldı`, 'dim');
      case 'Bought': return L('🎟️', `${who(a.buyer)} bilet aldı · ${tl(a.price)}`);
      case 'Invited': return L('✉️', `${who(a.to)} davetiye aldı (kota)`);
      case 'QueueJoined': return L('⏳', `${who(a.user)} sıraya girdi · ${a.queueLength}. sırada`, 'dim');
      case 'QueueLeft': return L('↩️', `${who(a.user)} sıradan çıktı, parası döndü`, 'dim');
      case 'Returned': return L('🔁', `${who(a.seller)} biletini bıraktı`);
      case 'DrawScheduled': case 'DrawRescheduled': return L('🎲', `Kura blok ${a.drawBlock}'de çekilecek`, 'accent');
      case 'Drawn': return L('🎉', `Kurayı ${who(a.winner)} kazandı · ${a.candidates} aday`, 'accent');
      case 'Swapped': return L('⇄', `${who(a.seller)} → ${who(a.buyer)} · bilet ve ${tl(a.price)} tek işlemde${a.instant ? ' · sıranın başına' : ''}`, 'good');
      case 'DoorsOpened': return L('🚪', 'Kapılar açıldı, satış kapandı', 'accent');
      case 'Redeemed': return L('✅', `${who(a.holder)} içeri girdi`, 'good');
      case 'Refunded': return L('↩️', `${who(a.to)} parasını geri aldı`, 'dim');
      case 'EventCancelled': return L('🛑', 'Etkinlik iptal edildi, herkes parasını geri alabilir', 'bad');
      case 'Withdrawn': return L('💰', `Organizatör ${tl(a.amount)} çekti`);
    }
    return null;
  };

  useStream((m: StreamMsg) => {
    if (m.type !== 'log' && m.type !== 'rejected') return;
    const item = m.type === 'log' ? m : { ...m, id: `r${++n.current}` };
    setFeed((f) => (f.some((x) => x.id === item.id) ? f : [item, ...f].slice(0, 200)));
    if (m.type === 'rejected') {
      if (m.error === 'TransferDisabled') setBlocked((b) => b + 1);
      return;
    }
    const a = m.args;
    if (ev && a.eventId !== undefined && a.eventId !== ev.id) return;
    if (m.name === 'Drawn') setDraw({ cands: lastQueue.current.length ? lastQueue.current : [a.winner], winner: a.winner, started: Date.now() });
    if (m.name === 'Swapped' && a.instant) setSwap({ seller: a.seller, buyer: a.buyer, instant: true });
  });

  const joinUrl = wanted ? `${location.origin}/#/?e=${wanted}` : `${location.origin}/`;
  const [joinQr, setJoinQr] = useState('');
  useEffect(() => { QRCode.toDataURL(joinUrl, { margin: 1, width: 480 }).then(setJoinQr); }, [joinUrl]);

  useEffect(() => { if (swap) { const t = setTimeout(() => setSwap(null), 3500); return () => clearTimeout(t); } }, [swap]);

  if (!ev || !cfg) return <div className="stage center"><h1 className="logo">Sıradaki</h1><p>{ready ? 'Etkinlik bekleniyor…' : 'Yükleniyor…'}</p></div>;

  const sold = ev.publicMinted + ev.inviteMinted;
  const blocksLeft = ev.drawBlock ? Math.max(0, ev.drawBlock - head) : 0;

  return (
    <div className="stage">
      <header>
        <div>
          <h1 className="logo">Sıradaki</h1>
          <p className="tag">Satıcı alıcıyı seçemez. Fiyatı değiştiremez.</p>
        </div>
        <div className="stage-ev">
          <h2>{ev.name}</h2>
          <span className={`pill s-${ev.status}`}>{STATUS_TR[ev.status]}</span>
          <span className="block-no">blok {head.toLocaleString('tr-TR')}</span>
        </div>
        <div className="join">
          {joinQr && <img src={joinQr} alt="Katılım QR kodu" />}
          <div>Telefonunla okut, katıl<b>{location.host}</b></div>
        </div>
      </header>

      <main className="stage-grid">
        <section className="panel">
          <h3>Salon</h3>
          <div className="cap">
            {Array.from({ length: ev.capacity }).map((_, i) => {
              const t = ev.tickets[i];
              const p = t && profiles[lc(t.owner)];
              return (
                <div key={i} className={`seat ${t ? (t.used ? 'in' : t.returned && ev.status === 'Sale' ? 'ret' : 'sold') : ''} ${i >= ev.capacity - ev.quota && !t ? 'quota' : ''}`}>
                  {p ? ICONS[p.icon] : t ? '🎟️' : ''}
                </div>
              );
            })}
          </div>
          <div className="nums">
            <div><b>{sold}/{ev.capacity}</b><small>satılan</small></div>
            <div><b>{tl(ev.price)}</b><small>sabit fiyat</small></div>
            <div><b>{ev.quota}</b><small>davetiye kotası</small></div>
            <div className="blocked"><b>{blocked}</b><small>engellenen elden satış</small></div>
          </div>
        </section>

        <section className="panel">
          <h3>Sıra <small>{ev.queue.length} kişi · paraları kilitli</small></h3>
          <ol className="queue">
            {ev.queue.map((a, i) => (
              <li key={a}><span className="pos">{i + 1}</span>{who(a)}</li>
            ))}
            {!ev.queue.length && <li className="empty">Sıra boş</li>}
          </ol>
          <h3>Bırakılan biletler <small>{ev.status === 'Sale' ? ev.poolCount : 0}</small></h3>
          <div className="pool">
            {ev.status === 'Sale' && ev.tickets.filter((t) => t.returned).map((t) => <span key={t.id} className="pool-t">#{t.id} {who(t.owner)}</span>)}
            {(!ev.poolCount || ev.status !== 'Sale') && <span className="empty">—</span>}
          </div>
          {ev.drawBlock > 0 && (
            <div className="countdown big">
              <div className="bar" style={{ width: `${100 - (blocksLeft / cfg.drawWindow) * 100}%` }} />
              <span>{blocksLeft > 0 ? `🎲 Kura: ${blocksLeft} blok · ~${Math.ceil((blocksLeft * cfg.blockMs) / 1000)} sn` : '🎲 Kura çekiliyor…'}</span>
            </div>
          )}
          {drawOverdue(ev, head) && (
            <button className="btn" disabled={drawing} onClick={() => { setDrawing(true); api('/api/draw', { event: ev.id }).catch(() => {}).finally(() => setDrawing(false)); }}>
              🎲 Kurayı çek
            </button>
          )}
          <p className="rule">
            {ev.queue.length >= 3 && ev.poolCount === 0
              ? 'Sıra kalabalık: bırakılan bilet ANINDA sıranın başındakine geçer.'
              : 'Sıra kısa: bırakılan bilet 100 blok sonra kura ile satılır. Satıcı seçemez.'}
          </p>
        </section>

        <section className="panel feed">
          <h3>Zincirde şimdi</h3>
          <ul>
            {feed.map((m) => ({ m, l: line(m) })).filter((x) => x.l).slice(0, 14).map(({ m, l }) => (
              <li key={m.id} className={l!.tone}>
                <span className="fi">{l!.icon}</span>
                <span className="ft">{l!.text}</span>
                {m.tx && cfg.explorer ? <a href={`${cfg.explorer}/tx/${m.tx}`} target="_blank" rel="noreferrer">#{m.block}</a> : m.block ? <small>#{m.block}</small> : null}
              </li>
            ))}
          </ul>
        </section>
      </main>

      {draw && <DrawOverlay draw={draw} who={who} onDone={() => setDraw(null)} />}
      {swap && !draw && (
        <div className="swap-overlay">
          <span>{who(swap.seller)}</span>
          <span className="arrow">⇄</span>
          <span>{who(swap.buyer)}</span>
          <small>Bilet sıranın başına geçti · para satıcıya · tek işlem</small>
        </div>
      )}
    </div>
  );
}

function DrawOverlay({ draw, who, onDone }: { draw: { cands: string[]; winner: string }; who: (a: string) => string; onDone: () => void }) {
  const [i, setI] = useState(0);
  const [done, setDone] = useState(false);
  useEffect(() => {
    let k = 0;
    let delay = 60;
    let t: number;
    const total = 26 + Math.floor(Math.random() * 6);
    const step = () => {
      k++;
      if (k >= total) {
        setDone(true);
        t = window.setTimeout(onDone, 3500);
        return;
      }
      setI(k);
      delay *= 1.1;
      t = window.setTimeout(step, delay);
    };
    t = window.setTimeout(step, delay);
    return () => clearTimeout(t);
  }, []);
  const shown = done ? draw.winner : draw.cands[i % draw.cands.length];
  return (
    <div className={`draw-overlay ${done ? 'done' : ''}`}>
      <small>{done ? 'KAZANAN' : `KURA · ${draw.cands.length} aday · blockhash`}</small>
      <b>{who(shown)}</b>
      {done && <small>Bilet ve para tek işlemde el değiştirdi</small>}
    </div>
  );
}
