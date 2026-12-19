import { useCallback, useEffect, useState } from 'react';
import {
  api, register, sendTx, useWallet, useConfig, useEvents, useHead, useProfiles, useStream, pickEvent, explain, tl, lc, short,
  ICONS, STATUS_TR, txLink, parseGateCode, drawOverdue, ticketOf, queuePosOf, splitEvents, type Config, type TxResult, type EventState,
} from './lib';
import { Scanner } from './Scanner';

interface Me { address: string; mon: string; lowMon: boolean; money: string; registered: boolean; profile: { nick: string; icon: number } | null }

export function Phone() {
  const acc = useWallet('phone');
  const cfg = useConfig();
  const head = useHead();
  const profiles = useProfiles();
  const { list, ready, reload } = useEvents();
  const [me, setMe] = useState<Me | null>(null);
  const [busy, setBusy] = useState('');
  const [toast, setToast] = useState<{ ok: boolean; text: string; link?: string } | null>(null);
  const [scan, setScan] = useState(false);
  const [entered, setEntered] = useState<number | null>(null);
  const wanted = new URLSearchParams(location.hash.split('?')[1] || '').get('e');
  const [sel, setSel] = useState<string | null>(null);
  const ev = pickEvent(list, sel || wanted, acc.address);

  const loadMe = useCallback(() => api<Me>(`/api/me?address=${acc.address}`).then(setMe).catch(() => {}), [acc.address]);
  useEffect(() => { loadMe(); }, [loadMe]);
  useEffect(() => { if (me) return; const t = setInterval(loadMe, 3000); return () => clearInterval(t); }, [me, loadMe]);
  useStream((m) => {
    if (m.type === 'log' && JSON.stringify(m.args).toLowerCase().includes(lc(acc.address).slice(2))) loadMe();
  });

  const run = async (label: string, fn: string, args: unknown[], okText: string | ((events: string[]) => string)) => {
    setBusy(label);
    setToast(null);
    try {
      const r: TxResult = await sendTx(acc, fn, args);
      if (r.ok) setToast({ ok: true, text: `${typeof okText === 'string' ? okText : okText(r.events || [])} · ${r.ms} ms`, link: txLink(cfg, r.hash) });
      else setToast({ ok: false, text: explain(r.error || '') });
      reload();
      loadMe();
      return r;
    } catch (e: any) {
      setToast({ ok: false, text: explain(e.message || String(e)) });
    } finally {
      setBusy('');
    }
  };

  if (!me || !cfg) return <div className="phone center"><div className="spinner" /></div>;
  if (!me.registered || !me.profile) return <Register acc={acc} cfg={cfg} onDone={loadMe} />;

  const my = lc(acc.address);
  const ticket = ev ? ticketOf(ev, my) : undefined;
  const queuePos = ev ? queuePosOf(ev, my) : -1;
  const { mine, others } = splitEvents(list, my);
  const publicLeft = ev ? ev.capacity - ev.quota - ev.publicMinted : 0;
  const blocksLeft = ev && ev.drawBlock ? Math.max(0, ev.drawBlock - head) : 0;
  const crowded = ev ? ev.queue.length >= 3 && ev.poolCount === 0 : false;

  const onCode = async (text: string) => {
    setScan(false);
    const code = parseGateCode(text);
    if (!code) { setToast({ ok: false, text: 'Kod okunamadı. Tekrar dene.' }); return; }
    if (!ticket || code.eventId !== ev?.id) { setToast({ ok: false, text: 'Bu kod başka bir etkinliğin.' }); return; }
    const r = await run('redeem', 'redeem', [BigInt(ticket.id), code.block, code.sig], 'Kapıdan geçtin');
    if (r?.ok) setEntered(Date.now());
  };

  return (
    <div className="phone">
      <header className="me">
        <span className="avatar">{ICONS[me.profile.icon]}</span>
        <div>
          <b>{me.profile.nick}</b>
          <small>{short(acc.address)}</small>
        </div>
        <div className="wallet">{tl(me.money)}<small>test parası</small></div>
      </header>

      {me.lowMon && (
        <div className="card warn">
          {BigInt(me.mon) > 0n ? 'MON azaldı, birkaç işlem sonra bitebilir.' : 'MON bitti, işlem yapamazsın.'} Ekipten iste, adresin:
          <code>{acc.address}</code>
        </div>
      )}

      {!ev && <div className="card"><p>{ready ? 'Henüz etkinlik yok. Organizatör açınca burada görünecek.' : 'Yükleniyor…'}</p></div>}

      {ev && (
        <section className="card event">
          <div className="event-head">
            <h2>{ev.name}</h2>
            <span className={`pill s-${ev.status}`}>{STATUS_TR[ev.status]}</span>
          </div>
          <div className="stats">
            <div><b>{tl(ev.price)}</b><small>sabit fiyat</small></div>
            <div><b>{Math.max(0, publicLeft)}</b><small>kalan bilet</small></div>
            <div><b>{ev.queue.length}</b><small>sırada</small></div>
            <div><b>{ev.poolCount}</b><small>bırakılan</small></div>
          </div>
          {ev.drawBlock > 0 && (
            <div className="countdown">
              <div className="bar" style={{ width: `${100 - (blocksLeft / cfg.drawWindow) * 100}%` }} />
              <span>🎲 Kura {blocksLeft > 0 ? `${blocksLeft} blok sonra (~${Math.ceil((blocksLeft * cfg.blockMs) / 1000)} sn)` : 'çekiliyor…'}</span>
            </div>
          )}
          {drawOverdue(ev, head) && (
            <button className="btn" disabled={!!busy} onClick={() => run('draw', 'draw', [BigInt(ev.id)], (e) => (e.includes('DrawRescheduled') ? 'Kuranın süresi geçmiş, 100 blok sonraya yeniden kuruldu' : 'Kura çekildi'))}>
              {busy === 'draw' ? 'Çekiliyor…' : '🎲 Kurayı çek'}
            </button>
          )}
        </section>
      )}

      {ev && ticket && (
        <TicketCard
          ev={ev} ticket={ticket} head={head} profile={me.profile} entered={entered || (ticket.used ? 1 : null)}
        />
      )}

      {ev && (
        <section className="actions">
          {ev.status === 'Sale' && !ticket && queuePos < 0 && publicLeft > 0 && (
            <button className="btn primary" disabled={!!busy} onClick={() => run('buy', 'buy', [BigInt(ev.id)], 'Bilet senin')}>
              {busy === 'buy' ? 'Alınıyor…' : `Bilet al · ${tl(ev.price)}`}
            </button>
          )}
          {(ev.status === 'Sale') && !ticket && queuePos < 0 && publicLeft <= 0 && (
            <button className="btn primary" disabled={!!busy} onClick={() => run('join', 'joinQueue', [BigInt(ev.id)], 'Sıradasın, paran kilitlendi')}>
              {busy === 'join' ? 'Giriliyor…' : `Sıraya gir · ${tl(ev.price)} kilitlenir`}
            </button>
          )}
          {queuePos >= 0 && (
            <>
              <div className="queue-pos">
                <b>{queuePos + 1}.</b> sıradasın
                <small>{ev.poolCount > 0 ? 'Bırakılan bilet için kuradasın' : ev.queue.length >= 3 ? 'Biri bırakırsa baştaki alır' : 'Biri bırakırsa kura çekilir'}</small>
              </div>
              <button className="btn ghost" disabled={!!busy} onClick={() => run('leave', 'leaveQueue', [BigInt(ev.id)], (e) => (e.includes('QueueLeft') ? 'Sıradan çıktın, paran döndü' : '🎉 Çıkarken kurayı kazandın, bilet senin'))}>
                Sıradan çık
              </button>
            </>
          )}
          {ticket && !ticket.invite && !ticket.used && !ticket.returned && ev.status === 'Sale' && (
            <button className="btn" disabled={!!busy} onClick={() => run('return', 'returnTicket', [BigInt(ticket.id)], (e) => (e.includes('Returned') ? 'Bilet havuzda' : 'Bilet sıradakine geçti, paran geldi'))}>
              Bileti bırak · {crowded ? 'sıradaki hemen alır' : 'kura ile satılır'}
            </button>
          )}
          {ticket && ticket.returned && ev.status === 'Sale' && (
            <button className="btn ghost" disabled={!!busy || ev.queue.length > 0} onClick={() => run('cancel', 'cancelReturn', [BigInt(ticket.id)], 'Bilet yine senin')}>
              {ev.queue.length > 0 ? 'Alıcı var, kura bekleniyor' : 'Bırakmaktan vazgeç'}
            </button>
          )}
          {ticket && !ticket.used && <FriendSend busy={!!busy} onSend={(to) => run('friend', 'transferFrom', [acc.address, to, BigInt(ticket.id)], 'Gönderildi')} />}
          {ticket && !ticket.used && ev.status === 'Open' && (
            <button className="btn primary big" onClick={() => setScan(true)}>📷 Kapıdaki kodu okut</button>
          )}
          {ev.status === 'Cancelled' && ticket && !ticket.invite && !ticket.refunded && (
            <button className="btn primary" disabled={!!busy} onClick={() => run('refund', 'claimRefund', [BigInt(ticket.id)], 'Paran iade edildi')}>Paramı geri al</button>
          )}
        </section>
      )}

      {[...mine, ...others].some((e) => e.id !== ev?.id) && [{ title: 'Biletlerim ve sıralarım', items: mine }, { title: 'Satıştaki etkinlikler', items: others }].map(({ title, items }) => items.length > 0 && (
        <section key={title} className="card my-events">
          <h3>{title}</h3>
          {items.map((e) => (
            <button key={e.id} className={`my-event ${e.id === ev?.id ? 'on' : ''}`} disabled={!!busy} onClick={() => setSel(e.id)}>
              <b>{e.name}</b>
              <small>{involvement(e, my)} · {STATUS_TR[e.status]}</small>
            </button>
          ))}
        </section>
      ))}

      {toast && (
        <div className={`toast ${toast.ok ? 'ok' : 'bad'}`} onClick={() => setToast(null)}>
          {toast.ok ? '✓ ' : '✕ '}{toast.text}
          {toast.link && <a href={toast.link} target="_blank" rel="noreferrer"> işlemi gör ↗</a>}
        </div>
      )}
      {scan && <Scanner onCode={onCode} onClose={() => setScan(false)} />}
      <footer className="foot">
        Kişisel veri zincire yazılmaz · Para test parasıdır · {Object.keys(profiles).length} kişi kayıtlı
      </footer>
    </div>
  );
}

function involvement(e: EventState, my: string) {
  const t = ticketOf(e, my);
  const pos = queuePosOf(e, my);
  if (pos >= 0) return `${pos + 1}. sıradasın`;
  if (!t) return 'Biletin yok';
  if (e.status === 'Cancelled') return t.invite ? 'Davetiye' : t.refunded ? 'İade alındı' : 'İadeni al';
  return t.used ? 'İçeridesin' : t.returned && e.status === 'Sale' ? `Bilet #${t.id} havuzda` : `Bilet #${t.id}`;
}

function TicketCard({ ev, ticket, head, profile, entered }: {
  ev: EventState; ticket: { id: string; invite: boolean; used: boolean; returned: boolean; refunded: boolean }; head: number;
  profile: { nick: string; icon: number }; entered: number | null;
}) {
  const [now, setNow] = useState(Date.now());
  const inPool = ticket.returned && ev.status === 'Sale'; // kapilar acilinca havuz kapanir, sahibi girebilir
  useEffect(() => { const t = setInterval(() => setNow(Date.now()), 100); return () => clearInterval(t); }, []);
  return (
    <section className={`ticket ${ticket.used || entered ? 'used' : ''} ${inPool || ev.status === 'Cancelled' ? 'returned' : ''}`}>
      <div className="ticket-shine" />
      <div className="ticket-top">
        <span>{ticket.invite ? 'DAVETİYE' : 'BİLET'} #{ticket.id}</span>
        <span>{ev.name}</span>
      </div>
      <div className="ticket-who">
        <span className="big-icon">{ICONS[profile.icon]}</span>
        <b>{profile.nick}</b>
      </div>
      <div className="ticket-live">
        {ticket.used || entered ? '✓ İÇERİDE' : inPool ? 'HAVUZDA · satılmayı bekliyor' : ev.status === 'Cancelled' ? (ticket.refunded ? 'İPTAL · paran iade edildi' : 'ETKİNLİK İPTAL') : ticket.returned && ev.status === 'Open' ? 'SATILMADI · kapıdan girebilirsin' : (
          <>blok {head.toLocaleString('tr-TR')} · {new Date(now).toLocaleTimeString('tr-TR')}.{String(now % 1000).padStart(3, '0').slice(0, 1)}</>
        )}
      </div>
    </section>
  );
}

function FriendSend({ busy, onSend }: { busy: boolean; onSend: (to: string) => void }) {
  const [open, setOpen] = useState(false);
  const [to, setTo] = useState('0x000000000000000000000000000000000000dEaD');
  if (!open) return <button className="btn ghost small" onClick={() => setOpen(true)}>Arkadaşıma gönder</button>;
  return (
    <div className="friend">
      <input value={to} onChange={(e) => setTo(e.target.value)} placeholder="0x… arkadaşının adresi" />
      <button className="btn small" disabled={busy} onClick={() => onSend(to)}>Gönder</button>
    </div>
  );
}

function Register({ acc, cfg, onDone }: { acc: ReturnType<typeof useWallet>; cfg: Config; onDone: () => void }) {
  const [nick, setNick] = useState('');
  const [icon, setIcon] = useState(() => Math.floor(Math.random() * ICONS.length));
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');
  const submit = async () => {
    setBusy(true);
    setErr('');
    try {
      await register(acc, cfg, { nick, icon, code });
      onDone();
    } catch (e: any) {
      setErr(explain(e.message));
    } finally {
      setBusy(false);
    }
  };
  return (
    <div className="phone register">
      <h1>Sıradaki</h1>
      <p className="tag">Satıcı alıcıyı seçemez.<br />Fiyatı değiştiremez.</p>
      <label>Takma adın</label>
      <input value={nick} maxLength={20} onChange={(e) => setNick(e.target.value)} placeholder="ör. Kayserili Rocker" />
      <label>Simgen (kapıda bununla tanınacaksın)</label>
      <div className="icons">
        {ICONS.map((ic, i) => (
          <button key={i} className={i === icon ? 'on' : ''} onClick={() => setIcon(i)}>{ic}</button>
        ))}
      </div>
      {cfg.registerCodeRequired && (<><label>Kayıt kodu</label><input value={code} onChange={(e) => setCode(e.target.value)} /></>)}
      <button className="btn primary" disabled={busy || nick.trim().length < 2} onClick={submit}>
        {busy ? 'Cüzdanın hazırlanıyor…' : 'Katıl'}
      </button>
      {err && <p className="err">{err}</p>}
      <p className="fine">Adın ve simgen yalnızca bu sunucuda tutulur, zincire yazılmaz. Cüzdanın bu tarayıcıda oluşur; test MON ve test parası otomatik gelir.</p>
    </div>
  );
}
