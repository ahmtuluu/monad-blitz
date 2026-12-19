// Uc kontrati deploy eder, rolleri baglar, MON dagitir ve deployment.json yazar.
// Monad Reserve Balance: 10 MON altindaki cuzdan birkac blokta bir MON gonderebilir.
// Bu yuzden her MON gonderiminden once 5 blok bekliyoruz.
import { writeFileSync } from 'node:fs';
import { createPublicClient, createWalletClient, custom, defineChain, parseEther, formatEther, encodeAbiParameters } from 'viem';
import { privateKeyToAccount } from 'viem/accounts';
import { createRpc } from '../server/chain.mjs';
import { bytecode } from './export-abi.mjs';
import abiAll from '../shared/abi.json' with { type: 'json' };

const env = process.env;
const RPC = (env.RPC_URL || '').trim();
if (!RPC || !env.DEPLOYER_KEY || !env.SERVER_KEY) {
  console.error('RPC_URL, DEPLOYER_KEY ve SERVER_KEY gerekli (.env). Once: npm run keys');
  process.exit(1);
}
const GAS_DROP = parseEther(env.GAS_DROP_MON || '0.15');
const MONEY_DROP = BigInt(Math.round(Number(env.MONEY_DROP_TRY || '10000') * 100)); // tTRY 2 ondalik
const POOL_MON = parseEther(env.POOL_MON || '6');
const SERVER_MON = parseEther(env.SERVER_MON || '3');

const rpc = createRpc([RPC], 10);
const chainId = Number(await rpc('eth_chainId'));
const chain = defineChain({ id: chainId, name: `chain-${chainId}`, nativeCurrency: { name: 'MON', symbol: 'MON', decimals: 18 }, rpcUrls: { default: { http: [RPC] } } });
const transport = custom({ request: ({ method, params }) => rpc(method, params) });
const pub = createPublicClient({ chain, transport, pollingInterval: 300 });
const deployer = privateKeyToAccount(env.DEPLOYER_KEY);
const server = privateKeyToAccount(env.SERVER_KEY);
const w = createWalletClient({ account: deployer, chain, transport });

const bal = await pub.getBalance({ address: deployer.address });
console.log(`Zincir ${chainId} | deployer ${deployer.address} | bakiye ${formatEther(bal)} MON`);
const need = POOL_MON + SERVER_MON + parseEther('1');
if (bal < need) {
  console.error(`Yetersiz MON: en az ~${formatEther(need)} MON gerekli (havuz ${formatEther(POOL_MON)} + sunucu ${formatEther(SERVER_MON)} + deploy ~1).`);
  console.error('POOL_MON / SERVER_MON degerlerini dusurebilir ya da faucet kullanabilirsiniz.');
  process.exit(1);
}

const startBlock = Number(await pub.getBlockNumber());
const wait = async (hash, label) => {
  const r = await pub.waitForTransactionReceipt({ hash });
  if (r.status !== 'success') throw new Error(`${label} basarisiz: ${hash}`);
  console.log(`  ✓ ${label}`);
  return r;
};
const deploy = async (name, args) => {
  const hash = await w.deployContract({ abi: abiAll[name], bytecode: bytecode(name), args });
  const r = await wait(hash, `${name} deploy`);
  return r.contractAddress;
};
const call = async (address, name, functionName, args) =>
  wait(await w.writeContract({ address, abi: abiAll[name], functionName, args }), `${name}.${functionName}`);
const waitBlocks = async (n) => {
  const target = (await pub.getBlockNumber()) + BigInt(n);
  while ((await pub.getBlockNumber()) < target) await new Promise((r) => setTimeout(r, 300));
};
const sendMon = async (to, value, label) => {
  await waitBlocks(5); // Reserve Balance
  await wait(await w.sendTransaction({ to, value }), `${label}: ${formatEther(value)} MON`);
};

console.log('\nKontratlar:');
const money = await deploy('TestTRY', [deployer.address]);
const masa = await deploy('KayitMasasi', [deployer.address, money, GAS_DROP, MONEY_DROP]);
const siradaki = await deploy('Siradaki', [deployer.address, money, masa]);

console.log('\nRoller:');
await call(money, 'TestTRY', 'setSiradaki', [siradaki]);
await call(money, 'TestTRY', 'setMinter', [masa, true]);
await call(masa, 'KayitMasasi', 'setOperator', [server.address, true]);
const organizers = [deployer.address, ...(env.ORGANIZER_ADDRESSES || '').split(',').map((s) => s.trim()).filter(Boolean)];
for (const o of organizers) await call(siradaki, 'Siradaki', 'setOrganizer', [o, true]);

console.log('\nMON:');
await sendMon(masa, POOL_MON, 'KayitMasasi havuzu');
await sendMon(server.address, SERVER_MON, 'Sunucu cuzdani');

const explorer = env.EXPLORER_URL || (chainId === 10143 ? 'https://testnet.monadvision.com' : '');
// deployment.json herkese acik depoya girer: RPC_URL icindeki ozel anahtar ASLA yazilmaz.
const isLocal = ['127.0.0.1', 'localhost'].includes(new URL(RPC).hostname);
const publicRpc = env.PUBLIC_RPC_URL || (isLocal ? RPC : chainId === 10143 ? 'https://testnet-rpc.monad.xyz' : '');
const out = { chainId, rpc: publicRpc, siradaki, masa, money, startBlock, explorer, deployedAt: new Date().toISOString() };
writeFileSync(new URL('../deployment.json', import.meta.url), JSON.stringify(out, null, 2) + '\n');
console.log('\ndeployment.json yazildi:', out);

// ------------------------------------------------------------------ dogrulama komutlari
const enc = (types, values) => encodeAbiParameters(types.map((t) => ({ type: t })), values);
const verifierUrl = env.VERIFIER_URL || '<docs.monad.xyz uzerindeki dogrulayici adresi>';
const verify = (addr, path, args) =>
  `forge verify-contract ${addr} ${path} --chain ${chainId} --verifier sourcify --verifier-url ${verifierUrl}` +
  (args ? ` --constructor-args ${args}` : '');
console.log('\nKaynak kod dogrulama (contracts klasorunde calistirin; dogrulayici adresini docs.monad.xyz uzerinden kontrol edin):');
console.log(verify(money, 'src/TestTRY.sol:TestTRY', enc(['address'], [deployer.address])));
console.log(verify(masa, 'src/KayitMasasi.sol:KayitMasasi', enc(['address', 'address', 'uint256', 'uint256'], [deployer.address, money, GAS_DROP, MONEY_DROP])));
console.log(verify(siradaki, 'src/Siradaki.sol:Siradaki', enc(['address', 'address', 'address'], [deployer.address, money, masa])));
