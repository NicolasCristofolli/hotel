/**
 * Sends JavaScript errors from guests' phones and admin screens to the database (client_errors, 0012),
 * so the super admin sees them in /painel and the monitor (.github/workflows/monitor.yml) can alert on spikes.
 *
 * Plain `rest()` (no supabase-js): this runs in the guest bundle. Never sends personal data — the URL goes
 * without query string or tokens, and only the first lines of the stack.
 */
import { isRemote, rest } from './backend';
import { HOTEL_ID, isPlatformPanel } from './tenant';

const MAX_PER_PAGE = 10;
const sent = new Set<string>();

/** Noise that isn't a bug of ours: browser quirks, extensions, cross-origin scripts we can't read. */
const IGNORE = [
  /ResizeObserver loop/i,
  /^Script error\.?$/i,
  /Non-Error promise rejection captured/i,
  /AbortError|The operation was aborted|signal is aborted/i,
  /chrome-extension:|moz-extension:|safari-extension:|safari-web-extension:/i,
];

function area(): 'guest' | 'admin' | 'platform' {
  if (isPlatformPanel || !HOTEL_ID) return 'platform';
  return /^#\/admin/.test(window.location.hash) ? 'admin' : 'guest';
}

/** Page path + hash route only (no ?code=…, no tokens). */
function safeUrl() {
  const route = window.location.hash.match(/^#\/[\w/-]*/)?.[0] ?? '';
  return (window.location.pathname + route).slice(0, 300);
}

export function reportError(error: unknown, context?: string) {
  if (!isRemote) return;
  const err = error instanceof Error ? error : new Error(typeof error === 'string' ? error : JSON.stringify(error));
  const message = `${context ? `[${context}] ` : ''}${err.message || String(err)}`.slice(0, 500);
  const stack = (err.stack ?? '').split('\n').slice(0, 15).join('\n').slice(0, 4000);
  if (IGNORE.some((re) => re.test(message) || re.test(stack))) return;
  if (sent.has(message) || sent.size >= MAX_PER_PAGE) return;
  sent.add(message);
  try {
    rest('client_errors', {
      method: 'POST',
      headers: { Prefer: 'return=minimal' },
      keepalive: true,
      body: JSON.stringify({
        hotel_id: HOTEL_ID || null,
        area: area(),
        message,
        stack: stack || null,
        url: safeUrl(),
        release: __RELEASE__,
        ua: navigator.userAgent.slice(0, 300),
      }),
    }).catch(() => {});
  } catch {
    /* reporting must never break the page */
  }
}

/** Global handlers: uncaught errors and unhandled promise rejections. Call once, at startup. */
export function installErrorReporting() {
  window.addEventListener('error', (e) => {
    // Errors from scripts on other origins (extensions, Turnstile) have no useful details.
    if (e.filename && !e.filename.startsWith(window.location.origin)) return;
    reportError(e.error ?? e.message);
  });
  window.addEventListener('unhandledrejection', (e) => reportError(e.reason, 'promise'));
}
