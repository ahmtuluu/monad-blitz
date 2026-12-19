import { useEffect, useRef, useState } from 'react';
import jsQR from 'jsqr';

/** Site icinde kamera ile QR okuyucu (uygulama indirmeden). */
export function Scanner({ onCode, onClose }: { onCode: (text: string) => void; onClose: () => void }) {
  const video = useRef<HTMLVideoElement>(null);
  const [err, setErr] = useState('');
  useEffect(() => {
    let stream: MediaStream | null = null;
    let raf = 0;
    let done = false;
    const canvas = document.createElement('canvas');
    const ctx = canvas.getContext('2d', { willReadFrequently: true })!;
    (async () => {
      try {
        stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' }, audio: false });
        const v = video.current!;
        v.srcObject = stream;
        await v.play();
        const tick = () => {
          if (done) return;
          if (v.readyState === v.HAVE_ENOUGH_DATA) {
            const w = 480;
            const h = Math.round((v.videoHeight / v.videoWidth) * w) || 360;
            canvas.width = w;
            canvas.height = h;
            ctx.drawImage(v, 0, 0, w, h);
            const code = jsQR(ctx.getImageData(0, 0, w, h).data, w, h, { inversionAttempts: 'dontInvert' });
            if (code?.data?.startsWith('SRD|')) {
              done = true;
              onCode(code.data);
              return;
            }
          }
          raf = requestAnimationFrame(tick);
        };
        tick();
      } catch (e: any) {
        setErr(location.protocol !== 'https:' && location.hostname !== 'localhost'
          ? 'Kamera için site HTTPS üzerinden açılmalı.'
          : 'Kameraya erişilemedi: ' + (e?.message || e));
      }
    })();
    return () => {
      done = true;
      cancelAnimationFrame(raf);
      stream?.getTracks().forEach((t) => t.stop());
    };
  }, [onCode]);
  return (
    <div className="scanner">
      <video ref={video} playsInline muted />
      <div className="scanner-frame" />
      <p className="scanner-hint">{err || 'Kapıdaki ekranda dönen kodu çerçeveye al'}</p>
      <button className="btn ghost" onClick={onClose}>Kapat</button>
    </div>
  );
}
