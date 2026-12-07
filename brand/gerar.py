#!/usr/bin/env python3
"""Gera a identidade visual do Hotel Guia em SVG (texto convertido em curvas, pronto para gráfica).

Uso:
  python3 brand/gerar.py                                   # logos, ícones e artes padrão
  python3 brand/gerar.py --hotel vale-sereno --nome "Pousada Vale Sereno"
                                                           # bottom + acrílico personalizados (QR do hotel)

Depois rode `node brand/exportar.mjs` para gerar PNG e PDF a partir dos SVG.
Requer: pip install fonttools brotli qrcode
"""

import argparse
import math
import os
import re
import unicodedata

import qrcode
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

HERE = os.path.dirname(os.path.abspath(__file__))
FONTS = os.path.join(HERE, 'fontes')

# ── Paleta ────────────────────────────────────────────────────────────────
PLUM = '#914E56'  # Almost Plum — acento
EGGPLANT = '#4D303F'  # Eggplant — cor principal da marca
BLUEBERRY = '#2F2A35'  # Blueberry — textos e fundos escuros
LEMON = '#E6D389'  # Lemon Tart — destaque / símbolo
EGG = '#F8E8CC'  # Egg White — fundo claro

DOMAIN = 'hotelguia.com.br'


# ── Texto → curvas ────────────────────────────────────────────────────────
class Font:
    def __init__(self, file):
        f = TTFont(os.path.join(FONTS, file))
        self.gs = f.getGlyphSet()
        self.cmap = f.getBestCmap()
        self.upm = f['head'].unitsPerEm
        self.hmtx = f['hmtx']
        os2 = f['OS/2']
        self.cap = getattr(os2, 'sCapHeight', 0.7 * self.upm) / self.upm
        self.xh = getattr(os2, 'sxHeight', 0.5 * self.upm) / self.upm

    def _g(self, ch):
        return self.cmap[ord(ch)]

    def adv(self, ch, size):
        return self.hmtx[self._g(ch)][0] * size / self.upm

    def width(self, text, size, track=0.0):
        return sum(self.adv(c, size) for c in text) + track * size * (len(text) - 1)

    def _draw(self, ch, matrix):
        pen = SVGPathPen(self.gs)
        self.gs[self._g(ch)].draw(TransformPen(pen, matrix))
        return pen.getCommands()

    def line(self, text, size, x, y, anchor='start', track=0.0):
        """Texto reto; (x, y) é a linha de base."""
        w = self.width(text, size, track)
        x -= {'start': 0, 'middle': w / 2, 'end': w}[anchor]
        s = size / self.upm
        out = []
        for c in text:
            out.append(self._draw(c, (s, 0, 0, -s, x, y)))
            x += self.adv(c, size) + track * size
        return ' '.join(out)

    def arc(self, text, size, cx, cy, r, where='top', track=0.0):
        """Texto em arco centralizado no topo (lendo por fora) ou embaixo (lendo por dentro).
        r é o raio da linha de base."""
        s = size / self.upm
        total = self.width(text, size, track)
        cursor = 0.0
        out = []
        for c in text:
            a = self.adv(c, size)
            mid = cursor + a / 2
            if where == 'top':
                t = (mid - total / 2) / r
                px, py = cx + r * math.sin(t), cy - r * math.cos(t)
            else:
                t = (total / 2 - mid) / r
                px, py = cx - r * math.sin(t), cy + r * math.cos(t)
            co, si = math.cos(t), math.sin(t)
            m = (co * s, si * s, si * s, -co * s, px - co * a / 2, py - si * a / 2)
            out.append(self._draw(c, m))
            cursor += a + track * size
        return ' '.join(out)


LIGHT = Font('outfit-latin-300-normal.woff2')
REG = Font('outfit-latin-400-normal.woff2')
MED = Font('outfit-latin-500-normal.woff2')
SEMI = Font('outfit-latin-600-normal.woff2')
SERIF = Font('cormorant-garamond-latin-500-italic.woff2')


# ── Símbolo: alfinete de mapa (guia) com buraco de fechadura (hotel) ──────
# Desenhado numa grade de 100 × 120.
PIN = 'M50 116C40 100 12 80 12 46A38 38 0 1 1 88 46C88 80 60 100 50 116Z'
KEYHOLE = 'M45.5 49.49A10.5 10.5 0 1 1 54.5 49.49L57 66Q57.3 68 55.3 68L44.7 68Q42.7 68 43 66Z'


def symbol(fill, x=0, y=0, h=120, hole=None):
    """Alfinete com fechadura vazada. Se `hole` for dado, pinta a fechadura (para fundos com imagem)."""
    k = h / 120
    t = f'translate({x:.3f} {y:.3f}) scale({k:.5f})'
    g = f'<path transform="{t}" fill="{fill}" fill-rule="evenodd" d="{PIN}{KEYHOLE}"/>'
    if hole:
        g += f'<path transform="{t}" fill="{hole}" d="{KEYHOLE}"/>'
    return g


def svg(w, h, body, unit=''):
    size = f'width="{w}{unit}" height="{h}{unit}" ' if unit else ''
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" {size}viewBox="0 0 {w} {h}">\n{body}\n</svg>\n'
    )


def write(rel, content):
    path = os.path.join(HERE, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(content)
    print('  ', rel)


# ── Logos ─────────────────────────────────────────────────────────────────
def wordmark(x, y, size, c1, c2):
    """"hotel guia" em minúsculas: 'hotel' leve + 'guia' seminegrito. (x, y) = linha de base."""
    a = LIGHT.line('hotel', size, x, y, track=-0.01)
    x2 = x + LIGHT.width('hotel', size, -0.01) + size * 0.22
    b = SEMI.line('guia', size, x2, y, track=-0.01)
    w = x2 + SEMI.width('guia', size, -0.01) - x
    return f'<path fill="{c1}" d="{a}"/><path fill="{c2}" d="{b}"/>', w


def logos():
    variants = {
        # nome: (fundo, símbolo, 'hotel', 'guia')
        'claro': (None, EGGPLANT, BLUEBERRY, PLUM),
        'escuro': (None, LEMON, EGG, LEMON),
        'mono-escuro': (None, BLUEBERRY, BLUEBERRY, BLUEBERRY),
        'mono-claro': (None, EGG, EGG, EGG),
    }
    for name, (_, cs, c1, c2) in variants.items():
        # Horizontal
        size = 72
        wm, w = wordmark(0, 0, size, c1, c2)
        sh = 96
        pad = 0
        sw = sh * 100 / 120
        gap = 22
        total_w = sw + gap + w
        base = sh * 0.66 + size * REG.xh / 2  # alinha a altura-x com o centro da cabeça do alfinete
        body = symbol(cs, 0, 0, sh) + f'<g transform="translate({sw + gap:.2f} {base:.2f})">{wm}</g>'
        write(f'logo/logo-horizontal-{name}.svg', svg(round(total_w + pad, 1), sh, body))

        # Vertical
        wm2, w2 = wordmark(0, 0, size, c1, c2)
        sh2 = 150
        sw2 = sh2 * 100 / 120
        W = max(w2, sw2)
        body = symbol(cs, (W - sw2) / 2, 0, sh2) + (
            f'<g transform="translate({(W - w2) / 2:.2f} {sh2 + 30 + size * 0.72:.2f})">{wm2}</g>'
        )
        write(f'logo/logo-vertical-{name}.svg', svg(round(W, 1), round(sh2 + 30 + size * 0.95, 1), body))

        # Só o símbolo
        write(f'logo/simbolo-{name}.svg', svg(100, 120, symbol(cs)))


def icons():
    # Ícone de app: quadrado com cantos arredondados (o sistema aplica a máscara no iOS/Android).
    def app(bg, fg, rounded=True):
        rx = 224 if rounded else 0
        return svg(1024, 1024, f'<rect width="1024" height="1024" rx="{rx}" fill="{bg}"/>' + symbol(fg, 512 - 270, 512 - 324 + 20, 648))

    write('icone/icone-app.svg', app(EGGPLANT, LEMON))
    write('icone/icone-app-quadrado.svg', app(EGGPLANT, LEMON, rounded=False))  # para iOS / lojas
    write('icone/icone-app-claro.svg', app(EGG, EGGPLANT))
    write('icone/icone-app-blueberry.svg', app(BLUEBERRY, LEMON))
    # Favicon: em 16–32 px o alfinete precisa ocupar quase todo o espaço.
    write(
        'icone/favicon.svg',
        svg(64, 64, f'<rect width="64" height="64" rx="14" fill="{EGGPLANT}"/>' + symbol(LEMON, 32 - 22.5, 5, 54)),
    )


# ── Peças de impressão ────────────────────────────────────────────────────
def nfc_waves(cx, cy, scale, color, sw=1.0):
    """Três ondas de aproximação (símbolo universal de pagamento/leitura por aproximação)."""
    out = []
    for r in (3.2, 5.6, 8.0):
        r *= scale
        a = math.radians(40)
        sx, sy = cx + r * math.cos(-a), cy + r * math.sin(-a)
        ex, ey = cx + r * math.cos(a), cy + r * math.sin(a)
        out.append(
            f'<path d="M{sx:.3f} {sy:.3f}A{r:.3f} {r:.3f} 0 0 1 {ex:.3f} {ey:.3f}" fill="none" '
            f'stroke="{color}" stroke-width="{sw * scale:.3f}" stroke-linecap="round"/>'
        )
    return ''.join(out)


def phone_tap(cx, cy, k, color, waves):
    """Celular com ondas — pictograma 'aproxime'. (cx, cy) = centro do celular; k = altura em mm / 20."""
    w, h = 10 * k, 18 * k
    x, y = cx - w / 2, cy - h / 2
    return (
        f'<rect x="{x:.3f}" y="{y:.3f}" width="{w:.3f}" height="{h:.3f}" rx="{2.2 * k:.3f}" fill="none" '
        f'stroke="{color}" stroke-width="{1.1 * k:.3f}"/>'
        f'<rect x="{cx - 1.8 * k:.3f}" y="{y + h - 2.6 * k:.3f}" width="{3.6 * k:.3f}" height="{0.9 * k:.3f}" '
        f'rx="{0.45 * k:.3f}" fill="{color}"/>'
        + nfc_waves(cx + w / 2 + 1.2 * k, cy, k, waves, 1.1)
    )


def slugify(s):
    s = unicodedata.normalize('NFD', s).encode('ascii', 'ignore').decode()
    return re.sub(r'[^a-z0-9]+', '-', s.lower()).strip('-')


def bottom(hotel_name=None, slug=None):
    """Botton 58 mm. Arte com 70 mm de diâmetro (6 mm de dobra por trás), área segura de 48 mm."""
    D, FIN, SAFE = 70, 58, 48
    c = D / 2
    top_text = (hotel_name or 'Guia do Hóspede').upper()
    # Ajusta o tamanho do texto superior para caber em ~150° do arco.
    r_top = 20.6
    size_top = 3.3
    while SEMI.width(top_text, size_top, 0.16) > r_top * math.radians(150) and size_top > 2.2:
        size_top -= 0.1

    body = [
        f'<circle cx="{c}" cy="{c}" r="{c}" fill="{EGGPLANT}"/>',
        # anéis de "aproximação" em plum, discretos
        *[
            f'<circle cx="{c}" cy="{c}" r="{r}" fill="none" stroke="{PLUM}" stroke-width="0.6" opacity="{o}"/>'
            for r, o in ((13.4, 0.9), (16.4, 0.6), (26.5, 0.5), (31, 0.4))
        ],
        f'<circle cx="{c}" cy="{c}" r="11.2" fill="{BLUEBERRY}" opacity="0.35"/>',
        symbol(LEMON, c - 7.9, c - 11.9, 19),
        f'<path fill="{EGG}" d="{SEMI.arc(top_text, size_top, c, c, r_top, "top", 0.16)}"/>',
        f'<path fill="{LEMON}" d="{MED.arc("APROXIME O CELULAR", 2.6, c, c, 21.4, "bottom", 0.14)}"/>',
        # pontinhos separadores nas laterais
        f'<circle cx="{c - 20.6}" cy="{c + 4.2}" r="0.65" fill="{LEMON}"/>',
        f'<circle cx="{c + 20.6}" cy="{c + 4.2}" r="0.65" fill="{LEMON}"/>',
    ]
    art = svg(D, D, '\n'.join(body), 'mm')

    guides = '\n'.join(body) + (
        f'<circle cx="{c}" cy="{c}" r="{c - 0.1}" fill="none" stroke="#e0218a" stroke-width="0.2"/>'
        f'<circle cx="{c}" cy="{c}" r="{FIN / 2}" fill="none" stroke="#00a3e0" stroke-width="0.2" stroke-dasharray="1 1"/>'
        f'<circle cx="{c}" cy="{c}" r="{SAFE / 2}" fill="none" stroke="#3fbf5f" stroke-width="0.2" stroke-dasharray="0.6 0.6"/>'
    )
    return art, svg(D, D, guides, 'mm')


def qr_path(data, x, y, size):
    q = qrcode.QRCode(border=0, error_correction=qrcode.constants.ERROR_CORRECT_M)
    q.add_data(data)
    q.make(fit=True)
    m = q.get_matrix()
    n = len(m)
    cell = size / n
    d = []
    for j, row in enumerate(m):
        i = 0
        while i < n:
            if row[i]:
                k = i
                while k < n and row[k]:
                    k += 1
                d.append(f'M{x + i * cell:.3f} {y + j * cell:.3f}h{(k - i) * cell:.3f}v{cell:.3f}h{-(k - i) * cell:.3f}z')
                i = k
            else:
                i += 1
    return ''.join(d)


def acrilico(hotel_name=None, slug=None):
    """Display de mesa em acrílico 10 × 15 cm (vertical). Arte com 3 mm de sangria → 106 × 156 mm."""
    B = 3
    W, H = 100 + 2 * B, 150 + 2 * B
    cx = W / 2
    url = f'https://{DOMAIN}/{slug}' if slug else f'https://{DOMAIN}'
    title_top = hotel_name or 'Boas-vindas'

    size_name = 7.0
    while MED.width(title_top, size_name) > 84 and size_name > 4:
        size_name -= 0.2

    nfc_y = 77  # centro da zona NFC (onde vai a etiqueta, por trás do acrílico)
    qr_s = 22
    qr_x, qr_y = cx - qr_s / 2, 111

    body = [
        f'<rect width="{W}" height="{H}" fill="{EGG}"/>',
        # faixa superior
        f'<rect width="{W}" height="{B + 30}" fill="{EGGPLANT}"/>',
        symbol(LEMON, cx - 4.6, B + 6, 11),
        f'<path fill="{EGG}" d="{MED.line(title_top, size_name, cx, B + 25.5, "middle", 0.01)}"/>',
        # chamada
        f'<path fill="{BLUEBERRY}" d="{SERIF.line("Seu guia do hotel,", 8.6, cx, B + 42, "middle")}"/>',
        f'<path fill="{PLUM}" d="{SERIF.line("na palma da mão.", 8.6, cx, B + 50.5, "middle")}"/>',
        # zona NFC
        f'<circle cx="{cx}" cy="{nfc_y}" r="13" fill="{EGGPLANT}"/>',
        f'<circle cx="{cx}" cy="{nfc_y}" r="15.8" fill="none" stroke="{PLUM}" stroke-width="0.5" opacity="0.7"/>',
        f'<circle cx="{cx}" cy="{nfc_y}" r="18.5" fill="none" stroke="{PLUM}" stroke-width="0.5" opacity="0.4"/>',
        phone_tap(cx - 2.3, nfc_y, 0.7, EGG, LEMON),
        f'<path fill="{BLUEBERRY}" d="{SEMI.line("APROXIME O CELULAR AQUI", 3.4, cx, nfc_y + 24.5, "middle", 0.12)}"/>',
        # divisor "ou"
        f'<path d="M{cx - 30} {nfc_y + 29.2}H{cx - 5}M{cx + 5} {nfc_y + 29.2}H{cx + 30}" stroke="{PLUM}" stroke-width="0.3" opacity="0.6"/>',
        f'<path fill="{PLUM}" d="{REG.line("ou", 3.2, cx, nfc_y + 30.3, "middle")}"/>',
        # QR
        f'<rect x="{qr_x - 2.5}" y="{qr_y - 2.5}" width="{qr_s + 5}" height="{qr_s + 5}" rx="2.5" fill="#fff"/>',
        f'<path fill="{BLUEBERRY}" d="{qr_path(url, qr_x, qr_y, qr_s)}"/>',
        f'<path fill="{BLUEBERRY}" d="{REG.line("aponte a câmera para o código", 3.0, cx, qr_y + qr_s + 6.6, "middle", 0.02)}"/>',
        # rodapé
        f'<rect y="{H - B - 11}" width="{W}" height="{B + 11}" fill="{BLUEBERRY}"/>',
    ]
    foot_size = 3.4
    wm, ww = wordmark(0, 0, foot_size, EGG, LEMON)
    sh = 5.2
    sw = sh * 100 / 120
    dom = REG.width(DOMAIN, 2.6)
    group_w = sw + 1.6 + ww + 3 + dom
    gx = cx - group_w / 2
    by = H - B - 5.2
    body += [
        symbol(LEMON, gx, by - 4.3, sh),
        f'<g transform="translate({gx + sw + 1.6:.3f} {by:.3f})">{wm}</g>',
        f'<path fill="{EGG}" opacity="0.6" d="{REG.line(DOMAIN, 2.6, gx + sw + 1.6 + ww + 3, by, "start")}"/>',
    ]
    art = svg(W, H, '\n'.join(body), 'mm')
    guides = '\n'.join(body) + (
        f'<rect x="0.1" y="0.1" width="{W - 0.2}" height="{H - 0.2}" fill="none" stroke="#e0218a" stroke-width="0.2"/>'
        f'<rect x="{B}" y="{B}" width="100" height="150" fill="none" stroke="#00a3e0" stroke-width="0.25" stroke-dasharray="1 1"/>'
        f'<rect x="{B + 5}" y="{B + 5}" width="90" height="140" fill="none" stroke="#3fbf5f" stroke-width="0.2" stroke-dasharray="0.6 0.6"/>'
        f'<circle cx="{cx}" cy="{nfc_y}" r="11" fill="none" stroke="#e0218a" stroke-width="0.25" stroke-dasharray="0.8 0.6"/>'
    )
    return art, svg(W, H, guides, 'mm')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--hotel', help='id do hotel na URL (ex.: vale-sereno)')
    ap.add_argument('--nome', help='nome do hotel como aparece na arte')
    a = ap.parse_args()

    if a.hotel or a.nome:
        slug = a.hotel or slugify(a.nome)
        print(f'Artes personalizadas para {slug}:')
        art, g = bottom(a.nome, slug)
        write(f'impressao/hoteis/{slug}/bottom-58mm.svg', art)
        write(f'impressao/hoteis/{slug}/bottom-58mm-guias.svg', g)
        art, g = acrilico(a.nome, slug)
        write(f'impressao/hoteis/{slug}/acrilico-10x15.svg', art)
        write(f'impressao/hoteis/{slug}/acrilico-10x15-guias.svg', g)
        return

    print('Logos, ícones e artes padrão:')
    logos()
    icons()
    art, g = bottom()
    write('impressao/bottom-58mm.svg', art)
    write('impressao/bottom-58mm-guias.svg', g)
    art, g = acrilico()
    write('impressao/acrilico-10x15.svg', art)
    write('impressao/acrilico-10x15-guias.svg', g)


if __name__ == '__main__':
    main()
