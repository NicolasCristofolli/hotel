/**
 * Browser storage that never breaks the page: corrupted JSON, a full quota or blocked storage
 * (some private modes, in-app browsers) fall back to the default / are ignored.
 */
type Area = 'local' | 'session';
const area = (a: Area) => (a === 'local' ? window.localStorage : window.sessionStorage);

export function readJSON<T>(key: string, fallback: T, where: Area = 'local'): T {
  try {
    const raw = area(where).getItem(key);
    return raw === null ? fallback : (JSON.parse(raw) as T);
  } catch {
    return fallback;
  }
}

export function writeJSON(key: string, value: unknown, where: Area = 'local') {
  try {
    area(where).setItem(key, JSON.stringify(value));
  } catch {
    /* quota / blocked — the feature just isn't remembered */
  }
}
