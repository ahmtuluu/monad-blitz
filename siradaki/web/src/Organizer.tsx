import { useCallback, useEffect, useState } from 'react';
import { api, register, sendTx, useWallet, useConfig, useEvents, explain, tl, short, STATUS_TR, txLink, type EventState } from './lib';

export function Organizer() {
  const acc = useWallet('organizer');
  const cfg = useConfig();
  const { list, reload } = useEvents();
  const [approved, setApproved] = useState<boolean | null>(null);
  const [me, setMe] = useState<{ registered: boolean; mon: string } | null>(null);
  const [code, setCode] = useState('');
  const [regErr, setRegErr] = useState('');
  const [regBusy, setRegBusy] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string; link?: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const [sel, setSel] = useState<string | null>(null);

  const check = useCallback(() => {
    api(`/api/organizer?address=${acc.address}`).then((r) => setApproved(r.ok)).catch(() => {});
    return api(`/api/me?address=${acc.address}`).then(setMe).catch(() => {});
  }, [acc.address]);
  useEffect(() => {
    check();
    const t = setInterval(check, 5000);
    return () => clearInterval(t);
  }, [check]);

  const getMon = async () => {
    setRegBusy(true);
    setRegErr('');
    try {
      await register(acc, cfg!, { nick: 'Organizatör', icon: 40, code });
      await check();
    } catch (e: any) {
      setRegErr(explain(e.message));
    } finally {
      setRegBusy(false);
    }
  };

  const run = async (fn: string, args: unknown[], ok: string) => {
    setBusy(true);
    setMsg(null);
    try {
      const r = await sendTx(acc, fn, args);
      setMsg(r.ok ? { ok: true, text: `${ok} · ${r.ms} ms`, link: txLink(cfg, r.hash) } : { ok: false, text: explain(r.error || '') });
      reload();
    } catch (e: any) {
      setMsg({ ok: false, text: explain(e.message) });
    } finally {
      setBusy(false);
    }
  };

  const mine = list.filter((e) => e.organizer.toLowerCase() === acc.address.toLowerCase());
  const ev = mine.find((e) => e.id === sel) || mine[mine.length - 1];

  return (
    <div className="org">
      <h1>Organizatör</h1>
      <div className="card">
        <div>Cüzdan: <code>{acc.address}</code></div>
        <div>Durum: {approved ? '✓ onaylı organizatör' : approved === false ? '✕ onaylı değil' : '…'} · {!me ? '…' : BigInt(me.mon) > 0n ? `${(Number(me.mon) / 1e18).toFixed(3)} MON` : 'MON yok'}</div>
        {approved === false && (
          <p className="fine">Onay için sunucuda: <code>npm run approve-organizer -- {acc.address}</code></p>
        )}
        {me?.registered === false && cfg && (
          <div className="row">
            {cfg.registerCodeRequired && <input value={code} onChange={(e) => setCode(e.target.value)} placeholder="Kayıt kodu" />}
            <button className="btn small" disabled={regBusy || (cfg.registerCodeRequired && !code.trim())} onClick={getMon}>
              {regBusy ? 'Kaydediliyor…' : 'Gas için MON al (kayıt masası)'}
            </button>
          </div>
        )}
        {regErr && <p className="err">{regErr}</p>}
        {me?.registered && BigInt(me.mon) === 0n && <p className="fine">Kayıtlısın ama MON'un yok. Yukarıdaki adrese elle MON gönderilmeli.</p>}
      </div>

      <CreateEvent busy={busy || !approved} onCreate={(a) => run('createEvent', a, 'Etkinlik açıldı')} />

      {mine.length > 0 && (
        <div className="card">
          <div className="row">
            <label>Etkinlik</label>
            <select value={ev?.id} onChange={(e) => setSel(e.target.value)}>
              {mine.map((e) => <option key={e.id} value={e.id}>#{e.id} {e.name}</option>)}
            </select>
          </div>
          {ev && <Controls ev={ev} busy={busy} run={run} />}
        </div>
      )}

      {msg && (
        <div className={`toast ${msg.ok ? 'ok' : 'bad'}`} onClick={() => setMsg(null)}>
          {msg.text} {msg.link && <a href={msg.link} target="_blank" rel="noreferrer">işlemi gör ↗</a>}
        </div>
      )}
      <p className="fine">Ekranlar: telefon <code>/</code> · kapı <code>/#/kapi</code> · sahne <code>/#/sahne</code></p>
    </div>
  );
}

function CreateEvent({ busy, onCreate }: { busy: boolean; onCreate: (args: unknown[]) => void }) {
  const [name, setName] = useState('Monad Blitz Kayseri Konseri');
  const [capacity, setCapacity] = useState(6);
  const [quota, setQuota] = useState(1);
  const [price, setPrice] = useState(1500);
  const [hours, setHours] = useState(24);
  return (
    <div className="card">
      <h3>Yeni etkinlik</h3>
      <div className="grid2">
        <label>Ad<input value={name} onChange={(e) => setName(e.target.value)} /></label>
        <label>Kapasite<input type="number" min={1} value={capacity} onChange={(e) => setCapacity(+e.target.value)} /></label>
        <label>Davetiye kotası (sabit)<input type="number" min={0} value={quota} onChange={(e) => setQuota(+e.target.value)} /></label>
        <label>Fiyat ₺ (sabit)<input type="number" min={1} value={price} onChange={(e) => setPrice(+e.target.value)} /></label>
        <label>Kapılar en geç (saat)<input type="number" min={1} value={hours} onChange={(e) => setHours(+e.target.value)} /></label>
      </div>
      <button className="btn primary" disabled={busy} onClick={() => onCreate([
        name, capacity, quota, BigInt(Math.round(price * 100)), BigInt(Math.floor(Date.now() / 1000) + hours * 3600),
      ])}>Etkinliği aç</button>
      <p className="fine">Fiyat ve kota sonradan değiştirilemez. Kapılar zamanında açılmazsa herkes iptal edip parasını geri alabilir.</p>
    </div>
  );
}

function Controls({ ev, busy, run }: { ev: EventState; busy: boolean; run: (fn: string, args: unknown[], ok: string) => void }) {
  const [invitee, setInvitee] = useState('');
  const [gate, setGate] = useState('');
  const id = BigInt(ev.id);
  return (
    <>
      <div className="stats">
        <div><b>{STATUS_TR[ev.status]}</b><small>durum</small></div>
        <div><b>{ev.publicMinted}/{ev.capacity - ev.quota}</b><small>satılan</small></div>
        <div><b>{ev.inviteMinted}/{ev.quota}</b><small>davetiye</small></div>
        <div><b>{tl(ev.revenue)}</b><small>gelir{ev.withdrawn ? ' (çekildi)' : ''}</small></div>
      </div>
      <div className="row">
        <input value={invitee} onChange={(e) => setInvitee(e.target.value)} placeholder="0x… davetli adresi" />
        <button className="btn small" disabled={busy} onClick={() => run('invite', [id, invitee], 'Davetiye gönderildi')}>Davetiye</button>
      </div>
      <div className="row">
        <input value={gate} onChange={(e) => setGate(e.target.value)} placeholder="0x… kapı cihazı adresi" />
        <button className="btn small" disabled={busy} onClick={() => run('setGate', [id, gate, true], 'Kapı eklendi')}>Kapı ekle</button>
      </div>
      <div className="row wrap">
        <button className="btn" disabled={busy || ev.status !== 'Sale'} onClick={() => run('openDoors', [id], 'Kapılar açıldı')}>Kapıları aç</button>
        <button className="btn" disabled={busy || ev.status !== 'Open'} onClick={() => run('endEvent', [id], 'Etkinlik bitti')}>Bitir</button>
        <button className="btn" disabled={busy || ev.withdrawn || !(ev.status === 'Open' || ev.status === 'Ended')} onClick={() => run('withdraw', [id], 'Gelir çekildi')}>Geliri çek</button>
        <button className="btn danger" disabled={busy || ev.status !== 'Sale'} onClick={() => confirm('Etkinlik iptal edilsin mi? Herkes parasını geri alır.') && run('cancelEvent', [id], 'İptal edildi')}>İptal et</button>
      </div>
      <p className="fine">Organizatör {short(ev.organizer)} · bilet aktarımı kontratta kapalı; satıcı alıcı seçemez.</p>
    </>
  );
}
