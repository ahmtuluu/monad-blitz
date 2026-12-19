// Kullanim: npm run approve-organizer -- 0xORGANIZATOR_ADRESI
// Organizator sayfasindaki cuzdan adresini etkinlik acabilir hale getirir (deployer anahtariyla).
import { readFileSync } from 'node:fs';
import { createPublicClient, createWalletClient, custom, defineChain, isAddress } from 'viem';
import { privateKeyToAccount } from 'viem/accounts';
import { createRpc } from '../server/chain.mjs';
import abiAll from '../shared/abi.json' with { type: 'json' };

const who = process.argv[2];
if (!isAddress(who || '')) {
  console.error('Kullanim: npm run approve-organizer -- 0xADRES');
  process.exit(1);
}
const dep = JSON.parse(readFileSync(new URL('../deployment.json', import.meta.url)));
const RPC = process.env.RPC_URL || dep.rpc;
const rpc = createRpc([RPC], 10);
const chain = defineChain({ id: dep.chainId, name: 'c', nativeCurrency: { name: 'MON', symbol: 'MON', decimals: 18 }, rpcUrls: { default: { http: [RPC] } } });
const transport = custom({ request: ({ method, params }) => rpc(method, params) });
const pub = createPublicClient({ chain, transport, pollingInterval: 300 });
const w = createWalletClient({ account: privateKeyToAccount(process.env.DEPLOYER_KEY), chain, transport });
const call = { address: dep.siradaki, abi: abiAll.Siradaki, functionName: 'setOrganizer', args: [who, true] };
const gas = ((await pub.estimateContractGas({ ...call, account: w.account.address })) * 115n) / 100n; // ucretsiz tahmin: bkz. deploy.mjs
const hash = await w.writeContract({ ...call, gas });
const r = await pub.waitForTransactionReceipt({ hash });
console.log(r.status === 'success' ? `✓ ${who} artik organizator` : `✗ basarisiz: ${hash}`);
