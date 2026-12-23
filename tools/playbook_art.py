"""The playbook's chalkboard pages, drawn from src/playbook.asm (build_assets.py runs this,
so the diagrams always match the plays the game runs).

Each page is 640 x 184 in the fixed colours (0-15 of the palette, see build_assets.FIXED),
so showing one needs no palette change: pages 0 and 1 are the offense (6 plays each),
page 2 the defense (5 calls and a key). Offense attacks up the page; the far side of the
field (the top of the screen in the game) is on the left.

  python tools/playbook_art.py      writes target/playbook_N.png to look at
"""
import os
import re

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'src')
W, H = 640, 184

# fixed colours (build_assets.FIXED)
BOARD, CHALK, YELLOW, RED, GREY, GREEN, ORANGE, CYAN, DARK = 2, 1, 4, 5, 8, 11, 12, 13, 14
HEAD_H = 12
CELL_W, CELL_H = 213, 86


# --- reading src/playbook.asm ---------------------------------------------------------
def _asm():
    with open(os.path.join(SRC, 'playbook.asm')) as f:
        return f.read()


def _consts(text):
    c = {}
    for m in re.finditer(r'^([A-Z][A-Z0-9_]*)\s*=\s*(.+?)\s*(?:;.*)?$', text, re.M):
        c[m.group(1)] = m.group(2)
    return c


def _eval(expr, consts):
    expr = expr.strip()
    expr = re.sub(r'\$([0-9A-Fa-f]+)', lambda m: str(int(m.group(1), 16)), expr)
    for _ in range(4):
        expr = re.sub(r'\b([A-Z][A-Z0-9_]*)\b',
                      lambda m: '(%s)' % consts[m.group(1)] if m.group(1) in consts else m.group(1), expr)
        expr = re.sub(r'\$([0-9A-Fa-f]+)', lambda m: str(int(m.group(1), 16)), expr)
    return eval(expr, {'__builtins__': {}}, {})


def _split(s):
    """comma-separated values, not splitting inside [ ]"""
    out, depth, cur = [], 0, ''
    for ch in s:
        if ch == '[':
            depth += 1
        elif ch == ']':
            depth -= 1
        if ch == ',' and depth == 0:
            out.append(cur)
            cur = ''
        else:
            cur += ch
    if cur.strip():
        out.append(cur)
    return [v.strip() for v in out]


def _strip(line):
    return line.split(';', 1)[0].strip()


def _rows_after(text, label, n, consts):
    """the n .byte rows that follow 'label:'"""
    lines = text[text.index(label + ':'):].splitlines()[1:]
    rows = []
    for ln in lines:
        ln = _strip(ln)
        if not ln.startswith('.byte'):
            if rows:
                break
            continue
        rows.append([_eval(v, consts) for v in _split(ln[5:])])
        if len(rows) == n:
            break
    return rows


def _label_list(text, label, consts, directive='.byte'):
    m = re.search(r'^%s:\s*\%s\s+(.+)$' % (re.escape(label), directive), text, re.M)
    return [_eval(v, consts) for v in _split(_strip(m.group(1)))]


def _signed(v):
    v &= 255
    return v - 256 if v >= 128 else v


def _waypoints(text, label):
    m = re.search(r'^%s:\s*\.char\s+(.+)$' % re.escape(label), text, re.M)
    vals = [int(v.replace('$', '0x'), 0) if v.startswith('$') else int(v) for v in _split(_strip(m.group(1)))]
    pts, i = [], 0
    while (vals[i] & 255) != 0x80:
        pts.append((_signed(vals[i]) * 8, _signed(vals[i + 1]) * 8))    # half yards -> units
        i += 2
    return pts, vals[i + 1]                                             # stop flag (1: stops)


def _str(text, label):
    return re.search(r'^%s:\s*\.null\s+"([^"]*)"' % re.escape(label), text, re.M).group(1)


def read_playbook():
    t = _asm()
    c = _consts(t)
    pb = {}
    pb['form_back'] = _rows_after(t, 'form_back', 4, c)
    pb['form_dy'] = [_eval(c[n], c) for n in ('FD_PRO', 'FD_I', 'FD_TRIPS', 'FD_SPREAD')]
    pb['shotgun'] = _eval(c['SHOTGUN_BACK'], c)
    pb['plays'] = _rows_after(t, 'playbook', _eval(c['OPLAYS'], c), c)
    names = re.findall(r'<(on_\w+)', re.search(r'^off_names_lo:(.+?)^off_names_hi', t, re.M | re.S).group(1))
    pb['play_names'] = [_str(t, n) for n in names]
    pb['routes'] = [_waypoints(t, 'rt%d' % i) for i in range(len(re.findall(r'^rt\d+:', t, re.M)))]
    pb['paths'] = [_waypoints(t, 'ph%d' % i) for i in range(len(re.findall(r'^ph\d+:', t, re.M)))]
    pb['def_depth'] = _label_list(t, 'def_depth', c)
    pb['def_dy'] = _eval(re.search(r'^def_dy_lo:\s*\.byte\s*<(\[.+\])', t, re.M).group(1), c)
    pb['defcalls'] = _rows_after(t, 'defcalls', _eval(c['DCALLS'], c), c)
    names = re.findall(r'<(dn_\w+)', re.search(r'^def_names_lo:(.+)$', t, re.M).group(1))
    pb['def_names'] = [_str(t, n) for n in names]
    pb['zone_depth'] = _label_list(t, 'zone_depth', c, '.word')
    pb['zone_dy'] = _eval(re.search(r'^zone_dy_lo:\s*\.byte\s*<(\[.+\])', t, re.M).group(1), c)
    pb['c'] = {k: _eval(v, c) for k, v in c.items() if re.match(r'^(PT_|A_|D_|FM_)', k)}
    return pb


# --- the font (src/lib/draw/font8.asm: ASCII 32-127, bit 7 = left) --------------------
def _font():
    with open(os.path.join(SRC, 'lib', 'draw', 'font8.asm')) as f:
        vals = [int(v, 16) for v in re.findall(r'\$([0-9A-Fa-f]{2})', ''.join(
            ln.split(';')[0] for ln in f if '.byte' in ln))]
    return [vals[i * 8:i * 8 + 8] for i in range(len(vals) // 8)]


FONT = _font()


def text(img, x, y, s, col):
    px = img.load()
    for ch in s:
        g = FONT[ord(ch) - 32] if 32 <= ord(ch) < 128 else FONT[0]
        for r in range(8):
            for b in range(8):
                if g[r] & (0x80 >> b) and 0 <= x + b < W and 0 <= y + r < H:
                    px[x + b, y + r] = col
        x += 8


# --- drawing --------------------------------------------------------------------------
class Cell:
    """one diagram: field units -> pixels (forward up, far side left)"""
    # Not to scale: near the ball (the line, the backfield) is spread out so the symbols
    # don't overlap, and the rest of the field squeezed in. Piecewise linear, in pixels.
    NEAR_X, SX_IN, SX_OUT = 100, 0.40, 0.17     # across: 40 px for the inner 100 units
    NEAR_Y, SY_IN, SY_BACK, SY_FWD = 20, 0.55, 0.13, 0.10

    def __init__(self, img, x0, y0):
        self.img, self.d = img, ImageDraw.Draw(img)
        self.x0, self.y0 = x0, y0
        self.top = y0 + 12
        self.bot = y0 + CELL_H - 3
        self.los = self.bot - round(self.NEAR_Y * self.SY_IN + 100 * self.SY_BACK)
        self.cx = x0 + CELL_W // 2

    def _pw(self, v, near, s_in, s_out):
        a = abs(v)
        px = a * s_in if a <= near else near * s_in + (a - near) * s_out
        return px if v >= 0 else -px

    def p(self, fwd, dy):
        x = self.cx + self._pw(max(-426, min(426, dy)), self.NEAR_X, self.SX_IN, self.SX_OUT)
        if fwd >= 0:
            y = self.los - self._pw(fwd, self.NEAR_Y, self.SY_IN, self.SY_FWD)
        else:
            y = self.los - self._pw(fwd, self.NEAR_Y, self.SY_IN, self.SY_BACK)
        return (round(x), round(max(self.top, min(self.bot, y))))

    def line(self, a, b, col, dash=0):
        if not dash:
            self.d.line([a, b], fill=col)
            return
        (x0, y0), (x1, y1) = a, b
        n = max(abs(x1 - x0), abs(y1 - y0), 1)
        for i in range(n + 1):
            if (i // dash) % 2 == 0:
                self.img.putpixel((round(x0 + (x1 - x0) * i / n), round(y0 + (y1 - y0) * i / n)), col)

    def arrow(self, a, b, col):
        """an arrowhead at b, pointing from a"""
        (x0, y0), (x1, y1) = a, b
        dx, dy = x1 - x0, (y1 - y0) * 2.2      # (pixels are tall: work in square units)
        ln = max((dx * dx + dy * dy) ** 0.5, 0.01)
        ux, uy = dx / ln, dy / ln
        for s in (1, -1):
            hx = x1 - 6 * ux + s * 4 * -uy
            hy = y1 - (6 * uy + s * 4 * ux) / 2.2
            self.d.line([(x1, y1), (round(hx), round(hy))], fill=col)

    def bar(self, at, col, toward=None):
        """a blocking T / a route's stop: a short bar across"""
        x, y = at
        self.d.line([(x - 3, y), (x + 3, y)], fill=col)

    def o(self, at, col=CHALK):
        x, y = at
        self.d.ellipse([x - 3, y - 2, x + 3, y + 2], outline=col)

    def x(self, at, col=CHALK):
        x, y = at
        self.d.line([(x - 3, y - 2), (x + 3, y + 2)], fill=col)
        self.d.line([(x - 3, y + 2), (x + 3, y - 2)], fill=col)

    def path(self, pts, col, end='arrow', dash=0):
        for a, b in zip(pts, pts[1:]):
            self.line(a, b, col, dash)
        if len(pts) >= 2:
            if end == 'arrow':
                self.arrow(pts[-2], pts[-1], col)
            elif end == 'bar':
                self.bar(pts[-1], col)

    def zigzag(self, a, b, col):
        """pre-snap motion: a squiggle"""
        (x0, y0), (x1, y1) = a, b
        n = max(2, abs(x1 - x0) // 4)
        pts = []
        for i in range(n + 1):
            t = i / n
            pts.append((round(x0 + (x1 - x0) * t), round(y0 + (y1 - y0) * t + (2 if i % 2 else -1))))
        for p0, p1 in zip(pts, pts[1:]):
            self.d.line([p0, p1], fill=col)

    def frame(self, name, sub):
        self.d.rectangle([self.x0 + 2, self.y0 + 1, self.x0 + CELL_W - 3, self.y0 + CELL_H - 1], outline=DARK)
        text(self.img, self.x0 + 6, self.y0 + 3, name, CHALK)
        text(self.img, self.x0 + CELL_W - 6 - 8 * len(sub), self.y0 + 3, sub, CYAN)
        y = round(self.los)
        for xx in range(self.x0 + 6, self.x0 + CELL_W - 6, 4):     # the line of scrimmage
            self.d.line([(xx, y), (xx + 1, y)], fill=GREY)


def formation(pb, play):
    """the offense's 11 spots (back units, dy units) for a playbook row"""
    form = play[9]
    back = list(pb['form_back'][form])
    if play[8]:
        back[0] = pb['shotgun']
    return [(-back[i], pb['form_dy'][form][i]) for i in range(11)]


def draw_offense(cell, pb, play, name):
    c = pb['c']
    kind, drop, path = play[0], play[1], play[2]
    spots = formation(pb, play)
    asg = {1: play[3], 7: play[4], 8: play[5], 9: play[6], 10: play[7]}
    start = dict(enumerate(spots))
    mo, mo_dy = play[10], _signed(play[11]) * 8
    kinds = {c['PT_HANDOFF']: 'RUN', c['PT_PASS']: 'PASS', c['PT_PITCH']: 'PITCH'}
    forms = ['PRO', 'I-FORM', 'TRIPS', 'SPREAD']
    cell.frame(name, forms[play[9]] + (' GUN' if play[8] else ''))
    cell.d.ellipse([round(cell.cx) - 1, round(cell.los) - 1, round(cell.cx) + 1, round(cell.los) + 1], fill=ORANGE)
    if mo:                                          # the man in motion jogs across first
        f, d = start[mo]
        cell.zigzag(cell.p(f, d), cell.p(f, d + mo_dy), GREY)
        start[mo] = (f, d + mo_dy)
    # blocks: the linemen, and anyone told to block
    for i in range(2, 7):
        f, d = start[i]
        cell.line(cell.p(f, d), cell.p(f + 16, d), CHALK)
        cell.bar(cell.p(f + 16, d), CHALK)
    for i, a in asg.items():
        f, d = start[i]
        if a == c['A_BLOCK']:
            cell.line(cell.p(f, d), cell.p(f + 16, d), CHALK)
            cell.bar(cell.p(f + 16, d), CHALK)
        elif a >= c['A_ROUTE']:
            pts, stop = pb['routes'][a - c['A_ROUTE']]
            line = [cell.p(f, d)] + [cell.p(f + wf, d + wd) for wf, wd in pts]
            cell.path(line, YELLOW, 'bar' if stop else 'arrow')
    # the QB and the ball carrier
    qf, qd = start[0]
    rf, rd = start[1]
    if kind == c['PT_PASS']:
        cell.path([cell.p(qf, qd), cell.p(qf - drop, qd)], CHALK, 'none', dash=2)
    else:
        pts, _ = pb['paths'][path]
        rline = [cell.p(rf, rd)] + [cell.p(rf + wf, rd + wd) for wf, wd in pts]
        if kind == c['PT_PITCH']:                   # the pitch: dashed, to where he will be
            cell.line(cell.p(qf, qd), rline[min(2, len(rline) - 1)], CHALK, dash=2)
        else:                                       # the hand-off (after a drop on a draw)
            q2 = cell.p(qf - drop, qd)
            if drop:
                cell.line(cell.p(qf, qd), q2, CHALK, dash=2)
            cell.line(q2, rline[1], CHALK, dash=2)
        cell.path(rline, ORANGE)
    for i in range(11):
        f, d = spots[i]
        cell.o(cell.p(*start[i]) if i == mo else cell.p(f, d), YELLOW if i == 0 else CHALK)
    if mo:
        cell.o(cell.p(*spots[mo]), GREY)            # where he set


def draw_defense(cell, pb, row, name):
    c = pb['c']
    ref = formation(pb, [0] * 8 + [0, 0, 0, 0])     # the offense they face: PRO, under centre
    cell.frame(name, '')
    for f, d in ref:
        cell.o(cell.p(f, d), GREY)
    for y in range(11):
        a = row[y]
        depth, dy = pb['def_depth'][y], pb['def_dy'][y]
        kind = a & 0xf0
        if kind == c['D_MAN']:
            rf, rd = ref[a & 15]
            dy, depth = rd, (90 if y >= 7 else 56)
            cell.line(cell.p(depth, dy), cell.p(rf + 8, rd), GREY, dash=2)
        elif kind == c['D_ZONE']:
            z = a & 15
            zd, zy = pb['zone_depth'][z], pb['zone_dy'][z]
            dy, depth = zy, min(zd, 140)
            zx, zyy = cell.p(zd, zy)
            cell.line(cell.p(depth, dy), (zx, zyy), CYAN)
            cell.d.ellipse([zx - 11, zyy - 4, zx + 11, zyy + 4], outline=CYAN)
        elif a == c['D_RUSH']:
            if y >= 4:
                depth = 44                          # blitzing linebackers creep up
            qf, qd = ref[0]
            tgt = cell.p(-40, dy + (qd - dy) // 3)
            cell.path([cell.p(depth, dy), tgt], RED)
        elif a == c['D_SPY']:
            qf, qd = ref[0]
            cell.line(cell.p(depth, dy), cell.p(depth - 30, dy + (qd - dy) // 2), GREEN, dash=1)
        cell.x(cell.p(depth, dy), CHALK)


def draw_key(cell):
    cell.d.rectangle([cell.x0 + 2, cell.y0 + 1, cell.x0 + CELL_W - 3, cell.y0 + CELL_H - 1], outline=DARK)
    text(cell.img, cell.x0 + 6, cell.y0 + 3, 'KEY', CHALK)
    rows = [('RUSH', RED), ('MAN', GREY), ('ZONE', CYAN), ('READ / SPY', GREEN)]
    for i, (label, col) in enumerate(rows):
        y = cell.y0 + 18 + i * 13
        x = cell.x0 + 10
        cell.x((x + 3, y + 3), CHALK)
        if label == 'MAN':
            cell.line((x + 8, y + 3), (x + 34, y + 3), col, dash=2)
        elif label == 'ZONE':
            cell.line((x + 8, y + 3), (x + 24, y + 3), col)
            cell.d.ellipse([x + 24, y, x + 40, y + 6], outline=col)
        elif label.startswith('READ'):
            cell.line((x + 8, y + 3), (x + 34, y + 3), col, dash=1)
        else:
            cell.path([(x + 8, y + 3), (x + 34, y + 3)], col)
        text(cell.img, x + 48, y, label, col)
    text(cell.img, cell.x0 + 10, cell.y0 + 72, 'O OFFENSE', GREY)


def page(title, n, of):
    img = Image.new('P', (W, H), BOARD)
    d = ImageDraw.Draw(img)
    text(img, 6, 2, title, YELLOW)
    hint = 'PAGE %d/%d   F1 OR FIRE: NEXT' % (n, of)
    text(img, W - 6 - 8 * len(hint), 2, hint, CHALK)
    d.line([(4, HEAD_H - 1), (W - 5, HEAD_H - 1)], fill=DARK)
    return img


def cells():
    for r in range(2):
        for k in range(3):
            yield k * CELL_W + 1, HEAD_H + r * CELL_H


def book_pages():
    pb = read_playbook()
    pages = []
    plays = pb['plays']
    per = 6
    npages = (len(plays) + per - 1) // per
    for p in range(npages):
        img = page('OFFENSE PLAYBOOK', p + 1, npages)
        for (x0, y0), i in zip(cells(), range(p * per, min(len(plays), p * per + per))):
            draw_offense(Cell(img, x0, y0), pb, plays[i], pb['play_names'][i])
        pages.append(img)
    img = page('DEFENSE PLAYBOOK', 1, 1)
    spots = list(cells())
    for i, row in enumerate(pb['defcalls']):
        draw_defense(Cell(img, *spots[i]), pb, row, pb['def_names'][i])
    draw_key(Cell(img, *spots[len(pb['defcalls'])]))
    pages.append(img)
    return pages, npages


def stats_page():
    """the game stats screen's board: the game prints the title, the names and the numbers
    over it in 8 x 8 cells (src/stats.asm); here only the chalk lines. Text rows r cover
    y 8r..8r+7, so the lines sit between the rows the text uses."""
    img = Image.new('P', (W, H), BOARD)
    d = ImageDraw.Draw(img)
    d.line([(16, 20), (W - 17, 20)], fill=DARK)                 # under the title (row 1)
    d.line([(16, 44), (W - 17, 44)], fill=CHALK)                # under the names and scores
    d.line([(320, 28), (320, 178)], fill=CHALK)                 # down the middle
    d.line([(16, 178), (W - 17, 178)], fill=DARK)
    for x in (16, W - 17):                                      # corner ticks
        d.line([(x, 20), (x, 26)], fill=DARK)
        d.line([(x, 172), (x, 178)], fill=DARK)
    return img


if __name__ == '__main__':
    import sys
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from build_assets import FIXED
    pages, _ = book_pages()
    pages.append(stats_page())
    os.makedirs(os.path.join(ROOT, 'target'), exist_ok=True)
    flat = [v for rgb in FIXED for v in rgb]
    for i, img in enumerate(pages):
        img.putpalette(flat + [0] * (768 - len(flat)))
        out = img.convert('RGB').resize((W, H * 2), Image.NEAREST)    # (tall pixels, as shown)
        out.save(os.path.join(ROOT, 'target', 'playbook_%d.png' % i))
    print('wrote %d pages' % len(pages))
