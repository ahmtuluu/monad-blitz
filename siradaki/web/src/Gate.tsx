import { useEffect, useRef, useState } from 'react';
import QRCode from 'qrcode';
import { encodeAbiParameters, keccak256, type Hex } from 'viem';
import { api, useWallet, useConfig, useEvents, useHead, useProfiles, useStream, pickEvent, ICONS, lc, short } from './lib';

/** Kapi cihazi: islem gondermez; 5 sn'de bir imzali QR uretir. Telefon okutup redeem eder. */
export function Gate() {
  const acc = useWallet('gate');
  const cfg = useConfig();
  const head = useHead();
  const profiles = useProfiles();
  const { list, ready } = useEvents();
  const wanted = new URLSearchParams(location.hash.split('?')[1] || '').get('e');
  const ev = pickEvent(list, wanted);
  const [authorized, setAuthorized] = useState<boolean | null>(null);
  const [qr, setQr] = useState('');
  const [signedAt, setSignedAt] = useState(0);
  const [entries, setEntries] = useState<{ holder: string; tokenId: string; at: number; mine: boolean }[]>([]);
  const [flash, setFlash] = useState<{ holder: string } | null>(null);
  const headRef = useRef(head);
  headRef.current = head;
  const headAt = useRef(Date.now()); // blogun en son ilerledigi an
  useEffect(() => { headAt.current = Date.now(); }, [head]);
  const stalled = () => Date.now() - headAt.current > 10_000;

  useEffect(() => {
    if (!ev) return;
    const check = () => api(`/api/gate?event=${ev.id}&address=${acc.address}`).then((r) => setAuthorized(r.ok)).catch(() => {});
    check();
    const t = setInterval(check, 4000);
    return () => clearInterval(t);
  }, [ev?.id, acc.address]);

  useEffect(() => {
    if (!ev || !cfg) return;
    let alive = true;
    const sign = async () => {
      const b = Math.max(1, headRef.current - 1);
      if (!headRef.current || stalled()) return;
      const digest = keccak256(encodeAbiParameters(
        [{ type: 'address' }, { type: 'uint256' }, { type: 'uint256' }, { type: 'uint64' }],
        [cfg.siradaki as Hex, BigInt(cfg.chainId), BigInt(ev.id), BigInt(b)],
      ));
      const sig = await acc.signMessage({ message: { raw: digest } });
      const url = await QRCode.toDataURL(`SRD|${ev.id}|${b}|${sig}`, { margin: 1, width: 560, errorCorrectionLevel: 'L' });
      if (alive) { setQr(url); setSignedAt(Date.now()); }
    };
    sign();
    const t = setInterval(sign, 5000);
    return () => { alive = false; clearInterval(t); };
  }, [ev?.id, cfg, acc]);

  useStream((m) => {
    if (m.type === 'log' && m.name === 'Redeemed' && ev && m.args.eventId === ev.id) {
      const mine = lc(m.args.gate) === lc(acc.address);
      setEntries((x) => [{ holder: m.args.holder, tokenId: m.args.tokenId, at: Date.now(), mine }, ...x].slice(0, 30));
      if (mine) {
        setFlash({ holder: m.args.holder });
        setTimeout(() => setFlash(null), 2500);
      }
    }
  });

  const [, tick] = useState(0);
  useEffect(() => { const t = setInterval(() => tick((x) => x + 1), 250); return () => clearInterval(t); }, []);
  const age = signedAt ? Math.min(5, (Date.now() - signedAt) / 1000) : 0;

  if (!ev) return <div className="gate center"><p>{ready ? 'Etkinlik bekleniyor…' : 'Yükleniyor…'}</p></div>;
  const inside = ev.tickets.filter((t) => t.used).length;
  const fp = flash && profiles[lc(flash.holder)];

  return (
    <div className="gate">
      <header>
        <h1>{ev.name} · KAPI</h1>
        <span>{inside} / {ev.tickets.length} içeride</span>
      </header>
      {authorized === false && (
        <div className="card warn">
          Bu cihaz henüz kapı değil. Organizatör ekranında <b>Kapı ekle</b> alanına şu adresi girin:
          <code>{acc.address}</code>
        </div>
      )}
      {ev.status !== 'Open' && <div className="card warn">Kapılar henüz açılmadı: kod okutulursa geri çevrilir.</div>}
      {stalled() && <div className="card warn">Bağlantı koptu: zincir 10 saniyedir ilerlemiyor. Gösterilen kod eskimiş olabilir, interneti kontrol edin.</div>}
      <div className="gate-main">
        <div className="qr-wrap">
          {qr && <img src={qr} alt="kapı kodu" style={stalled() ? { opacity: 0.1 } : undefined} />}
          <div className="qr-timer"><div style={{ width: `${(1 - age / 5) * 100}%` }} /></div>
          <small>Kod 5 sn'de bir yenilenir · 60 blok (~18 sn) geçerli · blok {head}</small>
        </div>
        <ul className="entries">
          {entries.map((e, i) => {
            const p = profiles[lc(e.holder)];
            return (
              <li key={i} className={e.mine ? '' : 'other'}>
                <span className="avatar">{p ? ICONS[p.icon] : '🎟️'}</span>
                <b>{p?.nick || short(e.holder)}</b>
                <small>#{e.tokenId} · {new Date(e.at).toLocaleTimeString('tr-TR')}</small>
              </li>
            );
          })}
        </ul>
      </div>
      {flash && (
        <div className="gate-flash">
          <span className="huge">{fp ? ICONS[fp.icon] : '✓'}</span>
          <b>{fp?.nick || short(flash.holder)}</b>
          <small>Hoş geldin</small>
        </div>
      )}
      <footer className="foot">Kapı cihazı {short(acc.address)} · işlem göndermez, yalnızca imzalar</footer>
    </div>
  );
}
