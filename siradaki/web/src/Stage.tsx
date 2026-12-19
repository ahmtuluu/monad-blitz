import { useEffect, useRef, useState } from 'react';
import QRCode from 'qrcode';
import { api, drawOverdue, useConfig, useEvents, useHead, useProfiles, useStream, pickEvent, ICONS, lc, short, tl, STATUS_TR, type Profile, type StreamMsg } from './lib';

interface FeedItem { id: number; icon: string; text: string; tone: string; tx?: string; block?: number }

/** Sahne / projeksiyon: sira, havuz, kura geri sayimi, kura animasyonu, canli zincir akisi. */
export function Stage() {
  const cfg = useConfig();
  const head = useHead();
  const profiles = useProfiles();
  const { list, ready } = useEvents();
  const wanted = new URLSearchParams(location.hash.split('?')[1] || '').get('e');
  const ev = pickEvent(list, wanted);
  const [feed, setFeed] = useState<FeedItem[]>([]);
  const [blocked, setBlocked] = useState(0);
  const [drawing, setDrawing] = useState(false);
  const [draw, setDraw] = useState<{ cands: string[]; winner: string; started: number } | null>(null);
  const [swap, setSwap] = useState<{ seller: string; buyer: string; instant: boolean } | null>(null);
  const lastQueue = useRef<string[]>([]);
  const n = useRef(0);
  if (ev) lastQueue.current = ev.queue.length ? ev.queue : lastQueue.current;

  const who = (a?: string) => {
    const p: Profile | undefined = profiles[lc(a)];
    return p ? `${ICONS[p.icon]} ${p.nick}` : short(a || '0x0000000000');
  };

  const push = (icon: string, text: string, tone = '', tx?: string, block?: number) =>
    setFeed((f) => [{ id: ++n.current, icon, text, tone, tx, block }, ...f].slice(0, 14));

  useStream((m: StreamMsg) => {
    if (m.type === 'rejected') {
      if (m.error === 'TransferDisabled') {
        setBlocked((b) => b + 1);
        push('⛔', `${who(m.from)} bileti elden satmaya çalıştı: TransferDisabled`, 'bad');
      } else if (m.fn === 'redeem') {
        push('⛔', `${who(m.from)} kapıda geri çevrildi: ${m.error}`, 'bad');
      }
      return;
    }
    if (m.type !== 'log') return;
    if (ev && m.args.eventId !== undefined && m.args.eventId !== ev.id) return;
    const a = m.args;
    switch (m.name) {
      case 'Registered': push('👋', `${who(a.user)} katıldı`, 'dim', m.tx, m.block); break;
      case 'Bought': push('🎟️', `${who(a.buyer)} bilet aldı · ${tl(a.price)}`, '', m.tx, m.block); break;
      case 'Invited': push('✉️', `${who(a.to)} davetiye aldı (kota)`, '', m.tx, m.block); break;
      case 'QueueJoined': push('⏳', `${who(a.user)} sıraya girdi · ${a.queueLength}. sırada`, 'dim', m.tx, m.block); break;
      case 'QueueLeft': push('↩️', `${who(a.user)} sıradan çıktı, parası döndü`, 'dim', m.tx, m.block); break;
      case 'Returned': push('🔁', `${who(a.seller)} biletini bıraktı`, '', m.tx, m.block); break;
      case 'DrawScheduled': push('🎲', `Kura blok ${a.drawBlock}'de çekilecek`, 'accent', m.tx, m.block); break;
      case 'Drawn':
        setDraw({ cands: lastQueue.current.length ? lastQueue.current : [a.winner], winner: a.winner, started: Date.now() });
        push('🎉', `Kurayı ${who(a.winner)} kazandı · ${a.candidates} aday`, 'accent', m.tx, m.block);
        break;
      case 'Swapped':
        if (a.instant) setSwap({ seller: a.seller, buyer: a.buyer, instant: true });
        push('⇄', `${who(a.seller)} → ${who(a.buyer)} · bilet ve ${tl(a.price)} tek işlemde${a.instant ? ' · sıranın başına' : ''}`, 'good', m.tx, m.block);
        break;
      case 'DoorsOpened': push('🚪', 'Kapılar açıldı, satış kapandı', 'accent', m.tx, m.block); break;
      case 'Redeemed': push('✅', `${who(a.holder)} içeri girdi`, 'good', m.tx, m.block); break;
      case 'EventCancelled': push('🛑', 'Etkinlik iptal edildi, herkes parasını geri alabilir', 'bad', m.tx, m.block); break;
      case 'Withdrawn': push('💰', `Organizatör ${tl(a.amount)} çekti`, '', m.tx, m.block); break;
    }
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
                <div key={i} className={`seat ${t ? (t.used ? 'in' : t.returned ? 'ret' : 'sold') : ''} ${i >= ev.capacity - ev.quota && !t ? 'quota' : ''}`}>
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
          <h3>Bırakılan biletler <small>{ev.poolCount}</small></h3>
          <div className="pool">
            {ev.tickets.filter((t) => t.returned).map((t) => <span key={t.id} className="pool-t">#{t.id} {who(t.owner)}</span>)}
            {!ev.poolCount && <span className="empty">—</span>}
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
            {feed.map((f) => (
              <li key={f.id} className={f.tone}>
                <span className="fi">{f.icon}</span>
                <span className="ft">{f.text}</span>
                {f.tx && cfg.explorer ? <a href={`${cfg.explorer}/tx/${f.tx}`} target="_blank" rel="noreferrer">#{f.block}</a> : f.block ? <small>#{f.block}</small> : null}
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
