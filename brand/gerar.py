#!/usr/bin/env python3
"""Gera a identidade visual do Hotel Guia em SVG (texto convertido em curvas, pronto para gráfica).

Há quatro conceitos de marca (pasta brand/conceitos/<conceito>/):
  chave    alfinete de mapa com buraco de fechadura + "hotel guia" em Outfit
  sineta   sineta de balcão com carinha (olhos) + "hotelguia" arredondado (Fredoka) + "o que vai ser hoje?"
  sino     "hotelguia" serifado (DM Serif Display) com o pingo do i virando sino de recepção
  hibrido  a sineta com carinha com a tipografia do sino (pingo do i normal)

Uso:
  python3 brand/gerar.py                       # todos os conceitos: logos, ícones e artes padrão
  python3 brand/gerar.py --conceito sineta     # só um conceito
  python3 brand/gerar.py --conceito sineta --hotel vale-sereno --nome "Pousada Vale Sereno"
                                               # botton + acrílico personalizados (QR do hotel)

Depois rode `node brand/exportar.mjs` para gerar PNG e PDF a partir dos SVG.
Requer: pip install fonttools brotli qrcode uharfbuzz
"""

import argparse
import io
import math
import os
import re
import unicodedata

import qrcode
import uharfbuzz as hb
from fontTools.pens.boundsPen import BoundsPen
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


# ── Texto → curvas (com kerning via HarfBuzz) ─────────────────────────────
class Font:
    def __init__(self, file):
        f = TTFont(os.path.join(FONTS, file))
        self.gs = f.getGlyphSet()
        self.cmap = f.getBestCmap()
        self.order = f.getGlyphOrder()
        self.upm = f['head'].unitsPerEm
        self.hmtx = f['hmtx']
        os2 = f['OS/2']
        self.cap = getattr(os2, 'sCapHeight', 0.7 * self.upm) / self.upm
        self.xh = getattr(os2, 'sxHeight', 0.5 * self.upm) / self.upm
        f.flavor = None
        buf = io.BytesIO()
        f.save(buf)
        self.hb = hb.Font(hb.Face(buf.getvalue()))

    def layout(self, text, size, track=0.0):
        """[(glifo, x)] e largura total, com kerning da fonte."""
        b = hb.Buffer()
        b.add_str(text)
        b.guess_segment_properties()
        hb.shape(self.hb, b, {'kern': True, 'liga': False})
        s = size / self.upm
        out, x = [], 0.0
        for info, pos in zip(b.glyph_infos, b.glyph_positions):
            out.append((self.order[info.codepoint], x + pos.x_offset * s))
            x += pos.x_advance * s + track * size
        return out, x - track * size

    def width(self, text, size, track=0.0):
        return self.layout(text, size, track)[1]

    def adv(self, ch, size):
        return self.hmtx[self.cmap[ord(ch)]][0] * size / self.upm

    def bounds(self, glyph, size):
        p = BoundsPen(self.gs)
        self.gs[glyph].draw(p)
        s = size / self.upm
        return tuple(v * s for v in p.bounds)

    def _draw(self, glyph, matrix):
        pen = SVGPathPen(self.gs)
        self.gs[glyph].draw(TransformPen(pen, matrix))
        return pen.getCommands()

    def line(self, text, size, x, y, anchor='start', track=0.0):
        """Texto reto; (x, y) é a linha de base."""
        glyphs, w = self.layout(text, size, track)
        x -= {'start': 0, 'middle': w / 2, 'end': w}[anchor]
        s = size / self.upm
        return ' '.join(self._draw(g, (s, 0, 0, -s, x + gx, y)) for g, gx in glyphs)

    def arc(self, text, size, cx, cy, r, where='top', track=0.0):
        """Texto em arco centralizado no topo (lendo por fora) ou embaixo (lendo por dentro).
        r é o raio da linha de base."""
        s = size / self.upm
        total = sum(self.adv(c, size) for c in text) + track * size * (len(text) - 1)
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
            out.append(self._draw(self.cmap[ord(c)], m))
            cursor += a + track * size
        return ' '.join(out)


LIGHT = Font('outfit-latin-300-normal.woff2')
REG = Font('outfit-latin-400-normal.woff2')
MED = Font('outfit-latin-500-normal.woff2')
SEMI = Font('outfit-latin-600-normal.woff2')
CORMORANT = Font('cormorant-garamond-latin-500-italic.woff2')
FREDOKA = Font('fredoka-latin-600-normal.woff2')
FREDOKA_MED = Font('fredoka-latin-500-normal.woff2')
DMSERIF = Font('dm-serif-display-latin-400-normal.woff2')


def p(fill, d, extra=''):
    return f'<path fill="{fill}" {extra}d="{d}"/>'


def svg(w, h, body, unit=''):
    size = f'width="{w}{unit}" height="{h}{unit}" ' if unit else ''
    return f'<svg xmlns="http://www.w3.org/2000/svg" {size}viewBox="0 0 {w:g} {h:g}">\n{body}\n</svg>\n'


def write(rel, content):
    path = os.path.join(HERE, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(content)
    print('  ', rel)


# Paletas de aplicação: claro (sobre Egg White) e escuro (sobre Blueberry/Eggplant).
LIGHT_PAL = dict(bg=EGG, text=BLUEBERRY, accent=PLUM, main=EGGPLANT, base=BLUEBERRY, eye='#FFFFFF', pupil=BLUEBERRY)
DARK_PAL = dict(bg=BLUEBERRY, text=EGG, accent=LEMON, main=LEMON, base=EGG, eye=EGG, pupil=BLUEBERRY)


# ── Símbolos ──────────────────────────────────────────────────────────────
def _place(x, y, h, grid_h, body):
    k = h / grid_h
    return f'<g transform="translate({x:.3f} {y:.3f}) scale({k:.5f})">{body}</g>'


# Alfinete com buraco de fechadura (grade 100 × 120)
PIN = 'M50 116C40 100 12 80 12 46A38 38 0 1 1 88 46C88 80 60 100 50 116Z'
KEYHOLE = 'M45.5 49.49A10.5 10.5 0 1 1 54.5 49.49L57 66Q57.3 68 55.3 68L44.7 68Q42.7 68 43 66Z'


def sym_chave(x, y, h, c):
    return _place(x, y, h, 120, p(c['main'], PIN + KEYHOLE, 'fill-rule="evenodd" '))


# Sineta de balcão com carinha: olhos na cúpula + "ding" saindo do botão (grade 120 × 90)
def sym_sineta(x, y, h, c):
    m = c['main']
    ding = ''.join(
        f'<path d="{d}" fill="none" stroke="{m}" stroke-width="4" stroke-linecap="round"/>'
        for d in ('M38 13L44 19', 'M33 24L41 26', 'M82 13L76 19', 'M87 24L79 26')
    )
    eyes = ''.join(
        f'<circle cx="{ex}" cy="57" r="7.6" fill="{c["eye"]}"/><circle cx="{ex + 0.6}" cy="55.4" r="3.9" fill="{c["pupil"]}"/>'
        for ex in (49, 71)
    )
    body = (
        ding
        + f'<ellipse cx="60" cy="13" rx="9" ry="4.2" fill="{m}"/>'
        + f'<rect x="57" y="14" width="6" height="11" fill="{m}"/>'
        + f'<path fill="{m}" d="M20 75A40 42 0 0 1 100 75Z"/>'
        + f'<path d="M30 58A30 30 0 0 1 42 40" fill="none" stroke="{c["eye"]}" stroke-width="4" stroke-linecap="round" opacity="0.5"/>'
        + eyes
        + f'<rect x="6" y="78" width="108" height="9" rx="4.5" fill="{c["base"]}"/>'
    )
    return _place(x, y, h, 90, body)


# Sino de balcão / campainha de recepção (grade 100 × 72)
def bell_body(fill):
    return (
        f'<circle cx="50" cy="9" r="6.5" fill="{fill}"/>'
        f'<rect x="47.2" y="13" width="5.6" height="7" fill="{fill}"/>'
        + p(fill, 'M13 58A37 39 0 0 1 87 58Z')
        + f'<rect x="4" y="60.5" width="92" height="8" rx="4" fill="{fill}"/>'
    )


def sym_sino(x, y, h, c):
    return _place(x, y, h, 72, bell_body(c['main']))


# ── Nomes (wordmarks) ─────────────────────────────────────────────────────
def name_chave(x, y, size, c):
    """"hotel guia": 'hotel' leve + 'guia' seminegrito (Outfit)."""
    a = LIGHT.line('hotel', size, x, y, track=-0.01)
    x2 = x + LIGHT.width('hotel', size, -0.01) + size * 0.22
    b = SEMI.line('guia', size, x2, y, track=-0.01)
    return p(c['text'], a) + p(c['accent'], b), x2 + SEMI.width('guia', size, -0.01) - x


def name_fredoka(x, y, size, c):
    return p(c['text'], FREDOKA.line('hotelguia', size, x, y, track=-0.015)), FREDOKA.width('hotelguia', size, -0.015)


def name_serif(x, y, size, c, bell=False):
    """"hotelguia" em DM Serif Display. Com bell=True, o pingo do i vira um sino de recepção."""
    tr = -0.02
    if not bell:
        return p(c['text'], DMSERIF.line('hotelguia', size, x, y, track=tr)), DMSERIF.width('hotelguia', size, tr)
    text = 'hotelguıa'
    glyphs, w = DMSERIF.layout(text, size, tr)
    body = p(c['text'], DMSERIF.line(text, size, x, y, track=tr))
    g, gx = glyphs[7]
    x0, _, x1, y1 = DMSERIF.bounds(g, size)
    bw = size * 0.34
    bh = bw * 72 / 100
    bx = x + gx + (x0 + x1) / 2 - bw / 2
    by = y - y1 - size * 0.075 - bh
    return body + sym_sino(bx, by, bh, dict(main=c['accent'])), w


# ── Conceitos ─────────────────────────────────────────────────────────────
class Concept:
    key = ''
    title = ''
    aspect = 1.0  # largura / altura do símbolo
    optical_dy = 0.0  # ajuste vertical do símbolo dentro de círculos (fração da altura)
    sub = None  # (texto, fonte, tamanho relativo, tracking)

    def symbol(self, x, y, h, c):
        raise NotImplementedError

    def name(self, x, y, size, c):
        raise NotImplementedError

    def name_size(self):
        return 72

    # Logo principal: símbolo à esquerda, nome (+ subtítulo) à direita.
    def logo_horizontal(self, c):
        size = self.name_size()
        nm, w = self.name(0, 0, size, c)
        top = -size * 0.76  # altura das ascendentes
        bottom = 0.0
        sub = ''
        if self.sub:
            text, font, rel, tr = self.sub
            sub_size = size * rel
            sub_y = size * (0.5 if rel > 0.3 else 0.62)
            sub = p(c['text'], font.line(text, sub_size, 0, sub_y, track=tr), 'opacity="0.85" ')
            w = max(w, font.width(text, sub_size, tr))
            bottom = sub_y + sub_size * 0.3
        else:
            bottom = size * 0.2
        block_h = bottom - top
        sh = max(block_h * 1.12, size * 1.4) if self.sub else size * 1.33
        sw = sh * self.aspect
        gap = size * 0.32
        H = max(sh, block_h)
        ty = (H - block_h) / 2 - top
        if not self.sub:  # alinha a altura-x ao centro da cabeça do alfinete
            ty = sh * 0.66 + size * REG.xh / 2
            H = sh
        body = self.symbol(0, (H - sh) / 2, sh, c) + f'<g transform="translate({sw + gap:.2f} {ty:.2f})">{nm}{sub}</g>'
        return body, sw + gap + w, H

    # Logo vertical: símbolo em cima, nome e subtítulo centralizados embaixo.
    def logo_vertical(self, c):
        size = self.name_size()
        nm, w = self.name(0, 0, size, c)
        sh = size * (2.0 if self.aspect < 1 else 1.35)
        sw = sh * self.aspect
        W = max(w, sw)
        parts = [self.symbol((W - sw) / 2, 0, sh, c)]
        base = sh + size * 0.32 + size * 0.74
        parts.append(f'<g transform="translate({(W - w) / 2:.2f} {base:.2f})">{nm}</g>')
        H = base + size * 0.24
        if self.sub:
            text, font, rel, tr = self.sub
            ss = size * rel
            sy = base + size * (0.55 if rel > 0.3 else 0.62)
            parts.append(p(c['text'], font.line(text, ss, W / 2, sy, 'middle', tr), 'opacity="0.85" '))
            H = sy + ss * 0.4
        return ''.join(parts), W, H

    # Ícone de app (1024 × 1024)
    icon_bg = EGGPLANT
    icon_pal = dict(main=LEMON, base=EGG, eye=EGG, pupil=BLUEBERRY)
    icon_fill = 0.62  # fração do lado ocupada pelo símbolo (largura)

    def icon(self, size=1024, rx=224, fill=None):
        fill = fill or self.icon_fill
        sw = size * fill
        sh = sw / self.aspect
        if sh > size * 0.66:
            sh = size * 0.66
            sw = sh * self.aspect
        y = (size - sh) / 2 + self.optical_dy * sh
        return svg(size, size, f'<rect width="{size}" height="{size}" rx="{rx}" fill="{self.icon_bg}"/>' + self.symbol((size - sw) / 2, y, sh, self.icon_pal))

    # Impressão
    print_bg = EGGPLANT
    print_ring = PLUM
    print_sym = dict(main=LEMON, base=EGG, eye=EGG, pupil=BLUEBERRY)
    arc_font = SEMI
    headline = ((CORMORANT, 'Seu guia do hotel,', BLUEBERRY, 8.6), (CORMORANT, 'na palma da mão.', PLUM, 8.6))
    footer_symbol = True
    footer_size = 3.4


class Chave(Concept):
    key, title = 'chave', 'Chave no mapa'
    aspect = 100 / 120
    optical_dy = -0.12
    symbol = staticmethod(sym_chave)
    name = staticmethod(name_chave)


class Sineta(Concept):
    key, title = 'sineta', 'Sineta com carinha'
    aspect = 120 / 90
    sub = ('o que vai ser hoje?', FREDOKA_MED, 0.36, 0.0)
    symbol = staticmethod(sym_sineta)
    name = staticmethod(name_fredoka)
    icon_fill = 0.72
    arc_font = FREDOKA
    headline = ((FREDOKA, 'O que vai ser hoje?', BLUEBERRY, 8.4), (FREDOKA_MED, 'Tudo do hotel no seu celular.', PLUM, 5.2))
    footer_size = 4.0

    def name_size(self):
        return 80


class Sino(Concept):
    key, title = 'sino', 'O sino da recepção'
    aspect = 100 / 72
    sub = ('GUIA DO HÓSPEDE', MED, 0.19, 0.3)
    symbol = staticmethod(sym_sino)
    icon_bg = PLUM
    icon_pal = dict(main=EGG)
    icon_fill = 0.56
    optical_dy = -0.04
    print_bg = PLUM
    print_ring = EGGPLANT
    print_sym = dict(main=EGG)
    headline = ((DMSERIF, 'Seu guia do hotel,', BLUEBERRY, 8.0), (DMSERIF, 'na palma da mão.', PLUM, 8.0))
    footer_symbol = False
    footer_size = 5.0

    def name(self, x, y, size, c):
        return name_serif(x, y, size, c, bell=True)

    def name_size(self):
        return 100

    # A marca principal do sino é o próprio nome, empilhado com o subtítulo (sem símbolo ao lado).
    def logo_horizontal(self, c):
        size = self.name_size()
        nm, w = self.name(0, 0, size, c)
        text, font, rel, tr = self.sub
        ss = size * rel
        sw = font.width(text, ss, tr)
        W = max(w, sw)
        top = size * 1.0
        base = top
        sy = base + size * 0.52
        body = f'<g transform="translate({(W - w) / 2:.2f} {base:.2f})">{nm}</g>' + p(
            c['text'], font.line(text, ss, W / 2, sy, 'middle', tr), 'opacity="0.8" '
        )
        return body, W, sy + ss * 0.1

    logo_vertical = None


class Hibrido(Concept):
    key, title = 'hibrido', 'Híbrido: sineta com carinha + serifa'
    aspect = 120 / 90
    sub = ('GUIA DO HÓSPEDE', MED, 0.17, 0.3)
    symbol = staticmethod(sym_sineta)
    icon_fill = 0.72
    headline = ((DMSERIF, 'Seu guia do hotel,', BLUEBERRY, 8.0), (DMSERIF, 'na palma da mão.', PLUM, 8.0))
    footer_size = 5.0

    def name(self, x, y, size, c):
        return name_serif(x, y, size, c)

    def name_size(self):
        return 92


CONCEPTS = {c.key: c() for c in (Chave, Sineta, Sino, Hibrido)}


# ── Peças de impressão ────────────────────────────────────────────────────
def nfc_waves(cx, cy, scale, color, sw=1.0):
    """Três ondas de aproximação (símbolo universal de leitura por aproximação)."""
    out = []
    a = math.radians(40)
    for r in (3.2, 5.6, 8.0):
        r *= scale
        sx, sy = cx + r * math.cos(-a), cy + r * math.sin(-a)
        ex, ey = cx + r * math.cos(a), cy + r * math.sin(a)
        out.append(
            f'<path d="M{sx:.3f} {sy:.3f}A{r:.3f} {r:.3f} 0 0 1 {ex:.3f} {ey:.3f}" fill="none" '
            f'stroke="{color}" stroke-width="{sw * scale:.3f}" stroke-linecap="round"/>'
        )
    return ''.join(out)


def phone_tap(cx, cy, k, color, waves):
    """Celular com ondas — pictograma 'aproxime'."""
    w, h = 10 * k, 18 * k
    x, y = cx - w / 2, cy - h / 2
    return (
        f'<rect x="{x:.3f}" y="{y:.3f}" width="{w:.3f}" height="{h:.3f}" rx="{2.2 * k:.3f}" fill="none" '
        f'stroke="{color}" stroke-width="{1.1 * k:.3f}"/>'
        f'<rect x="{cx - 1.8 * k:.3f}" y="{y + h - 2.6 * k:.3f}" width="{3.6 * k:.3f}" height="{0.9 * k:.3f}" '
        f'rx="{0.45 * k:.3f}" fill="{color}"/>' + nfc_waves(cx + w / 2 + 1.2 * k, cy, k, waves, 1.1)
    )


def slugify(s):
    s = unicodedata.normalize('NFD', s).encode('ascii', 'ignore').decode()
    return re.sub(r'[^a-z0-9]+', '-', s.lower()).strip('-')


def fit_symbol(cn, cx, cy, max_w, max_h):
    h = min(max_h, max_w / cn.aspect)
    w = h * cn.aspect
    return cn.symbol(cx - w / 2, cy - h / 2 + cn.optical_dy * h, h, cn.print_sym)


def bottom(cn, hotel_name=None):
    """Botton 58 mm. Arte com 70 mm de diâmetro (6 mm de dobra por trás), área segura de 48 mm."""
    D, FIN, SAFE = 70, 58, 48
    c = D / 2
    top_text = (hotel_name or 'Guia do Hóspede').upper()
    r_top = 20.6
    size_top = 3.3
    while cn.arc_font.width(top_text, size_top, 0.16) > r_top * math.radians(150) and size_top > 2.2:
        size_top -= 0.1
    body = [
        f'<circle cx="{c}" cy="{c}" r="{c}" fill="{cn.print_bg}"/>',
        *[
            f'<circle cx="{c}" cy="{c}" r="{r}" fill="none" stroke="{cn.print_ring}" stroke-width="0.6" opacity="{o}"/>'
            for r, o in ((13.4, 0.9), (16.4, 0.6), (26.5, 0.5), (31, 0.4))
        ],
        f'<circle cx="{c}" cy="{c}" r="11.2" fill="{BLUEBERRY}" opacity="0.35"/>',
        fit_symbol(cn, c, c, 17.5, 19),
        p(EGG, cn.arc_font.arc(top_text, size_top, c, c, r_top, 'top', 0.16)),
        p(LEMON, MED.arc('APROXIME O CELULAR', 2.6, c, c, 21.4, 'bottom', 0.14)),
        f'<circle cx="{c - 20.6}" cy="{c + 4.2}" r="0.65" fill="{LEMON}"/>',
        f'<circle cx="{c + 20.6}" cy="{c + 4.2}" r="0.65" fill="{LEMON}"/>',
    ]
    guides = (
        f'<circle cx="{c}" cy="{c}" r="{c - 0.1}" fill="none" stroke="#e0218a" stroke-width="0.2"/>'
        f'<circle cx="{c}" cy="{c}" r="{FIN / 2}" fill="none" stroke="#00a3e0" stroke-width="0.2" stroke-dasharray="1 1"/>'
        f'<circle cx="{c}" cy="{c}" r="{SAFE / 2}" fill="none" stroke="#3fbf5f" stroke-width="0.2" stroke-dasharray="0.6 0.6"/>'
    )
    art = '\n'.join(body)
    return svg(D, D, art, 'mm'), svg(D, D, art + guides, 'mm')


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


def acrilico(cn, hotel_name=None, slug=None):
    """Display de mesa em acrílico 10 × 15 cm (vertical). Arte com 3 mm de sangria → 106 × 156 mm."""
    B = 3
    W, H = 100 + 2 * B, 150 + 2 * B
    cx = W / 2
    url = f'https://{DOMAIN}/{slug}' if slug else f'https://{DOMAIN}'
    title_top = hotel_name or 'Boas-vindas'
    size_name = 7.0
    while MED.width(title_top, size_name) > 84 and size_name > 4:
        size_name -= 0.2

    nfc_y = 77
    qr_s = 22
    qr_x, qr_y = cx - qr_s / 2, 111
    (f1, l1, c1, s1), (f2, l2, c2, s2) = cn.headline
    y1 = B + 42
    y2 = y1 + (8.5 if s2 > 7 else 7.2)

    body = [
        f'<rect width="{W}" height="{H}" fill="{EGG}"/>',
        f'<rect width="{W}" height="{B + 30}" fill="{EGGPLANT}"/>',
        fit_symbol(cn, cx, B + 11.5, 14, 11),
        p(EGG, MED.line(title_top, size_name, cx, B + 25.5, 'middle', 0.01)),
        p(c1, f1.line(l1, s1, cx, y1, 'middle')),
        p(c2, f2.line(l2, s2, cx, y2, 'middle')),
        f'<circle cx="{cx}" cy="{nfc_y}" r="13" fill="{EGGPLANT}"/>',
        f'<circle cx="{cx}" cy="{nfc_y}" r="15.8" fill="none" stroke="{PLUM}" stroke-width="0.5" opacity="0.7"/>',
        f'<circle cx="{cx}" cy="{nfc_y}" r="18.5" fill="none" stroke="{PLUM}" stroke-width="0.5" opacity="0.4"/>',
        phone_tap(cx - 2.3, nfc_y, 0.7, EGG, LEMON),
        p(BLUEBERRY, SEMI.line('APROXIME O CELULAR AQUI', 3.4, cx, nfc_y + 24.5, 'middle', 0.12)),
        f'<path d="M{cx - 30} {nfc_y + 29.2}H{cx - 5}M{cx + 5} {nfc_y + 29.2}H{cx + 30}" stroke="{PLUM}" stroke-width="0.3" opacity="0.6"/>',
        p(PLUM, REG.line('ou', 3.2, cx, nfc_y + 30.3, 'middle')),
        f'<rect x="{qr_x - 2.5}" y="{qr_y - 2.5}" width="{qr_s + 5}" height="{qr_s + 5}" rx="2.5" fill="#fff"/>',
        p(BLUEBERRY, qr_path(url, qr_x, qr_y, qr_s)),
        p(BLUEBERRY, REG.line('aponte a câmera para o código', 3.0, cx, qr_y + qr_s + 6.6, 'middle', 0.02)),
        f'<rect y="{H - B - 11}" width="{W}" height="{B + 11}" fill="{BLUEBERRY}"/>',
    ]
    pal = dict(DARK_PAL)
    wm, ww = cn.name(0, 0, cn.footer_size, pal)
    sh = 5.0 if cn.aspect < 1 else 4.2
    sw = sh * cn.aspect if cn.footer_symbol else 0
    sgap = 1.6 if cn.footer_symbol else 0
    dom = REG.width(DOMAIN, 2.6)
    group_w = sw + sgap + ww + 3 + dom
    gx = cx - group_w / 2
    by = H - B - 5.2
    if cn.footer_symbol:
        body.append(cn.symbol(gx, by - sh + 0.6, sh, pal))
    body += [
        f'<g transform="translate({gx + sw + sgap:.3f} {by:.3f})">{wm}</g>',
        p(EGG, REG.line(DOMAIN, 2.6, gx + sw + sgap + ww + 3, by), 'opacity="0.6" '),
    ]
    guides = (
        f'<rect x="0.1" y="0.1" width="{W - 0.2}" height="{H - 0.2}" fill="none" stroke="#e0218a" stroke-width="0.2"/>'
        f'<rect x="{B}" y="{B}" width="100" height="150" fill="none" stroke="#00a3e0" stroke-width="0.25" stroke-dasharray="1 1"/>'
        f'<rect x="{B + 5}" y="{B + 5}" width="90" height="140" fill="none" stroke="#3fbf5f" stroke-width="0.2" stroke-dasharray="0.6 0.6"/>'
        f'<circle cx="{cx}" cy="{nfc_y}" r="11" fill="none" stroke="#e0218a" stroke-width="0.25" stroke-dasharray="0.8 0.6"/>'
    )
    art = '\n'.join(body)
    return svg(W, H, art, 'mm'), svg(W, H, art + guides, 'mm')


# ── Saída ─────────────────────────────────────────────────────────────────
def build(cn):
    out = f'conceitos/{cn.key}'
    light = LIGHT_PAL if cn.key == 'chave' else dict(LIGHT_PAL, main=PLUM)  # sineta e sino em Almost Plum
    pals = {'claro': light, 'escuro': DARK_PAL}
    if cn.key == 'chave':
        pals['mono-escuro'] = dict(LIGHT_PAL, text=BLUEBERRY, accent=BLUEBERRY, main=BLUEBERRY)
        pals['mono-claro'] = dict(DARK_PAL, text=EGG, accent=EGG, main=EGG)
    for name, c in pals.items():
        body, w, h = cn.logo_horizontal(c)
        write(f'{out}/logo/logo-{name}.svg', svg(round(w, 1), round(h, 1), body))
        if cn.logo_vertical:
            body, w, h = cn.logo_vertical(c)
            write(f'{out}/logo/logo-vertical-{name}.svg', svg(round(w, 1), round(h, 1), body))
        gh = 120
        write(f'{out}/logo/simbolo-{name}.svg', svg(round(gh * cn.aspect, 1), gh, cn.symbol(0, 0, gh, c)))
    write(f'{out}/icone/icone-app.svg', cn.icon())
    write(f'{out}/icone/icone-app-quadrado.svg', cn.icon(rx=0))
    # Favicon: em 16–32 px o símbolo precisa ocupar quase todo o espaço.
    fav = cn.icon(64, 14, fill=0.86 if cn.aspect > 1 else 0.75)
    write(f'{out}/icone/favicon.svg', fav)
    art, g = bottom(cn)
    write(f'{out}/impressao/bottom-58mm.svg', art)
    write(f'{out}/impressao/bottom-58mm-guias.svg', g)
    art, g = acrilico(cn)
    write(f'{out}/impressao/acrilico-10x15.svg', art)
    write(f'{out}/impressao/acrilico-10x15-guias.svg', g)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--conceito', choices=list(CONCEPTS), help='gera só este conceito')
    ap.add_argument('--hotel', help='id do hotel na URL (ex.: vale-sereno)')
    ap.add_argument('--nome', help='nome do hotel como aparece na arte')
    a = ap.parse_args()
    chosen = [CONCEPTS[a.conceito]] if a.conceito else list(CONCEPTS.values())

    for cn in chosen:
        if a.hotel or a.nome:
            slug = a.hotel or slugify(a.nome)
            print(f'{cn.title} — artes de {slug}:')
            base = f'conceitos/{cn.key}/impressao/hoteis/{slug}'
            art, g = bottom(cn, a.nome)
            write(f'{base}/bottom-58mm.svg', art)
            write(f'{base}/bottom-58mm-guias.svg', g)
            art, g = acrilico(cn, a.nome, slug)
            write(f'{base}/acrilico-10x15.svg', art)
            write(f'{base}/acrilico-10x15-guias.svg', g)
        else:
            print(f'{cn.title}:')
            build(cn)


if __name__ == '__main__':
    main()
