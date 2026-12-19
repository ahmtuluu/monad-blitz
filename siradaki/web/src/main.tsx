import { StrictMode, useEffect, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { Phone } from './Phone';
import { Gate } from './Gate';
import { Stage } from './Stage';
import { Organizer } from './Organizer';
import './style.css';

function route() {
  return location.hash.replace(/^#\/?/, '').split('?')[0];
}

function App() {
  const [r, setR] = useState(route());
  useEffect(() => {
    const f = () => setR(route());
    addEventListener('hashchange', f);
    return () => removeEventListener('hashchange', f);
  }, []);
  document.body.dataset.route = r || 'telefon';
  if (r === 'kapi') return <Gate />;
  if (r === 'sahne') return <Stage />;
  if (r === 'organizator') return <Organizer />;
  return <Phone />;
}

createRoot(document.getElementById('root')!).render(<StrictMode><App /></StrictMode>);
