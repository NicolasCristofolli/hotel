import { useCallback, useEffect, useRef, useState } from 'react';

export type DeckPos = { scene: number; step: number };

const readHash = (count: number) => {
  const n = Number(window.location.hash.match(/^#\/?(\d+)/)?.[1] ?? 1);
  return Math.min(Math.max(n, 1), count) - 1;
};

const isTyping = (t: EventTarget | null) => t instanceof Element && !!t.closest('input, textarea, select');
const isControl = (t: EventTarget | null) => t instanceof Element && !!t.closest('button, a');
/** Areas with their own scroll/drag (the live phone, the editor on small screens). */
const isOwnArea = (t: EventTarget | null) => t instanceof Element && !!t.closest('.pd-phone, [data-own-scroll]');

/**
 * Slide navigation: arrow keys, space, PageUp/PageDown (what clickers send), wheel and swipe.
 * Each scene can have inner steps. The scene number is kept in the URL (#/5) so a reload stays in place.
 */
export function useDeck(steps: number[]) {
  const [pos, setPos] = useState<DeckPos>(() => ({ scene: readHash(steps.length), step: 0 }));
  const stepsRef = useRef(steps);
  stepsRef.current = steps;

  const go = useCallback((scene: number, step = 0) => {
    const s = stepsRef.current;
    if (scene >= 0 && scene < s.length) setPos({ scene, step: Math.min(step, s[scene] - 1) });
  }, []);
  const next = useCallback(
    () =>
      setPos((p) => {
        const s = stepsRef.current;
        if (p.step < s[p.scene] - 1) return { ...p, step: p.step + 1 };
        return p.scene < s.length - 1 ? { scene: p.scene + 1, step: 0 } : p;
      }),
    [],
  );
  const prev = useCallback(
    () =>
      setPos((p) => {
        if (p.step > 0) return { ...p, step: p.step - 1 };
        return p.scene > 0 ? { scene: p.scene - 1, step: stepsRef.current[p.scene - 1] - 1 } : p;
      }),
    [],
  );

  useEffect(() => {
    history.replaceState(null, '', `#/${pos.scene + 1}`);
  }, [pos.scene]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.ctrlKey || e.metaKey || e.altKey || isTyping(e.target)) return;
      switch (e.key) {
        case 'ArrowRight':
        case 'ArrowDown':
        case 'PageDown':
          e.preventDefault();
          return next();
        case ' ':
          if (isControl(e.target)) return; // space presses the focused button
          e.preventDefault();
          return e.shiftKey ? prev() : next();
        case 'ArrowLeft':
        case 'ArrowUp':
        case 'PageUp':
          e.preventDefault();
          return prev();
        case 'Home':
          return go(0);
        case 'End':
          return go(stepsRef.current.length - 1);
        case 'f':
        case 'F':
          return toggleFullscreen();
      }
    };

    // One scene per wheel gesture: trackpads keep sending events (inertia) long after the fingers stop.
    let locked = 0;
    let last = 0;
    let sum = 0;
    const onWheel = (e: WheelEvent) => {
      if (e.ctrlKey || e.defaultPrevented || isOwnArea(e.target)) return;
      const now = performance.now();
      if (now - last > 180) sum = 0;
      last = now;
      if (now < locked) return;
      sum += e.deltaY;
      if (Math.abs(sum) < 60) return;
      if (sum > 0) next();
      else prev();
      sum = 0;
      locked = now + 950;
    };

    let start: { x: number; y: number } | null = null;
    const onTouchStart = (e: TouchEvent) => {
      const t = e.touches[0];
      start = e.touches.length > 1 || isOwnArea(e.target) || isTyping(e.target) ? null : { x: t.clientX, y: t.clientY };
    };
    const onTouchEnd = (e: TouchEvent) => {
      if (!start) return;
      const t = e.changedTouches[0];
      const dx = t.clientX - start.x;
      const dy = t.clientY - start.y;
      start = null;
      const d = Math.abs(dx) > Math.abs(dy) ? dx : dy;
      if (Math.abs(d) < 48) return;
      if (d < 0) next();
      else prev();
    };
    const onHash = () => go(readHash(stepsRef.current.length));

    window.addEventListener('keydown', onKey);
    window.addEventListener('wheel', onWheel, { passive: true });
    window.addEventListener('touchstart', onTouchStart, { passive: true });
    window.addEventListener('touchend', onTouchEnd);
    window.addEventListener('hashchange', onHash);
    return () => {
      window.removeEventListener('keydown', onKey);
      window.removeEventListener('wheel', onWheel);
      window.removeEventListener('touchstart', onTouchStart);
      window.removeEventListener('touchend', onTouchEnd);
      window.removeEventListener('hashchange', onHash);
    };
  }, [go, next, prev]);

  return { pos, go, next, prev };
}

export function toggleFullscreen() {
  if (document.fullscreenElement) document.exitFullscreen();
  else document.documentElement.requestFullscreen?.().catch(() => {});
}
