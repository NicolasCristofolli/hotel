import { AnimatePresence, motion } from 'framer-motion';
import { useEffect, useState, type CSSProperties, type MouseEvent } from 'react';
import { GuestApp } from '../GuestApp';
import { requestMessage } from '../lib/actions';
import { DemoHotelProvider } from '../state/HotelContext';
import { useGuest } from '../state/GuestContext';
import type { HotelConfig } from '../types';

/** Where the phone should be: a portal route, or one of its sheets. `n` changes to repeat the same target. */
export type PhoneTarget = { path: string; n?: number };

/** Logical size of the phone; callers scale it. */
export const PHONE_W = 390;
export const PHONE_H = 800;

function Driver({ target }: { target: PhoneTarget }) {
  const { navigate, setContactOpen, setWifiOpen } = useGuest();
  useEffect(() => {
    if (target.path === '@wifi' || target.path === '@contato') {
      navigate('', { replace: true });
      const t = setTimeout(() => (target.path === '@wifi' ? setWifiOpen(true) : setContactOpen(true)), 350);
      return () => clearTimeout(t);
    }
    navigate(target.path, { replace: true });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [target.path, target.n]);
  return null;
}

const themeVars = (c: HotelConfig) =>
  ({
    '--color-primary': c.theme.primary,
    '--color-bg': c.theme.bg,
    '--color-surface': c.theme.surface,
    '--color-accent': c.theme.accent,
    '--color-text-main': c.theme.textMain,
    '--color-text-muted': c.theme.textMuted,
  }) as CSSProperties;

/**
 * The real guest portal inside a phone frame. Runs in "memory" mode (no URL changes, no analytics) on an
 * in-memory hotel. WhatsApp requests are shown as the message the front desk would get instead of being sent.
 */
export function DemoPhone({ config, target }: { config: HotelConfig; target: PhoneTarget }) {
  const [message, setMessage] = useState<string | null>(null);
  useEffect(() => setMessage(null), [target.path, target.n]);

  const onClickCapture = (e: MouseEvent) => {
    const el = e.target as Element;
    const chip = el.closest('.request-chip');
    const link = el.closest('a[target="_blank"]');
    if (!chip && !link) return;
    e.preventDefault();
    e.stopPropagation();
    if (chip) return setMessage(requestMessage(config.identity.shortName, chip.textContent?.trim() ?? '', '204'));
    // wa.me links already carry the message the guest would send.
    setMessage(new URL((link as HTMLAnchorElement).href).searchParams.get('text') ?? '');
  };

  return (
    <div className="pd-phone" style={{ ...themeVars(config), width: PHONE_W, height: PHONE_H }} onClickCapture={onClickCapture}>
      <div className="pd-phone-screen">
        <DemoHotelProvider config={config}>
          <GuestApp mode="memory">
            <Driver target={target} />
          </GuestApp>
        </DemoHotelProvider>
        <AnimatePresence>
          {message && (
            <motion.button
              className="pd-wa"
              onClick={() => setMessage(null)}
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              aria-label="Fechar mensagem"
            >
              <strong>WhatsApp da recepção</strong>
              <motion.span
                initial={{ y: 24, opacity: 0, scale: 0.94 }}
                animate={{ y: 0, opacity: 1, scale: 1 }}
                transition={{ delay: 0.15 }}
              >
                {message}
              </motion.span>
              <small>É assim que o pedido chega. Toque para voltar.</small>
            </motion.button>
          )}
        </AnimatePresence>
      </div>
    </div>
  );
}
