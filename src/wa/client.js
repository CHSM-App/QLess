// POST /{version}/{phoneNumberId}/messages with built-in fetch. Errors carry
// Meta's error code; temporary ones (network, HTTP 5xx, 130429 rate limit)
// are retried 3 times, nothing else is.
const { env } = require('./config');

const RETRY_DELAYS_MS = [2000, 4000, 8000];

class WaError extends Error {
  constructor(message, { code = null, httpStatus = null, temporary = false } = {}) {
    super(message);
    this.code = code;
    this.httpStatus = httpStatus;
    this.temporary = temporary;
  }
}

/** Digits only (leading 0s dropped); a 10-digit Indian mobile gets the 91 prefix. */
function waNumber(raw) {
  const digits = String(raw ?? '').replace(/\D/g, '').replace(/^0+/, '');
  return digits.length === 10 ? `91${digits}` : digits;
}

async function postOnce(payload) {
  const { apiVersion, phoneNumberId, token } = env();
  if (!phoneNumberId || !token) throw new WaError('WhatsApp Cloud API is not configured');
  let res;
  try {
    res = await fetch(`https://graph.facebook.com/${apiVersion}/${phoneNumberId}/messages`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ messaging_product: 'whatsapp', ...payload }),
    });
  } catch (err) {
    throw new WaError(`network: ${err.message}`, { temporary: true });
  }
  const data = await res.json().catch(() => ({}));
  if (res.ok) return data;
  const code = data.error?.code ?? null;
  throw new WaError(data.error?.message || `HTTP ${res.status}`, {
    code,
    httpStatus: res.status,
    temporary: res.status >= 500 || code === 130429,
  });
}

/** Resolves with Meta's response ({ messages: [{ id: wamid }] }). */
async function callMeta(payload) {
  for (let attempt = 0; ; attempt++) {
    try {
      return await postOnce(payload);
    } catch (err) {
      if (!err.temporary || attempt >= RETRY_DELAYS_MS.length) throw err;
      await new Promise((r) => setTimeout(r, RETRY_DELAYS_MS[attempt]));
    }
  }
}

module.exports = { callMeta, waNumber, WaError, RETRY_DELAYS_MS };
