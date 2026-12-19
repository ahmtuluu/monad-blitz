// Cuzdanla imzalanan metinler. Sunucu, web ve betikler AYNI metni uretmek zorunda: tek kaynak burasi.
export const cleanNick = (nick) => String(nick ?? '').trim().slice(0, 20).trim();

/** Kayit: ad ve simgeyi yalnizca adresin sahibi belirleyebilir. */
export const registerMessage = ({ chainId, siradaki, address, nick, icon }) =>
  `Siradaki kayit | ${chainId} | ${siradaki} | ${address} | ${nick} | ${icon}`;
