// Exporta os SVG de brand/ para PNG (logos/ícones) e PDF vetorial (peças de impressão).
// Uso: node brand/exportar.mjs   (requer Playwright com Chromium)
import { createRequire } from 'node:module';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const { chromium } = createRequire(import.meta.url)('playwright');

function walk(dir) {
  return readdirSync(dir).flatMap((f) => {
    const p = join(dir, f);
    return statSync(p).isDirectory() ? walk(p) : p.endsWith('.svg') ? [p] : [];
  });
}

const size = (svg) => {
  const [, , w, h] = svg
    .match(/viewBox="([^"]+)"/)[1]
    .split(/\s+/)
    .map(Number);
  return { w, h };
};

const browser = await chromium.launch();
const page = await browser.newPage();

const all = walk(join(HERE, 'conceitos'));

// Logos: PNG com fundo transparente (1200 px de largura; símbolo 600 px).
for (const file of all.filter((f) => f.includes('/logo/'))) {
  const svg = readFileSync(file, 'utf8');
  const { w, h } = size(svg);
  const W = file.includes('simbolo') ? 600 : 1200;
  const H = Math.round((W * h) / w);
  await page.setViewportSize({ width: W, height: H });
  await page.setContent(`<style>html,body{margin:0;background:transparent}svg{display:block;width:${W}px;height:${H}px}</style>${svg}`);
  await page.screenshot({ path: file.replace(/\.svg$/, '.png'), omitBackground: true });
}

// Ícones: tamanhos usuais de app/web.
const iconSizes = { 'icone-app': [1024, 512, 192, 180], 'icone-app-quadrado': [1024], favicon: [32, 48] };
for (const file of all.filter((f) => f.includes('/icone/'))) {
  const name = file
    .split('/')
    .pop()
    .replace(/\.svg$/, '');
  const svg = readFileSync(file, 'utf8');
  for (const s of iconSizes[name] ?? [512]) {
    await page.setViewportSize({ width: s, height: s });
    await page.setContent(`<style>html,body{margin:0;background:transparent}svg{display:block;width:${s}px;height:${s}px}</style>${svg}`);
    await page.screenshot({ path: file.replace(/\.svg$/, `-${s}.png`), omitBackground: true });
  }
}

// Impressão: PDF vetorial no tamanho real (mm) + PNG 300 dpi.
for (const file of all.filter((f) => f.includes('/impressao/'))) {
  const svg = readFileSync(file, 'utf8');
  const { w, h } = size(svg);
  const css = `@page{size:${w}mm ${h}mm;margin:0}html,body{margin:0}svg{display:block;width:${w}mm;height:${h}mm}`;
  await page.setContent(`<style>${css}</style>${svg}`);
  await page.pdf({ path: file.replace(/\.svg$/, '.pdf'), width: `${w}mm`, height: `${h}mm`, printBackground: true });
  const px = (mm) => Math.round((mm / 25.4) * 300);
  await page.setViewportSize({ width: px(w), height: px(h) });
  await page.setContent(`<style>html,body{margin:0}svg{display:block;width:${px(w)}px;height:${px(h)}px}</style>${svg}`);
  await page.screenshot({ path: file.replace(/\.svg$/, '.png'), omitBackground: true });
}

await browser.close();
console.log('ok');
