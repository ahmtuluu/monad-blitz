// contracts/out icindeki ABI'leri shared/abi.json'a yazar (sunucu ve on yuz bunu kullanir,
// boylece Docker/Railway'de forge gerekmez).
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';

const read = (name) => JSON.parse(readFileSync(new URL(`../contracts/out/${name}.sol/${name}.json`, import.meta.url)));
const out = {};
for (const name of ['Siradaki', 'KayitMasasi', 'TestTRY']) out[name] = read(name).abi;
mkdirSync(new URL('../shared/', import.meta.url), { recursive: true });
writeFileSync(new URL('../shared/abi.json', import.meta.url), JSON.stringify(out, null, 1));
console.log('shared/abi.json yazildi');

export function bytecode(name) {
  return read(name).bytecode.object;
}
