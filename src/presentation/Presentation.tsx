import { AnimatePresence, motion, MotionConfig } from 'framer-motion';
import { ChevronLeft, ChevronRight, Maximize } from 'lucide-react';
import { lazy, Suspense, useEffect, useMemo, useState } from 'react';
import { defaultHotelConfig } from '../config/defaultHotelConfig';
import type { HotelConfig } from '../types';
import type { StageState, Tone } from './BellStage';
import { Bell, Logo } from './Brand';
import { GUEST_SCREENS, PAINS, PANEL_VIEWS } from './content';
import { DemoPhone, PHONE_H, PHONE_W } from './DemoPhone';
import { Arrival, Cover, End, Guest, LiveEdit, Pain, Pains, Panel, Rollout, Team, Trust, WhiteLabel, type SceneProps } from './scenes';
import './presentation.css';
import { toggleFullscreen, useDeck } from './useDeck';

const BellStage = lazy(() => import('./BellStage'));

/** Centre offset (fractions of the viewport; the bell's y points up, the phone's down), height (fraction of the viewport height) and tilt. */
type Pose = { x: number; y: number; h: number; r?: number };
/** [landscape, portrait]; null = off stage */
type Poses = [Pose, Pose] | null;

type Scene = {
  name: string;
  tone: Tone;
  steps: number;
  C: (p: SceneProps) => JSX.Element;
  phone?: (step: number) => Poses;
  path?: (step: number) => string;
  /** The phone answers to clicks in this scene. */
  live?: boolean;
  bell?: (step: number) => [Omit<Pose, 'r'>, Omit<Pose, 'r'>] | null;
  shapes?: boolean;
  alarm?: (step: number) => boolean;
};

const SCENES: Scene[] = [
  {
    name: 'Início',
    tone: 'cream',
    steps: 1,
    C: Cover,
    bell: () => [
      { x: 0.235, y: 0.0, h: 0.56 },
      { x: 0, y: 0.17, h: 0.3 },
    ],
  },
  { name: 'Sobre nós', tone: 'purple', steps: 1, C: Team },
  {
    name: 'O problema',
    tone: 'ink',
    steps: 2,
    C: Pain,
    phone: (s) =>
      s === 1
        ? [
            { x: 0.2, y: 0.02, h: 0.86, r: 4 },
            { x: 0, y: 0.24, h: 0.62, r: 3 },
          ]
        : null,
    bell: (s) =>
      s === 0
        ? [
            { x: 0, y: -0.27, h: 0.2 },
            { x: 0, y: -0.06, h: 0.1 },
          ]
        : null,
    alarm: (s) => s === 0,
  },
  {
    name: 'O que resolvemos',
    tone: 'cream',
    steps: PAINS.length,
    C: Pains,
    phone: (s) =>
      s < 3
        ? [
            { x: 0.29, y: 0.0, h: 0.84, r: 0 },
            { x: 0, y: 0.33, h: 0.6, r: 0 },
          ]
        : null,
    path: (s) => PAINS[s].path,
    shapes: false,
  },
  { name: 'Como chega ao hóspede', tone: 'cream', steps: 1, C: Arrival, shapes: false },
  {
    name: 'O que o hóspede vê',
    tone: 'purple',
    steps: 1,
    C: Guest,
    phone: () => [
      { x: 0.03, y: 0.0, h: 0.9 },
      { x: 0, y: 0.13, h: 0.66 },
    ],
    live: true,
  },
  {
    name: 'O hotel no controle',
    tone: 'cream',
    steps: 1,
    C: LiveEdit,
    phone: () => [
      { x: 0.29, y: 0.0, h: 0.86 },
      { x: 0, y: 0.43, h: 0.6 },
    ],
    live: true,
  },
  { name: 'O painel', tone: 'ink', steps: PANEL_VIEWS.length, C: Panel, shapes: false },
  {
    name: 'A cara de cada hotel',
    tone: 'purple',
    steps: 1,
    C: WhiteLabel,
    phone: () => [
      { x: 0, y: 0.16, h: 0.8 },
      { x: 0, y: 0.18, h: 0.56 },
    ],
  },
  { name: 'Segurança', tone: 'ink', steps: 1, C: Trust },
  { name: 'Como começamos', tone: 'cream', steps: 1, C: Rollout },
  {
    name: 'Vamos conversar',
    tone: 'purple',
    steps: 1,
    C: End,
    bell: () => [
      { x: -0.27, y: 0.0, h: 0.5 },
      { x: 0, y: 0.28, h: 0.2 },
    ],
  },
];

const BG: Record<Tone, string> = { cream: '#F6EDDE', purple: '#59529E', ink: '#1B1833' };
const FG: Record<Tone, string> = { cream: '#59529E', purple: '#F6EDDE', ink: '#F6EDDE' };

/** Follows the CSS breakpoint `(max-aspect-ratio: 1/1)`. */
function useViewport() {
  const read = () => ({ w: window.innerWidth, h: window.innerHeight, portrait: window.innerWidth <= window.innerHeight });
  const [v, setV] = useState(read);
  useEffect(() => {
    const on = () => setV(read());
    window.addEventListener('resize', on);
    return () => window.removeEventListener('resize', on);
  }, []);
  return v;
}

/** hotelguia.com.br/apresentacao — replaces the sales slides. Texts are in content.ts. */
export function Presentation() {
  const { pos, go, next, prev } = useDeck(useMemo(() => SCENES.map((s) => s.steps), []));
  const { scene: i, step } = pos;
  const scene = SCENES[i];
  const vp = useViewport();
  const [config, setConfig] = useState<HotelConfig>(defaultHotelConfig);
  const [guestPath, setGuestPath] = useState({ path: GUEST_SCREENS[0].path, n: 0 });
  const [webgl, setWebgl] = useState<boolean | null>(null);

  useEffect(() => {
    document.title = 'Hotel Guia · Apresentação';
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', BG[scene.tone]);
  }, [scene.tone]);

  const at = vp.portrait ? 1 : 0;
  const poses = scene.phone?.(step) ?? null;
  // Off stage it waits below the screen, where the next scene picks it up.
  const pose: Pose = poses ? { r: 0, ...poses[at] } : { x: 0.12, y: 1.15, h: 0.7, r: 10 };
  // Screens narrower than 16:9 (4:3 projectors): heights shrink with the text.
  const fit = vp.portrait ? 1 : Math.min(1, (vp.w * 9) / 16 / vp.h);
  const scale = (pose.h * fit * vp.h) / PHONE_H;
  const target = scene.C === Guest ? guestPath : { path: scene.path?.(step) ?? '', n: i };

  const bell = scene.bell?.(step)?.[at] ?? null;
  const stage: StageState = {
    scene: i,
    tone: scene.tone,
    bell: bell && { x: bell.x, y: bell.y, size: bell.h * fit },
    shapes: scene.shapes !== false,
    alarm: scene.alarm?.(step) ?? false,
  };

  const props: SceneProps = {
    step,
    go: (s) => go(i, s),
    next,
    config,
    setConfig,
    guestPath: guestPath.path,
    openGuest,
    unit: fit * vp.h,
    portrait: vp.portrait,
  };
  function openGuest(path: string) {
    setGuestPath((p) => ({ path, n: p.n + 1 }));
  }

  return (
    <MotionConfig reducedMotion="user">
      <main
        className={`pd pd-${scene.tone} ${scene.C === Pains ? 'pd-split' : ''}`}
        style={{ backgroundColor: BG[scene.tone], color: FG[scene.tone] }}
      >
        {webgl !== false && (
          <Suspense fallback={null}>
            <BellStage state={stage} onReady={setWebgl} />
          </Suspense>
        )}
        {webgl === false && bell && (
          <Bell
            className="pd-bell-flat"
            cut={BG[scene.tone]}
            style={{ height: `${bell.h * fit * 100}vh`, left: `${50 + bell.x * 100}%`, top: `${50 - bell.y * 100}%` }}
          />
        )}

        <AnimatePresence initial={false}>
          <motion.section
            key={i}
            className="pd-scene"
            aria-label={scene.name}
            initial={{ opacity: 0 }}
            animate={{ opacity: 1, transition: { duration: 0.45, delay: 0.15 } }}
            exit={{ opacity: 0, transition: { duration: 0.2 } }}
          >
            <scene.C {...props} />
          </motion.section>
        </AnimatePresence>

        {/* The same phone travels through every scene. */}
        <motion.div
          className={`pd-actor ${scene.live ? 'is-live' : ''}`}
          style={{ width: PHONE_W, height: PHONE_H, marginLeft: -PHONE_W / 2, marginTop: -PHONE_H / 2 }}
          initial={false}
          animate={{ x: pose.x * vp.w, y: pose.y * vp.h, scale, rotate: pose.r }}
          transition={{ type: 'spring', stiffness: 70, damping: 16, mass: 0.9 }}
          aria-hidden={!scene.live}
        >
          <DemoPhone config={config} target={target} />
        </motion.div>

        <header className="pd-top">
          <button onClick={() => go(0)} aria-label="Voltar ao início">
            <Logo cut={BG[scene.tone]} />
          </button>
        </header>

        <nav className="pd-dots" aria-label="Cenas">
          {SCENES.map((s, k) => (
            <button
              key={s.name}
              className={k === i ? 'on' : ''}
              onClick={() => go(k)}
              aria-label={s.name}
              aria-current={k === i || undefined}
            >
              <span>{s.name}</span>
            </button>
          ))}
        </nav>

        <div className="pd-ctrl">
          <button onClick={prev} disabled={i === 0 && step === 0} aria-label="Anterior">
            <ChevronLeft size={20} />
          </button>
          <button onClick={next} disabled={i === SCENES.length - 1 && step === scene.steps - 1} aria-label="Próximo">
            <ChevronRight size={20} />
          </button>
          <button className="pd-full" onClick={toggleFullscreen} aria-label="Tela cheia (tecla F)" title="Tela cheia (F)">
            <Maximize size={16} />
          </button>
        </div>
      </main>
    </MotionConfig>
  );
}
