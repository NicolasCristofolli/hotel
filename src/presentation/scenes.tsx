import { AnimatePresence, motion, type MotionStyle } from 'framer-motion';
import { QRCodeSVG } from 'qrcode.react';
import { useMemo, type ReactNode } from 'react';
import { defaultHotelConfig, PALETTE_PRESETS } from '../config/defaultHotelConfig';
import { hotelUrl } from '../lib/tenant';
import type { HotelConfig } from '../types';
import adminEvents from './assets/admin-events.webp';
import adminIdentity from './assets/admin-identity.webp';
import adminMap from './assets/admin-map.webp';
import adminReports from './assets/admin-reports.webp';
import keyring from './assets/chaveiro.webp';
import display from './assets/display.webp';
import { Waves } from './Brand';
import { ARRIVAL, GUEST_SCREENS, PAINS, PANEL_VIEWS, QUESTIONS, ROLLOUT, TEAM, TRUST } from './content';
import { DemoPhone, PHONE_H, PHONE_W } from './DemoPhone';

export type SceneProps = {
  step: number;
  /** Goes to a step of the current scene. */
  go: (step: number) => void;
  next: () => void;
  config: HotelConfig;
  setConfig: (c: HotelConfig) => void;
  guestPath: string;
  openGuest: (path: string) => void;
  /** Height in px that phone sizes are a fraction of. */
  unit: number;
  portrait: boolean;
};

const DEMO_HOTEL = 'vale-sereno';
const EASE = [0.22, 1, 0.36, 1] as const;

/** Entrance used by the text of every scene; `d` orders the pieces. */
function In({ d = 0, className, children }: { d?: number; className?: string; children: ReactNode }) {
  return (
    <motion.div
      className={className}
      initial={{ opacity: 0, y: 34 }}
      animate={{ opacity: 1, y: 0 }}
      transition={{ duration: 0.8, ease: EASE, delay: 0.25 + d * 0.09 }}
    >
      {children}
    </motion.div>
  );
}

export function Cover({ next }: SceneProps) {
  return (
    <div className="pd-cover">
      <In>
        <h1 className="pd-h0">
          Hotel na palma <span className="pd-pill">da sua mão</span>
        </h1>
      </In>
      <In d={2}>
        <p className="pd-lead">O guia digital que responde o hóspede antes de ele precisar ligar para a recepção.</p>
      </In>
      <In d={3}>
        <button className="pd-btn" onClick={next}>
          Começar
        </button>
      </In>
    </div>
  );
}

export function Team() {
  return (
    <div className="pd-team">
      <In className="pd-team-head">
        <h2 className="pd-h1">Sobre nós</h2>
        <p className="pd-lead">A dupla por trás do Hotel Guia.</p>
      </In>
      {TEAM.map((p, i) => (
        <div className="pd-person" key={p.initials}>
          <motion.div
            className="pd-tag"
            initial={{ y: '-110%', rotate: i ? 16 : -16 }}
            animate={{ y: 0, rotate: 0 }}
            transition={{
              y: { duration: 0.8, ease: EASE, delay: 0.25 + i * 0.15 },
              rotate: { type: 'spring', stiffness: 26, damping: 2.2, delay: 0.5 + i * 0.15 },
            }}
          >
            <i className="pd-tag-cord" />
            <i className="pd-tag-ring" />
            <div className="pd-tag-face">
              <strong>{p.initials}</strong>
              <Waves />
            </div>
          </motion.div>
          <In d={5 + i * 2}>
            <h3 className="pd-h3">{p.name}</h3>
            {p.lines.map((l) => (
              <p key={l}>{l}</p>
            ))}
          </In>
        </div>
      ))}
    </div>
  );
}

export function Pain({ step }: SceneProps) {
  return (
    <div className="pd-pain">
      {QUESTIONS.map((q, i) => (
        <motion.p
          key={q.t}
          className="pd-bubble"
          style={{ '--x': `${q.x}%`, '--y': `${q.y}%`, '--px': `${q.px}%`, '--py': `${q.py}%` } as MotionStyle}
          initial={{ opacity: 0, scale: 0.5, rotate: q.r * 3 }}
          animate={
            step === 0
              ? { opacity: 1, scale: 1, rotate: q.r, x: 0, y: 0 }
              : { opacity: 0, scale: 0.2, x: `${70 - q.x}vw`, y: `${50 - q.y}vh` } // sucked into the phone
          }
          transition={
            step === 0
              ? { type: 'spring', stiffness: 240, damping: 17, delay: 0.7 + i * 0.22 }
              : { duration: 0.6, ease: [0.6, 0, 0.8, 0.3], delay: i * 0.04 }
          }
        >
          {q.t}
        </motion.p>
      ))}
      <AnimatePresence mode="wait" initial={false}>
        {step === 0 ? (
          <motion.div key="a" className="pd-pain-text" exit={{ opacity: 0, transition: { duration: 0.2 } }}>
            <In>
              <h2 className="pd-h1">A recepção não para. As perguntas são sempre as mesmas.</h2>
            </In>
          </motion.div>
        ) : (
          <motion.div key="b" className="pd-pain-answer">
            <In d={2}>
              <h2 className="pd-h1">
                E se todas as respostas já estivessem <span className="pd-pill">no celular dele?</span>
              </h2>
            </In>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}

export function Pains({ step, go }: SceneProps) {
  const p = PAINS[step];
  return (
    <div className="pd-pains">
      <motion.div
        className="pd-panel"
        initial={{ scaleY: 0 }}
        animate={{ scaleY: 1 }}
        transition={{ duration: 0.8, ease: EASE, delay: 0.1 }}
      />
      <div className="pd-pains-text">
        <AnimatePresence mode="wait">
          <motion.div
            key={step}
            initial={{ opacity: 0, y: 30 }}
            animate={{ opacity: 1, y: 0, transition: { duration: 0.55, ease: EASE } }}
            exit={{ opacity: 0, y: -20, transition: { duration: 0.18 } }}
          >
            <h2 className="pd-h1">{p.pain}</h2>
            <dl className="pd-why">
              <div>
                <dt>Por que resolver</dt>
                <dd>{p.why}</dd>
              </div>
              <div className="is-how">
                <dt>Como resolvemos</dt>
                <dd>{p.how}</dd>
              </div>
            </dl>
          </motion.div>
        </AnimatePresence>
        <Tabs items={PAINS.map((x) => x.tab)} at={step} go={go} />
      </div>
      <AnimatePresence>
        {step === 3 && (
          <motion.figure
            className="pd-report"
            initial={{ opacity: 0, x: 120, rotate: 5 }}
            animate={{ opacity: 1, x: 0, rotate: -2 }}
            exit={{ opacity: 0, x: 120 }}
            transition={{ type: 'spring', stiffness: 80, damping: 16, delay: 0.15 }}
          >
            <img src={adminReports} alt="Relatórios do painel: acessos, atalhos mais clicados e eventos com mais interesse" />
          </motion.figure>
        )}
      </AnimatePresence>
    </div>
  );
}

function Tabs({ items, at, go }: { items: string[]; at: number; go: (i: number) => void }) {
  return (
    <div className="pd-tabs">
      {items.map((t, i) => (
        <button key={t} className={i === at ? 'on' : ''} onClick={() => go(i)} aria-pressed={i === at}>
          {t}
        </button>
      ))}
    </div>
  );
}

export function Arrival() {
  return (
    <div className="pd-arrival">
      <motion.img
        className="pd-photo"
        src={display}
        alt="Display de mesa do Hotel Guia com QR Code e NFC"
        initial={{ clipPath: 'inset(18% 18% 18% 18% round 40px)', scale: 1.12 }}
        animate={{ clipPath: 'inset(0% 0% 0% 0% round 28px)', scale: 1 }}
        transition={{ duration: 1.2, ease: EASE }}
      />
      <motion.img
        className="pd-photo-2"
        src={keyring}
        alt="Chaveiro do Hotel Guia com NFC"
        initial={{ opacity: 0, y: 140, rotate: 8 }}
        animate={{ opacity: 1, y: 0, rotate: 3 }}
        transition={{ type: 'spring', stiffness: 60, damping: 14, delay: 0.55 }}
      />
      <div className="pd-arrival-text">
        <In>
          <h2 className="pd-h1">Do quarto para o celular em um gesto</h2>
        </In>
        <ol className="pd-list">
          {ARRIVAL.map((a, i) => (
            <li key={a.t}>
              <In d={2 + i * 1.5}>
                <h3 className="pd-h3">{a.t}</h3>
                <p>{a.d}</p>
              </In>
            </li>
          ))}
        </ol>
      </div>
    </div>
  );
}

export function Guest({ guestPath, openGuest }: SceneProps) {
  return (
    <div className="pd-guest">
      <div className="pd-guest-text">
        <In>
          <h2 className="pd-h1">O que o hóspede vê</h2>
          <p className="pd-lead">Este é o portal de verdade. Pode tocar.</p>
        </In>
        <In d={3} className="pd-qr">
          <QRCodeSVG value={hotelUrl(DEMO_HOTEL)} size={256} bgColor="#F6EDDE" fgColor="#1B1833" level="M" />
          <p>Aponte a câmera e abra no seu celular.</p>
        </In>
      </div>
      <div className="pd-menu">
        {GUEST_SCREENS.map((s, i) => (
          <In key={s.label} d={2 + i * 0.7}>
            <button className={guestPath === s.path ? 'on' : ''} onClick={() => openGuest(s.path)}>
              <strong>{s.label}</strong>
              <span>{s.d}</span>
            </button>
          </In>
        ))}
      </div>
    </div>
  );
}

export function LiveEdit({ config, setConfig }: SceneProps) {
  const id = config.identity;
  const notice = config.notices[0];
  const identity = (patch: Partial<typeof id>) => setConfig({ ...config, identity: { ...id, ...patch } });
  const rename = (name: string) => {
    const words = name.replace(/^(hotel|pousada|resort)\s+/i, '').trim();
    const initials = words.split(/\s+/).filter((w) => w.length > 2 || /^[A-Z]/.test(w));
    identity({
      name,
      shortName: words || name,
      monogram: initials
        .map((w) => w[0])
        .join('')
        .slice(0, 2)
        .toUpperCase(),
    });
  };
  return (
    <div className="pd-edit">
      <In>
        <h2 className="pd-h1">Mudou aqui, mudou no celular do hóspede</h2>
      </In>
      <In d={2} className="pd-window">
        <div className="pd-form" data-own-scroll>
          <label>
            Nome do hotel
            <input value={id.name} maxLength={32} onChange={(e) => rename(e.target.value)} />
          </label>
          <label>
            Título da capa
            <input value={id.heroTitle} maxLength={36} onChange={(e) => identity({ heroTitle: e.target.value })} />
          </label>
          <label className="wide">
            Aviso ao vivo
            <input
              value={notice.message}
              maxLength={110}
              onChange={(e) => setConfig({ ...config, notices: [{ ...notice, message: e.target.value }, ...config.notices.slice(1)] })}
            />
          </label>
          <fieldset className="wide">
            <legend>Paleta de cores</legend>
            {PALETTE_PRESETS.map((p) => (
              <button
                key={p.id}
                type="button"
                className={config.theme.primary === p.colors.primary ? 'on' : ''}
                aria-pressed={config.theme.primary === p.colors.primary}
                onClick={() => setConfig({ ...config, theme: p.colors })}
              >
                <i style={{ background: `linear-gradient(135deg, ${p.colors.primary} 50%, ${p.colors.accent} 50%)` }} />
                {p.label}
              </button>
            ))}
          </fieldset>
        </div>
        <footer>
          <span>Demonstração: nada aqui é salvo.</span>
          <button type="button" onClick={() => setConfig(defaultHotelConfig)} disabled={config === defaultHotelConfig}>
            Desfazer
          </button>
        </footer>
      </In>
    </div>
  );
}

const SHOTS = { identity: adminIdentity, events: adminEvents, map: adminMap, reports: adminReports };

export function Panel({ step, go }: SceneProps) {
  const v = PANEL_VIEWS[step];
  return (
    <div className="pd-admin">
      <div className="pd-admin-text">
        <In>
          <h2 className="pd-h1">O painel que a equipe usa</h2>
        </In>
        <div className="pd-admin-tabs">
          {PANEL_VIEWS.map((x, i) => (
            <button key={x.id} className={i === step ? 'on' : ''} onClick={() => go(i)} aria-pressed={i === step}>
              <strong>{x.t}</strong>
              <span>{x.d}</span>
            </button>
          ))}
        </div>
      </div>
      <motion.div
        className="pd-shot"
        initial={{ opacity: 0, y: 120, rotateX: 24 }}
        animate={{ opacity: 1, y: 0, rotateX: 0 }}
        transition={{ duration: 1, ease: EASE, delay: 0.2 }}
      >
        <AnimatePresence initial={false}>
          <motion.img
            key={v.id}
            src={SHOTS[v.id]}
            alt={`Painel administrativo: ${v.t}`}
            initial={{ clipPath: 'inset(0% 0% 100% 0%)' }}
            animate={{ clipPath: 'inset(0% 0% 0% 0%)' }}
            exit={{ opacity: 0.99, transition: { duration: 0.6 } }}
            transition={{ duration: 0.6, ease: EASE }}
          />
        </AnimatePresence>
      </motion.div>
    </div>
  );
}

/** Same portal, other brands. The middle phone is the travelling one, so it isn't repeated here. */
const OCEAN = { ...PALETTE_PRESETS[0].colors, primary: '#1F5563', accent: '#E0A96D', bg: '#F3F6F4' };
const BRANDS = [
  {
    x: -0.33,
    h: 0.6,
    r: -9,
    name: 'Pousada Mar Alto',
    short: 'Mar Alto',
    mono: 'MA',
    sub: 'Litoral',
    title: 'Bem-vindo à praia',
    colors: OCEAN,
  },
  {
    x: -0.175,
    h: 0.7,
    r: -4,
    name: 'Hotel Barro Vivo',
    short: 'Barro Vivo',
    mono: 'BV',
    sub: 'Interior',
    title: 'Sua casa no campo',
    colors: PALETTE_PRESETS[1].colors,
  },
  {
    x: 0.175,
    h: 0.7,
    r: 4,
    name: 'Casa das Videiras',
    short: 'Videiras',
    mono: 'CV',
    sub: 'Vale',
    title: 'Dias entre vinhedos',
    colors: PALETTE_PRESETS[3].colors,
  },
  {
    x: 0.33,
    h: 0.6,
    r: 9,
    name: 'Hotel Central',
    short: 'Central',
    mono: 'HC',
    sub: 'Centro',
    title: 'Guia da sua estadia',
    colors: PALETTE_PRESETS[2].colors,
  },
];

export function WhiteLabel({ unit, portrait }: SceneProps) {
  const configs = useMemo(
    () =>
      BRANDS.map((b) => ({
        ...defaultHotelConfig,
        theme: b.colors,
        identity: {
          ...defaultHotelConfig.identity,
          name: b.name,
          shortName: b.short,
          monogram: b.mono,
          subtitle: b.sub,
          heroTitle: b.title,
        },
      })),
    [],
  );
  return (
    <div className="pd-white">
      <In>
        <h2 className="pd-h1">Cada hotel com a própria cara</h2>
        <p className="pd-lead">Nome, logo, cores, fotos e endereço são do hotel.</p>
      </In>
      {BRANDS.map((b, i) => (
        <motion.div
          key={b.name}
          className="pd-clone"
          style={{ width: PHONE_W, height: PHONE_H, marginLeft: -PHONE_W / 2, marginTop: -PHONE_H / 2, zIndex: Math.round(b.h * 10) }}
          initial={{ x: 0, y: '30vh', scale: 0.3, opacity: 0, rotate: 0 }}
          animate={{
            x: `${b.x * (portrait ? 140 : 100)}vw`,
            y: `${16 + (0.8 - b.h) * 30}vh`,
            scale: (b.h * (portrait ? 0.7 : 1) * unit) / PHONE_H,
            opacity: 1,
            rotate: b.r,
          }}
          transition={{ type: 'spring', stiffness: 60, damping: 14, delay: 0.35 + i * 0.1 }}
          aria-hidden
        >
          <DemoPhone config={configs[i]} target={{ path: '' }} />
        </motion.div>
      ))}
    </div>
  );
}

export function Trust() {
  return (
    <div className="pd-trust">
      <In>
        <h2 className="pd-h1">Feito para ficar no ar sem dar trabalho</h2>
      </In>
      <dl>
        {TRUST.map((t, i) => (
          <In key={t.t} d={2 + i}>
            <dt className="pd-h3">{t.t}</dt>
            <dd>{t.d}</dd>
          </In>
        ))}
      </dl>
    </div>
  );
}

export function Rollout() {
  return (
    <div className="pd-roll">
      <In>
        <h2 className="pd-h1">Como começamos</h2>
      </In>
      <ol>
        <motion.i
          className="pd-roll-line"
          initial={{ scaleX: 0, scaleY: 0 }}
          animate={{ scaleX: 1, scaleY: 1 }}
          transition={{ duration: 1.4, ease: EASE, delay: 0.4 }}
        />
        {ROLLOUT.map((r, i) => (
          <li key={r.t}>
            <In d={3 + i * 3}>
              <b>{i + 1}</b>
              <h3 className="pd-h2">{r.t}</h3>
              <p>{r.d}</p>
            </In>
          </li>
        ))}
      </ol>
    </div>
  );
}

export function End() {
  return (
    <div className="pd-end">
      <In>
        <h2 className="pd-h0">
          Pronto para tocar <span className="pd-pill">o sino?</span>
        </h2>
      </In>
      <In d={2} className="pd-qr">
        <QRCodeSVG value={hotelUrl(DEMO_HOTEL)} size={256} bgColor="#F6EDDE" fgColor="#1B1833" level="M" />
        <div>
          <p>Leve o hotel de demonstração no bolso.</p>
          <strong>hotelguia.com.br</strong>
        </div>
      </In>
    </div>
  );
}
