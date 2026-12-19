// .env icinde DEPLOYER_KEY ve SERVER_KEY yoksa uretir. Anahtarlari EKRANA YAZMAZ, yalnizca adresleri yazar.
import { existsSync, readFileSync, appendFileSync, copyFileSync } from 'node:fs';
import { generatePrivateKey, privateKeyToAccount } from 'viem/accounts';

const ENV = new URL('../.env', import.meta.url);
if (!existsSync(ENV)) copyFileSync(new URL('../.env.example', import.meta.url), ENV);
const text = readFileSync(ENV, 'utf8');
const has = (k) => new RegExp(`^${k}=0x[0-9a-fA-F]{64}\\s*$`, 'm').test(text);

const lines = [];
for (const k of ['DEPLOYER_KEY', 'SERVER_KEY']) {
  if (!has(k)) lines.push(`${k}=${generatePrivateKey()}`);
}
if (lines.length) appendFileSync(ENV, '\n' + lines.join('\n') + '\n');

const now = readFileSync(ENV, 'utf8');
const get = (k) => now.match(new RegExp(`^${k}=(0x[0-9a-fA-F]{64})`, 'm'))?.[1];
const dep = privateKeyToAccount(get('DEPLOYER_KEY'));
const srv = privateKeyToAccount(get('SERVER_KEY'));
console.log(lines.length ? `${lines.length} yeni anahtar .env dosyasina yazildi.` : 'Anahtarlar zaten var.');
console.log('\nDeployer adresi :', dep.address, ' <- faucet ile MON yukleyin (https://faucet.monad.xyz)');
console.log('Sunucu adresi   :', srv.address, ' <- deploy betigi buna MON gonderir');
console.log('\n.env dosyasini ASLA commit etmeyin.');
