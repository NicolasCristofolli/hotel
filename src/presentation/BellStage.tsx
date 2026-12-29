import { useEffect, useRef } from 'react';
import * as THREE from 'three';
import { RoomEnvironment } from 'three/examples/jsm/environments/RoomEnvironment.js';
import { RoundedBoxGeometry } from 'three/examples/jsm/geometries/RoundedBoxGeometry.js';

/**
 * One WebGL layer behind every scene: the brand's bell in 3D plus loose brand shapes (key rings, "aproxime" arcs,
 * beads, tags) that drift, change place between scenes and are pushed away by the pointer.
 */
export type Tone = 'cream' | 'purple' | 'ink';
/** Position in fractions of the viewport from the centre (−0.5…0.5); size is the bell height as a fraction of the viewport height. */
export type BellPose = { x: number; y: number; size: number };
export type StageState = { scene: number; tone: Tone; bell: BellPose | null; shapes: boolean; alarm: boolean };

const SHAPE_COLORS: Record<Tone, string[]> = {
  cream: ['#59529E', '#A8A1DC', '#1B1833', '#D9CDEB'],
  purple: ['#F6EDDE', '#8A82CF', '#1B1833', '#B9B2E8'],
  ink: ['#59529E', '#F6EDDE', '#3A3568', '#8A82CF'],
};
const COUNT = 16;
const rand = (seed: number) => {
  const x = Math.sin(seed * 127.1 + 311.7) * 43758.5453;
  return x - Math.floor(x);
};

function buildBell() {
  const g = new THREE.Group();
  const swing = new THREE.Group();
  g.add(swing);
  const purple = new THREE.MeshPhysicalMaterial({ color: '#59529E', roughness: 0.32, clearcoat: 0.7, clearcoatRoughness: 0.25 });
  const cream = new THREE.MeshPhysicalMaterial({ color: '#F6EDDE', roughness: 0.45 });

  // Same proportions as the logo (units: 451 = half the base width).
  const curve = new THREE.CurvePath<THREE.Vector2>();
  curve.add(
    new THREE.CubicBezierCurve(
      new THREE.Vector2(0, 568),
      new THREE.Vector2(225, 568),
      new THREE.Vector2(372, 422),
      new THREE.Vector2(372, 212),
    ),
  );
  curve.add(new THREE.LineCurve(new THREE.Vector2(372, 212), new THREE.Vector2(372, 118)));
  curve.add(
    new THREE.CubicBezierCurve(
      new THREE.Vector2(372, 118),
      new THREE.Vector2(415, 95),
      new THREE.Vector2(451, 54),
      new THREE.Vector2(451, 17),
    ),
  );
  curve.add(new THREE.QuadraticBezierCurve(new THREE.Vector2(451, 17), new THREE.Vector2(451, 0), new THREE.Vector2(434, 0)));
  curve.add(new THREE.LineCurve(new THREE.Vector2(434, 0), new THREE.Vector2(0, 0)));
  const pts = curve.curves.flatMap((c) => c.getPoints(c instanceof THREE.LineCurve ? 1 : 28));
  swing.add(new THREE.Mesh(new THREE.LatheGeometry(pts.reverse(), 96), purple));

  const band = new THREE.Mesh(new THREE.TorusGeometry(374, 15, 20, 120), cream);
  band.rotation.x = Math.PI / 2;
  band.position.y = 104;
  swing.add(band);

  // Highlight stroke: follows the dome on its front-left side.
  const dome = curve.curves[0];
  const arc = Array.from({ length: 24 }, (_, i) => {
    const p = dome.getPoint(0.42 + (i / 23) * 0.4);
    const a = Math.PI * (0.79 + 0.03 * (i / 23));
    return new THREE.Vector3(Math.cos(a) * p.x, p.y, Math.sin(a) * p.x);
  });
  const path = new THREE.CatmullRomCurve3(arc);
  swing.add(new THREE.Mesh(new THREE.TubeGeometry(path, 40, 15, 14), cream));
  for (const end of [arc[0], arc[arc.length - 1]]) {
    const cap = new THREE.Mesh(new THREE.SphereGeometry(15, 16, 12), cream);
    cap.position.copy(end);
    swing.add(cap);
  }

  const knob = new THREE.Group();
  const stem = new THREE.Mesh(new THREE.CylinderGeometry(26, 26, 60, 24), cream);
  stem.position.y = 578;
  const kp = new THREE.CubicBezierCurve(
    new THREE.Vector2(0, 98),
    new THREE.Vector2(56, 98),
    new THREE.Vector2(99, 56),
    new THREE.Vector2(99, 0),
  );
  // Lathe profiles go bottom → top, so the faces point outwards.
  const button = new THREE.Mesh(
    new THREE.LatheGeometry(
      [new THREE.Vector2(0, -8), new THREE.Vector2(78, -16), new THREE.Vector2(94, -14), ...kp.getPoints(24).reverse()],
      64,
    ),
    purple,
  );
  button.position.y = 602;
  knob.add(stem, button);
  swing.add(knob);
  swing.position.y = -350;
  g.scale.setScalar(1 / 700); // 1 unit tall
  return { g, swing, knob, body: purple, detail: cream };
}

const shapeGeometry = (i: number): THREE.BufferGeometry => {
  switch (i % 5) {
    case 0:
      return new THREE.TorusGeometry(0.5, 0.07, 20, 64); // key ring
    case 1:
      return new THREE.TorusGeometry(0.55, 0.1, 20, 48, Math.PI * 0.6); // "aproxime" arc
    case 2:
      return new THREE.SphereGeometry(0.34, 32, 24);
    case 3:
      return new RoundedBoxGeometry(0.72, 0.95, 0.1, 5, 0.05); // display / tag
    default:
      return new THREE.CapsuleGeometry(0.12, 0.7, 10, 24);
  }
};

/** Rings a small desk bell with the Web Audio API (no file to download). */
let audio: AudioContext | null = null;
function ding() {
  try {
    audio ??= new AudioContext();
    const t = audio.currentTime;
    for (const [f, v, d] of [
      [2093, 0.09, 1.6],
      [4270, 0.045, 0.9],
      [6480, 0.02, 0.5],
    ]) {
      const o = audio.createOscillator();
      const a = audio.createGain();
      o.frequency.value = f;
      a.gain.setValueAtTime(v, t);
      a.gain.exponentialRampToValueAtTime(0.0001, t + d);
      o.connect(a).connect(audio.destination);
      o.start(t);
      o.stop(t + d);
    }
  } catch {
    /* no audio device — the bell still moves */
  }
}

export default function BellStage({ state, onReady }: { state: StageState; onReady: (ok: boolean) => void }) {
  const host = useRef<HTMLDivElement>(null);
  const live = useRef(state);
  live.current = state;

  useEffect(() => {
    const el = host.current!;
    let renderer: THREE.WebGLRenderer;
    try {
      renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
    } catch {
      onReady(false); // no WebGL → the scenes show the flat bell instead
      return;
    }
    const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
    renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
    renderer.toneMapping = THREE.NeutralToneMapping;
    el.appendChild(renderer.domElement);

    const scene = new THREE.Scene();
    const pmrem = new THREE.PMREMGenerator(renderer);
    scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
    scene.environmentIntensity = 0.75;
    const sun = new THREE.DirectionalLight('#fff', 1.6);
    sun.position.set(-3, 5, 6);
    scene.add(sun);

    const VIEW = 10; // world height at z = 0
    const camera = new THREE.PerspectiveCamera(28, 1, 0.1, 100);
    camera.position.z = VIEW / 2 / Math.tan((14 * Math.PI) / 180);
    let W = 1;
    let H = 1;
    let worldW = VIEW;
    const resize = () => {
      W = el.clientWidth || 1;
      H = el.clientHeight || 1;
      worldW = (VIEW * W) / H;
      renderer.setSize(W, H);
      camera.aspect = W / H;
      camera.updateProjectionMatrix();
    };
    resize();
    const ro = new ResizeObserver(resize);
    ro.observe(el);

    const bell = buildBell();
    bell.g.visible = false;
    scene.add(bell.g);
    let bellSize = 0;
    const tint = new THREE.Color();

    const shapes = Array.from({ length: COUNT }, (_, i) => {
      const mat = new THREE.MeshPhysicalMaterial({ roughness: 0.4, clearcoat: 0.4 });
      const mesh = new THREE.Mesh(shapeGeometry(i), mat);
      mesh.rotation.set(rand(i) * 6, rand(i + 40) * 6, rand(i + 80) * 6);
      scene.add(mesh);
      return {
        mesh,
        mat,
        vel: new THREE.Vector2(),
        spin: 0,
        size: 0.35 + rand(i + 9) * 0.65,
        scale: 0,
        color: new THREE.Color(),
        placed: false,
      };
    });

    /** Shapes stay around the edges, where the text isn't. */
    const home = (i: number, sceneNo: number, out: THREE.Vector2) => {
      const a = ((i + rand(sceneNo * 17 + i) * 0.8) / COUNT) * Math.PI * 2 + sceneNo * 0.9;
      // Along the frame of the screen (a rectangle, not an ellipse, which would cross the corners' content).
      const r = (0.92 + rand(sceneNo * 31 + i + 5) * 0.14) / Math.max(Math.abs(Math.cos(a)), Math.abs(Math.sin(a)));
      return out.set(Math.cos(a) * (worldW / 2) * r, Math.sin(a) * (VIEW / 2) * r);
    };

    const pointer = new THREE.Vector2(9, 9); // −1…1, outside until the mouse moves
    const world = new THREE.Vector2(99, 99);
    const onMove = (e: PointerEvent) => {
      pointer.set((e.clientX / W) * 2 - 1, 1 - (e.clientY / H) * 2);
      world.set((pointer.x * worldW) / 2, (pointer.y * VIEW) / 2);
    };
    let ringAt = -99;
    let amp = 0;
    const ray = new THREE.Raycaster();
    const clock = new THREE.Clock();
    const hitsBell = () => {
      if (!live.current.bell || Math.abs(pointer.x) > 1) return false;
      ray.setFromCamera(pointer, camera);
      return ray.intersectObject(bell.g, true).length > 0;
    };
    const onDown = (e: PointerEvent) => {
      onMove(e);
      if ((e.target as Element).closest('button, a, input, label, .pd-phone') || !hitsBell()) return;
      ringAt = clock.getElapsedTime();
      amp = 0.16;
      ding();
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerdown', onDown);

    const h = new THREE.Vector2();
    let raf = 0;
    let first = true;
    const frame = () => {
      raf = requestAnimationFrame(frame);
      const dt = Math.min(clock.getDelta(), 0.05);
      const t = clock.elapsedTime;
      const s = live.current;
      const ease = (k: number) => (calm ? 1 : 1 - Math.exp(-k * dt));

      // Bell
      const p = s.bell;
      bellSize += ((p ? p.size : 0) - bellSize) * ease(5);
      if (p) {
        const tx = p.x * worldW;
        const ty = p.y * VIEW;
        if (!bell.g.visible) bell.g.position.set(tx, ty, 0);
        bell.g.position.x += (tx - bell.g.position.x) * ease(4.5);
        bell.g.position.y += (ty - bell.g.position.y) * ease(4.5);
      }
      bell.g.visible = bellSize > 0.004;
      bell.g.scale.setScalar((bellSize * VIEW) / 700);
      // The logo is inverted on purple: cream bell, purple details.
      bell.body.color.lerp(tint.set(s.tone === 'purple' ? '#F6EDDE' : '#59529E'), ease(6));
      bell.detail.color.lerp(tint.set(s.tone === 'purple' ? '#59529E' : '#F6EDDE'), ease(6));
      const inside = Math.abs(pointer.x) <= 1 && !calm;
      const yaw = inside ? pointer.x * 0.35 : 0;
      const pitch = 0.16 - (inside ? pointer.y * 0.16 : 0);
      bell.g.rotation.y += (yaw - bell.g.rotation.y) * ease(4);
      bell.g.rotation.x += (pitch - bell.g.rotation.x) * ease(4);
      if (s.alarm && !calm && t - ringAt > 1.5) {
        ringAt = t;
        amp = 0.09;
      }
      const since = t - ringAt;
      bell.swing.rotation.z = calm ? 0 : Math.sin(since * 26) * amp * Math.exp(-since * 3.2);
      bell.knob.position.y = since < 0.16 ? -22 * Math.sin((since / 0.16) * Math.PI) : 0;

      // Loose shapes
      shapes.forEach((o, i) => {
        home(i, s.scene, h);
        const m = o.mesh;
        if (!o.placed) m.position.set(h.x * 1.5, h.y * 1.5, 0);
        if (calm) m.position.set(h.x, h.y, 0);
        else {
          const drift = Math.sin(t * 0.5 + i * 1.7) * 0.12;
          o.vel.x += (h.x - m.position.x) * 9 * dt;
          o.vel.y += (h.y + drift - m.position.y) * 9 * dt;
          const dx = m.position.x - world.x;
          const dy = m.position.y - world.y;
          const d = Math.hypot(dx, dy) || 1;
          if (d < 1.9) {
            const f = (1.9 - d) * 34 * dt;
            o.vel.x += (dx / d) * f;
            o.vel.y += (dy / d) * f;
            o.spin = Math.min(o.spin + f * 0.8, 5);
          }
          o.vel.multiplyScalar(Math.exp(-4.2 * dt));
          m.position.x += o.vel.x * dt;
          m.position.y += o.vel.y * dt;
          o.spin *= Math.exp(-1.4 * dt);
          m.rotation.x += (0.1 + o.spin + o.vel.length() * 0.25) * dt;
          m.rotation.y += (0.14 + o.spin * 0.7) * dt;
        }
        o.scale += ((s.shapes ? o.size * (W < H ? 0.6 : 1) : 0) - o.scale) * ease(5);
        m.scale.setScalar(o.scale);
        m.visible = o.scale > 0.01;
        o.color.set(SHAPE_COLORS[s.tone][i % 4]);
        if (o.placed) o.mat.color.lerp(o.color, ease(5));
        else o.mat.color.copy(o.color);
        o.placed = true;
      });
      renderer.render(scene, camera);
      if (first) {
        first = false;
        onReady(true);
      }
    };
    frame();
    const onVisibility = () => {
      cancelAnimationFrame(raf);
      if (!document.hidden) frame();
    };
    document.addEventListener('visibilitychange', onVisibility);

    return () => {
      cancelAnimationFrame(raf);
      ro.disconnect();
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerdown', onDown);
      document.removeEventListener('visibilitychange', onVisibility);
      scene.traverse((o) => {
        if (!(o instanceof THREE.Mesh)) return;
        o.geometry.dispose();
        (o.material as THREE.Material).dispose();
      });
      pmrem.dispose();
      renderer.dispose();
      renderer.domElement.remove();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  return <div className="pd-gl" ref={host} aria-hidden />;
}
