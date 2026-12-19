export function cleanNick(nick: unknown): string;
export function registerMessage(m: { chainId: number; siradaki: string; address: string; nick: string; icon: number }): string;
export function attemptMessage(m: { chainId: number; siradaki: string; from: string; data: string; ts: number }): string;
