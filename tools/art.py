"""Art generator: renders the editable source pictures in src/assets/ (run by hand, not by
build.bat; the PNGs it writes are checked in and can be edited freely afterwards).

    python tools/art.py            write src/assets/field.png, players.png, misc.png

Running it again OVERWRITES hand edits to those PNGs.

The view is from the side, in perspective toward midfield: the 50-yard line is vertical,
lines to its right lean like "\", lines to its left like "/". 640x200, so a pixel is
about 1.875 times taller than wide.

World units are 1/16 yard. X runs along the field (0 = left end line, 160 / 1760 = the
goal lines, 1920 = right end line, 960 = midfield); Y across it (0 = far sideline, 853 =
near sideline). The projection (also in src/sim.asm, keep them the same):
    line  = 30 + (Y * 45) >> 8                       (30 .. 179)
    scale = (236 + (Y * 6) >> 8) / 256               (0.92 far .. 1.0 near)
    x     = 1056 + (X - 960) * scale                 (picture x; 16 px a yard near side)
field.png: 2112 x 184 (264 x 23 characters): crowd and wall on lines 0-23.
players.png: 16 x 24 cells, facing right; row 0 home, row 1 away; frames: stand, run x4,
  stance, throw, dive, down, catch.
misc.png: 16 x 8 cells (frames 20, 21: the shimmering green / red triangle over the
controlled player): ball (flat, nose up, nose down, end over end), shadow, P1 marker,
  P2 marker, target arrow.
Fonts: Windows' Arial Black / Arial Bold (only needed to run this generator).
"""
import math
import os
import random

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'src', 'assets')
FONTS = r'C:\Windows\Fonts'

ASPECT = 1.875
PW, PH = 2112, 184               # field picture
PXC = 1056                       # picture x of midfield
TOP = 30                         # line of the far sideline

HOME = dict(name='THUNDER', jersey=(196, 32, 36), trim=(255, 206, 60), helmet=(236, 186, 44),
            stripe=(196, 32, 36), pants=(240, 200, 90), mask=(50, 50, 50), sock=(196, 32, 36),
            ez=(200, 28, 36))
AWAY = dict(name='COMETS', jersey=(236, 238, 244), trim=(36, 70, 170), helmet=(30, 56, 150),
            stripe=(240, 240, 240), pants=(176, 182, 196), mask=(200, 200, 210), sock=(36, 70, 170),
            ez=(30, 70, 180))


def kit(name, jersey, trim, helmet, stripe, pants, mask, sock, ez, text):
    return dict(name=name, jersey=jersey, trim=trim, helmet=helmet, stripe=stripe, pants=pants,
                mask=mask, sock=sock, ez=ez, text=text)


# The team kits: players.png has one row per kit. tools/build_assets.py reads KITS for the
# end-zone and scoreboard colours (ez, text), so keep this list and players.png in step.
KITS = [
    dict(HOME, name='RED/GOLD', text=(240, 70, 60)),
    dict(AWAY, name='WHITE/BLUE', text=(110, 150, 255)),
    kit('GREY/SILVER', (70, 74, 84), (200, 204, 214), (150, 156, 168), (40, 40, 48), (190, 194, 204),
        (30, 30, 30), (40, 44, 52), (52, 56, 66), (190, 196, 210)),
    kit('BLACK/ORANGE', (28, 28, 34), (250, 120, 20), (24, 24, 30), (250, 120, 20), (230, 230, 230),
        (200, 200, 200), (250, 120, 20), (36, 36, 44), (255, 140, 40)),
    kit('PURPLE/WHITE', (100, 40, 160), (230, 230, 240), (200, 200, 214), (100, 40, 160), (230, 230, 240),
        (60, 60, 60), (100, 40, 160), (72, 28, 120), (190, 130, 255)),
    kit('ICE/NAVY', (130, 196, 240), (20, 40, 100), (240, 244, 250), (20, 40, 100), (240, 244, 250),
        (20, 40, 100), (20, 40, 100), (40, 110, 170), (150, 210, 255)),
    kit('ORANGE/BLACK', (240, 100, 20), (30, 30, 30), (30, 30, 30), (240, 100, 20), (240, 240, 240),
        (200, 200, 200), (30, 30, 30), (176, 60, 10), (255, 130, 40)),
    kit('GREEN/GOLD', (20, 100, 50), (250, 200, 60), (250, 200, 60), (20, 100, 50), (250, 250, 240),
        (40, 40, 40), (20, 100, 50), (16, 76, 38), (90, 210, 110)),
    kit('YELLOW/BLACK', (250, 220, 30), (24, 24, 24), (24, 24, 24), (250, 220, 30), (24, 24, 24),
        (200, 200, 200), (24, 24, 24), (170, 140, 10), (255, 230, 60)),
    kit('MAROON/TAN', (120, 20, 40), (220, 190, 130), (220, 190, 130), (120, 20, 40), (220, 190, 130),
        (40, 40, 40), (120, 20, 40), (90, 16, 32), (230, 110, 130)),
    kit('TEAL/ORANGE', (20, 150, 150), (250, 130, 50), (240, 240, 240), (20, 150, 150), (240, 240, 240),
        (60, 60, 60), (250, 130, 50), (12, 100, 104), (70, 220, 210)),
    kit('NAVY/GOLD', (24, 36, 90), (220, 180, 60), (220, 180, 60), (24, 36, 90), (230, 230, 230),
        (40, 40, 40), (24, 36, 90), (20, 30, 76), (120, 150, 255)),
]
EZ_KEY = (255, 0, 255)          # end-zone paint: the build swaps it for the home kit's colour


def font(name, size):
    return ImageFont.truetype(os.path.join(FONTS, name), size)


def clamp(v):
    return max(0, min(255, int(round(v))))


def shade(c, d):
    return tuple(clamp(x + d) for x in c)


def line_of(Y):
    return TOP + Y * 45 / 256


def scale_of(Y):
    return (236 + Y * 6 / 256) / 256


# ---- the flat field (top-down, 2 px a unit) --------------------------------------------

FS = 2                           # flat pixels a unit
FX0, FX1 = -150, 2070            # flat extent in units
FY0, FY1 = -40, 900


def flat_field():
    w, h = (FX1 - FX0) * FS, (FY1 - FY0) * FS
    im = Image.new('RGB', (w, h), (44, 104, 44))
    d = ImageDraw.Draw(im)

    def fx(X):
        return (X - FX0) * FS

    def fy(Y):
        return (Y - FY0) * FS

    light, dark = (72, 152, 60), (56, 130, 48)
    # 5-yard mowing stripes between the goal lines
    for k in range(20):
        X = 160 + 80 * k
        d.rectangle((fx(X), fy(0), fx(X + 80) - 1, fy(853) - 1), fill=light if k % 2 == 0 else dark)
    # end zones: magenta key paint and white lettering only (the build maps the mixes of the
    # two to a palette ramp that takes the home team's colour)
    for X in (0, 1760):
        d.rectangle((fx(X), fy(0), fx(X + 160) - 1, fy(853) - 1), fill=EZ_KEY)
        f = font('ariblk.ttf', 210)
        text = 'MEGA65'
        bb = d.textbbox((0, 0), text, font=f)
        tim = Image.new('RGBA', (bb[2] - bb[0] + 40, bb[3] - bb[1] + 40), (0, 0, 0, 0))
        td = ImageDraw.Draw(tim)
        td.text((20 - bb[0], 20 - bb[1]), text, font=f, fill=(255, 255, 255, 255))
        tim = tim.rotate(90 if X == 0 else -90, expand=True)
        tim = tim.resize((int(120 * FS), int(700 * FS)), Image.LANCZOS)
        im.paste(tim, (int(fx(X + 20)), int(fy(76))), tim)
    white = (246, 246, 240)
    # sideline and end line paint (outside the field of play)
    d.rectangle((fx(-24), fy(-24), fx(1944) - 1, fy(0) - 1), fill=white)
    d.rectangle((fx(-24), fy(853), fx(1944) - 1, fy(877) - 1), fill=white)
    d.rectangle((fx(-24), fy(-24), fx(0) - 1, fy(877) - 1), fill=white)
    d.rectangle((fx(1920), fy(-24), fx(1944) - 1, fy(877) - 1), fill=white)
    # yard lines (goal lines wider)
    for n in range(0, 101, 5):
        X = 160 + 16 * n
        wdt = 6 if n in (0, 100) else 3
        d.rectangle((fx(X - wdt / 2), fy(0), fx(X + wdt / 2) - 1, fy(853) - 1), fill=white)
    # hash marks every yard: sidelines and the inbound lines (23.58 yd = 377 units in)
    for n in range(1, 100):
        if n % 5 == 0:
            continue
        X = 160 + 16 * n
        for y0, y1 in ((6, 20), (377 - 11, 377), (476, 476 + 11), (833, 847)):
            d.rectangle((fx(X - 1), fy(y0), fx(X + 1) - 1, fy(y1) - 1), fill=white)
    # 2-point marks
    for X in (160 + 32, 1760 - 32):
        d.rectangle((fx(X - 1), fy(420), fx(X + 1) - 1, fy(433) - 1), fill=white)
    # yard numbers: near side upright, far side upside down; 3 yards tall
    nf = font('arialbd.ttf', 160)
    for n in range(10, 100, 10):
        label = str(n if n <= 50 else 100 - n)
        X = 160 + 16 * n
        for far in (False, True):
            tim = Image.new('RGBA', (400, 220), (0, 0, 0, 0))
            td = ImageDraw.Draw(tim)
            bb = td.textbbox((0, 0), label, font=nf)
            # digits apart, the yard line between them
            parts = []
            for ch in label:
                cb = td.textbbox((0, 0), ch, font=nf)
                ci = Image.new('RGBA', (cb[2] - cb[0] + 8, cb[3] - cb[1] + 8), (0, 0, 0, 0))
                ImageDraw.Draw(ci).text((4 - cb[0], 4 - cb[1]), ch, font=nf, fill=(250, 250, 250, 255))
                parts.append(ci.resize((int(28 * FS), int(48 * FS)), Image.LANCZOS))
            Yc = 96 + 24 if far else 853 - 96 - 24
            gap = 10
            if far:
                parts = [p.rotate(180) for p in parts][::-1]
            xs = [X - gap - 28, X + gap]
            for p, xx in zip(parts, xs):
                im.paste(p, (int(fx(xx)), int(fy(Yc - 24))), p)
            if n != 50:
                tip = -1 if n < 50 else 1
                ax = X + tip * (gap + 28 + 14)
                pts = [(fx(ax - tip * 8), fy(Yc - 8)), (fx(ax - tip * 8), fy(Yc + 8)), (fx(ax + tip * 6), fy(Yc))]
                d.polygon(pts, fill=(250, 250, 250))
    # midfield logo
    cx, cy, r = fx(960), fy(426), 150 * FS
    d.ellipse((cx - r - 12, cy - r - 12, cx + r + 12, cy + r + 12), fill=(255, 206, 60))
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(20, 40, 110))
    star = []
    for k in range(10):
        a = -math.pi / 2 + k * math.pi / 5
        rr = r * (0.85 if k % 2 == 0 else 0.38)
        star.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    d.polygon(star, fill=(196, 32, 36))
    lf = font('ariblk.ttf', 150)
    bb = d.textbbox((0, 0), '65', font=lf)
    d.text((cx - (bb[2] - bb[0]) / 2 - bb[0], cy - (bb[3] - bb[1]) / 2 - bb[1]), '65', font=lf,
           fill=(255, 255, 255), stroke_width=8, stroke_fill=(20, 40, 110))
    # pylons
    for X in (0, 160, 1760, 1920):
        for Y in (-12, 865):
            d.rectangle((fx(X - 8), fy(Y - 8), fx(X + 8), fy(Y + 8)), fill=(255, 120, 20))
    return im


def field():
    flat = flat_field()
    SS = 4
    canvas = Image.new('RGB', (PW * SS, PH * SS), (44, 104, 44))
    for l in range(PH * SS):
        line = (l + 0.5) / SS
        Y = (line - TOP) * 256 / 45
        if Y < FY0 or Y >= FY1:
            continue
        row = flat.crop((0, int((Y - FY0) * FS), flat.width, int((Y - FY0) * FS) + 1))
        s = scale_of(Y)
        neww = int(round(row.width / FS * s * SS))
        row = row.resize((neww, 1), Image.BILINEAR)
        x0 = int(round((PXC + (FX0 - 960) * s) * SS))
        canvas.paste(row, (x0, l))
    img = canvas.resize((PW, PH), Image.LANCZOS)
    # grass grain in screen space (period 16 x 8 so plain grass stays a few characters)
    rnd = random.Random(65)
    grain = [[rnd.randint(-5, 5) for _ in range(16)] for _ in range(8)]
    px = img.load()
    for y in range(24, PH):
        for x in range(PW):
            r, g, b = px[x, y]
            if g > r + 25 and g > b + 25:              # grass only
                n = grain[y & 7][x & 15]
                px[x, y] = (clamp(r + n), clamp(g + n), clamp(b + n))
    stands(img)
    goalposts(img)
    return img


def stands(img):
    """crowd and a padded wall above the far sideline (screen space, repeats every 64 px)"""
    d = ImageDraw.Draw(img)
    d.rectangle((0, 0, PW - 1, 23), fill=(24, 24, 34))
    rnd = random.Random(7)
    shirts = [(200, 40, 40), (240, 200, 60), (230, 230, 230), (40, 70, 170), (90, 90, 100),
              (196, 32, 36), (60, 120, 200), (250, 140, 30)]
    tile = Image.new('RGB', (64, 16), (24, 24, 34))
    td = ImageDraw.Draw(tile)
    for row in range(4):
        y = 1 + row * 4
        for k in range(16):
            x = k * 4 + (2 if row % 2 else 0) + rnd.randint(-1, 0)
            c = shirts[rnd.randrange(len(shirts))]
            td.rectangle((x, y + 1, x + 2, y + 2), fill=c)
            td.point((x + 1, y), fill=(200, 150, 110) if rnd.random() < 0.7 else (110, 70, 50))
    for x in range(0, PW, 64):
        img.paste(tile, (x, 0))
    # wall with boards
    d.rectangle((0, 17, PW - 1, 23), fill=(20, 40, 110))
    d.line((0, 17, PW - 1, 17), fill=(255, 206, 60))
    f = font('arialbd.ttf', 9)
    board = Image.new('RGB', (128, 6), (20, 40, 110))
    ImageDraw.Draw(board).text((30, -3), 'MEGA65', font=f, fill=(240, 240, 240))
    for x in range(0, PW, 128):
        img.paste(board, (x, 18))


def goalposts(img):
    """uprights at both end lines, standing up out of the field"""
    d = ImageDraw.Draw(img)
    gold, dark = (250, 214, 40), (150, 120, 20)
    for X in (0, 1920):
        def pos(Y):
            return PXC + (X - 960) * scale_of(Y), line_of(Y)
        bx, by = pos(426)
        # gooseneck: from the ground up 26 lines
        d.line((bx, by, bx, by - 26), fill=dark, width=2)
        # crossbar (across the field: from Y 376 to 476), raised 26 lines
        (ax, ay), (cx, cy) = pos(376), pos(476)
        d.line((ax, ay - 26, cx, cy - 26), fill=gold, width=1)
        for ux, uy in ((ax, ay - 26), (cx, cy - 26)):
            d.line((ux, uy, ux, uy - 46), fill=gold, width=1)


# ---- players (side view, facing right) ----------------------------------------------------

SS = 4
CW, CH = 16, 24


def canvas():
    return Image.new('RGBA', (CW * SS, int(CH * ASPECT * SS)), (0, 0, 0, 0))


def squash(im, w=CW, h=CH):
    small = im.resize((w, h), Image.LANCZOS)
    px = small.load()
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            px[x, y] = (r, g, b, 255) if a >= 110 else (0, 0, 0, 0)
    return small


def limb(d, x0, y0, ang, length, width, col):
    """a limb from (x0, y0) at ang degrees from straight down (positive = forward)"""
    a = math.radians(ang)
    x1, y1 = x0 + math.sin(a) * length, y0 + math.cos(a) * length
    d.line((x0, y0, x1, y1), fill=col, width=int(width))
    d.ellipse((x1 - width / 2, y1 - width / 2, x1 + width / 2, y1 + width / 2), fill=col)
    return x1, y1


def player(team, pose, raw=False):
    """pose: stand, run0..run3, stance, throw, dive, down, catch (raw: the big canvas)"""
    if raw:
        squash_ = squash
        globals()['squash'] = lambda im, *a: im
        try:
            return player(team, pose)
        finally:
            globals()['squash'] = squash_
    im = canvas()
    d = ImageDraw.Draw(im)
    s = SS
    ground = 43 * s
    cx = 7.5 * s
    dark = (24, 24, 28, 255)
    skin = (150, 102, 70, 255)
    jersey = team['jersey'] + (255,)
    pants = team['pants'] + (255,)
    sock = team['sock'] + (255,)
    d.ellipse((cx - 6 * s, ground - 1.6 * s, cx + 6 * s, ground + 1.6 * s), fill=(22, 56, 22, 255))
    if pose == 'down':
        y = ground - 3 * s
        d.line((1 * s, y, 10 * s, y), fill=jersey, width=int(5 * s))
        d.line((9 * s, y + 1 * s, 15 * s, y + 1.5 * s), fill=pants, width=int(3.4 * s))
        d.ellipse((-0.5 * s, y - 3.5 * s, 5.5 * s, y + 2.5 * s), fill=team['helmet'] + (255,), outline=dark)
        return squash(im)
    if pose == 'dive':
        y = ground - 7 * s
        d.line((2 * s, y + 3 * s, 9 * s, y), fill=pants, width=int(3.5 * s))
        d.line((7 * s, y, 13 * s, y - 2 * s), fill=jersey, width=int(5.5 * s))
        limb(d, 12 * s, y - 2 * s, 100, 4 * s, 2.2 * s, jersey)
        d.ellipse((11.5 * s, y - 7.5 * s, 16 * s, y - 2 * s), fill=team['helmet'] + (255,), outline=dark)
        return squash(im)
    lean = {'stand': 0, 'stance': 35, 'throw': -5, 'catch': -5}.get(pose, 12)
    hip_y = ground - (11 if pose != 'stance' else 8) * s
    legs = {'stand': (6, -6), 'run0': (32, -28), 'run1': (10, -8), 'run2': (-28, 32), 'run3': (-8, 10),
            'stance': (30, -20), 'throw': (20, -15), 'catch': (12, -10)}[pose]
    leg_len = (11 if pose != 'stance' else 8.5) * s
    # back leg (darker), then front leg
    for k, ang in enumerate((legs[1], legs[0])):
        col = shade(team['pants'], -40 if k == 0 else 0) + (255,)
        kx, ky = limb(d, cx, hip_y, ang, leg_len * 0.55, 3.4 * s, col)
        fx, fy = limb(d, kx, ky, ang - 10 if ang > 0 else ang + 5, leg_len * 0.5, 2.8 * s, sock)
        d.ellipse((fx - 1.2 * s, fy - 1 * s, fx + 2.6 * s, fy + 1 * s), fill=dark)
    # torso
    tl = 11 * s
    a = math.radians(lean)
    sx, sy = cx + math.sin(a) * tl, hip_y - math.cos(a) * tl
    d.line((cx, hip_y, sx, sy), fill=dark, width=int(7.4 * s))
    d.line((cx, hip_y, sx, sy), fill=jersey, width=int(6.4 * s))
    d.ellipse((sx - 3.8 * s, sy - 2.6 * s, sx + 3.8 * s, sy + 2.6 * s), fill=jersey, outline=dark)
    d.line((sx - 3 * s, sy, sx + 3 * s, sy), fill=team['trim'] + (255,), width=int(1.2 * s))
    # arms
    arms = {'stand': (8, -8), 'run0': (-40, 45), 'run1': (-10, 15), 'run2': (45, -40), 'run3': (15, -10),
            'stance': (-10, 0), 'throw': (-150, 60), 'catch': (-160, -150)}[pose]
    for k, ang in enumerate(arms):
        col = shade(team['jersey'], -40 if k == 0 else 0) + (255,)
        ex, ey = limb(d, sx, sy + 1 * s, ang, 4.5 * s, 2.4 * s, col)
        limb(d, ex, ey, ang + (20 if ang > -90 else -10), 4 * s, 1.9 * s, skin)
    # helmet
    hx, hy = sx + math.sin(a) * 4.5 * s + 0.8 * s, sy - math.cos(a) * 4.5 * s
    r = 4 * s
    d.ellipse((hx - r - 0.6 * s, hy - r - 0.6 * s, hx + r + 0.6 * s, hy + r + 0.6 * s), fill=dark)
    d.ellipse((hx - r, hy - r, hx + r, hy + r), fill=team['helmet'] + (255,))
    d.arc((hx - r * 0.8, hy - r * 0.8, hx + r * 0.8, hy + r * 0.8), 190, 300, fill=team['stripe'] + (255,),
          width=int(1.2 * s))
    d.ellipse((hx - r * 0.5, hy - r * 0.8, hx, hy - r * 0.35), fill=shade(team['helmet'], 70) + (255,))
    # face mask
    d.line((hx + r * 0.6, hy - r * 0.1, hx + r * 1.25, hy + r * 0.2), fill=team['mask'] + (255,), width=int(1.1 * s))
    d.line((hx + r * 0.5, hy + r * 0.5, hx + r * 1.2, hy + r * 0.55), fill=team['mask'] + (255,), width=int(1.1 * s))
    return squash(im)


POSES = ['stand', 'run0', 'run1', 'run2', 'run3', 'stance', 'throw', 'dive', 'down', 'catch']


def players():
    sheet = Image.new('RGBA', (CW * len(POSES), CH * len(KITS)), (0, 0, 0, 0))
    for row, team in enumerate(KITS):
        for k, pose in enumerate(POSES):
            sheet.alpha_composite(player(team, pose), (k * CW, row * CH))
    return sheet


# ---- misc: ball, shadow, markers --------------------------------------------------------

SHIM_EDGE = (8, 8, 12, 255)
SHIM_MARK = [[(k + 1, 254, 3, 255) for k in range(4)], [(254, k + 1, 3, 255) for k in range(4)]]


def misc():
    s = SS
    h = int(8 * ASPECT * s)
    cells = []
    for ang in (0, 30, -30, 90):
        b = Image.new('RGBA', (16 * s, h), (0, 0, 0, 0))
        big = Image.new('RGBA', (16 * s, 16 * s), (0, 0, 0, 0))
        d = ImageDraw.Draw(big)
        d.ellipse((3 * s, 5.2 * s, 13 * s, 10.8 * s), fill=(30, 16, 8, 255))
        d.ellipse((3.6 * s, 5.8 * s, 12.4 * s, 10.2 * s), fill=(140, 74, 32, 255))
        d.line((6 * s, 7.4 * s, 10 * s, 7.4 * s), fill=(240, 240, 230, 255), width=int(0.9 * s))
        big = big.rotate(ang, resample=Image.BICUBIC)
        b.alpha_composite(big.resize((16 * s, h)), (0, 0))
        cells.append(b)
    sh = Image.new('RGBA', (16 * s, h), (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse((4 * s, h * 0.55, 12 * s, h * 0.85), fill=(20, 48, 20, 255))
    cells.append(sh)
    for col in ((60, 230, 255), (255, 150, 30)):
        m = Image.new('RGBA', (16 * s, h), (0, 0, 0, 0))
        ImageDraw.Draw(m).ellipse((0.5 * s, h * 0.35, 15.5 * s, h * 0.95), outline=col + (255,), width=int(1.6 * s))
        cells.append(m)
    ar = Image.new('RGBA', (16 * s, h), (0, 0, 0, 0))
    ImageDraw.Draw(ar).polygon([(3 * s, 1 * s), (13 * s, 1 * s), (8 * s, h - 2 * s)], fill=(255, 240, 40, 255),
                               outline=(40, 30, 0, 255))
    cells.append(ar)
    # 8: the penalty flag, lying on the ground
    fl = Image.new('RGBA', (16 * s, h), (0, 0, 0, 0))
    fd = ImageDraw.Draw(fl)
    fd.ellipse((4 * s, h * 0.62, 12 * s, h * 0.9), fill=(20, 48, 20, 255))
    fd.polygon([(4 * s, h * 0.5), (10 * s, h * 0.35), (12.5 * s, h * 0.62), (6 * s, h * 0.8)],
               fill=(255, 214, 0, 255), outline=(150, 110, 0, 255))
    fd.polygon([(9 * s, h * 0.42), (12 * s, h * 0.3), (12.5 * s, h * 0.62)], fill=(200, 160, 0, 255))
    cells.append(fl)
    sheet = Image.new('RGBA', (16 * (len(cells) + 11 + 2), 8), (0, 0, 0, 0))
    for k, im in enumerate(cells):
        sheet.alpha_composite(squash(im, 16, 8), (k * 16, 0))
    # 9-17: the first-down line, 8 lines of it leaning -4..4 pixels; 18: its top 2 lines,
    # 19: its bottom 4 lines (drawn pixel by pixel, no smoothing)
    px = sheet.load()
    yellow, edge = (255, 226, 0, 255), (214, 170, 0, 255)
    for k in range(11):
        lean = k - 4 if k < 9 else 0
        rows = range(8) if k < 9 else (range(6, 8) if k == 9 else range(0, 4))
        for y in rows:
            x0 = 6 + int(round(lean * (y + 0.5) / 8))
            for x in range(x0, x0 + 3):
                px[(len(cells) + k) * 16 + x, y] = yellow if x == x0 + 1 else edge
    # 20, 21: the controlled player's triangle, green and red. Its inside is drawn in the
    # marker colours SHIM_MARK (diagonal bands 0-3) that the build maps to the palette
    # entries the game cycles every frame (the shimmer); the outline is near black
    for t in range(2):
        f = (len(cells) + 11 + t) * 16
        for y in range(7):
            x0, x1 = 1 + y, 14 - y
            for x in range(x0, x1 + 1):
                if y == 0 or x in (x0, x1):
                    px[f + x, y] = SHIM_EDGE
                else:
                    px[f + x, y] = SHIM_MARK[t][((x + y) // 2) % 4]
    return sheet


# ---- the referee (front view, 32 x 32 cells) ------------------------------------------------

REF_POSES = ['walk0', 'walk1', 'stand', 'fs0', 'fs1', 'offside', 'hold0', 'hold1', 'pi0', 'pi1',
             'pf0', 'pf1', 'mask0', 'mask1', 'delay', 'point']
# arm points in figure units (32 wide, 60 tall): image-left arm, image-right arm: (elbow, hand)
REF_ARMS = {
    'stand': (((9, 26), (9, 34)), ((23, 26), (23, 34))),
    'walk0': (((9, 26), (10, 33)), ((23, 25), (22, 31))),
    'walk1': (((9, 25), (10, 31)), ((23, 26), (22, 33))),
    'fs0': (((7, 25), (17, 23)), ((25, 28), (15, 28))),
    'fs1': (((7, 28), (17, 28)), ((25, 25), (15, 23))),
    'offside': (((5, 25), (11, 33)), ((27, 25), (21, 33))),
    'hold0': (((8, 27), (15, 24)), ((24, 29), (17, 25))),
    'hold1': (((8, 29), (15, 27)), ((24, 31), (17, 28))),
    'pi0': (((8, 22), (9, 17)), ((24, 22), (23, 17))),
    'pi1': (((6, 21), (6, 15)), ((26, 21), (26, 15))),
    'pf0': (((7, 10), (17, 3)), ((25, 10), (15, 1))),
    'pf1': (((7, 10), (13, 3)), ((25, 10), (19, 3))),
    'mask0': (((9, 26), (9, 34)), ((24, 20), (17, 13))),
    'mask1': (((9, 26), (9, 34)), ((24, 25), (17, 22))),
    'delay': (((8, 27), (21, 25)), ((24, 28), (11, 27))),
    'point': (((9, 26), (9, 34)), ((26, 16), (31, 15))),
}
OPEN_HANDS = ('pi0', 'pi1')


def referee(pose):
    s = 4
    im = Image.new('RGBA', (32 * s, 60 * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    black, white = (16, 16, 18, 255), (246, 246, 246, 255)
    skin, skin_d = (214, 160, 120, 255), (170, 120, 86, 255)

    def P(x, y):
        return x * s, y * s
    d.ellipse((P(9, 56.5) + P(23, 59.5)), fill=(22, 56, 22, 255))
    # legs: white knickers to the knee, black socks, black shoes
    walk = {'walk0': (0, -3), 'walk1': (-3, 0)}.get(pose, (0, 0))
    for (hx, kx, fx), lift in zip(((13, 13, 12.5), (19, 19, 19.5)), walk):
        d.line(P(hx, 34) + P(kx, 45 + lift / 2), fill=white, width=int(5 * s))
        d.line(P(kx, 45 + lift / 2) + P(fx, 55 + lift), fill=black, width=int(3.6 * s))
        d.ellipse(P(fx - 2.4, 54 + lift) + P(fx + 2.4, 58 + lift), fill=black)
    # torso: black and white stripes, black belt
    tor = Image.new('RGBA', im.size, (0, 0, 0, 0))
    ImageDraw.Draw(tor).polygon([P(10, 16), P(22, 16), P(21, 35), P(11, 35)], fill=(255, 255, 255, 255))
    stripes = Image.new('RGBA', im.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(stripes)
    for k in range(4):
        x = 8 + k * 4
        sd.rectangle(P(x, 14) + P(x + 2, 36), fill=black)
        sd.rectangle(P(x + 2, 14) + P(x + 4, 36), fill=white)
    im.paste(stripes, (0, 0), tor)
    d.rectangle(P(11, 33.5) + P(21, 35.5), fill=black)
    # head and cap
    d.rectangle(P(14.5, 12) + P(17.5, 16), fill=skin_d)
    d.ellipse(P(12, 4) + P(20, 14), fill=skin)
    d.chord(P(11.6, 3) + P(20.4, 11), 180, 360, fill=black)
    d.rectangle(P(11, 7) + P(21, 8), fill=black)
    d.line(P(16, 3.2) + P(16, 7), fill=white, width=int(0.8 * s))
    d.ellipse(P(14, 9) + P(15.2, 10.2), fill=black)
    d.ellipse(P(16.8, 9) + P(18, 10.2), fill=black)
    # arms: striped sleeve to the elbow, then the forearm and hand
    for (sx, sy), ((ex, ey), (hx, hy)) in zip(((11, 18), (21, 18)), REF_ARMS[pose]):
        d.line(P(sx, sy) + P(ex, ey), fill=black, width=int(4.2 * s))
        d.line(P(sx, sy) + P(ex, ey), fill=white, width=int(2.6 * s))
        d.line(P(ex, ey) + P(hx, hy), fill=skin, width=int(2.6 * s))
        r = 2.0 if pose in OPEN_HANDS else 1.6
        d.ellipse(P(hx - r, hy - r * 1.2) + P(hx + r, hy + r * 1.2), fill=skin, outline=skin_d)
    return im.resize((32, 32), Image.BOX)


def referee_sheet():
    sheet = Image.new('RGBA', (32 * len(REF_POSES), 32), (0, 0, 0, 0))
    for k, pose in enumerate(REF_POSES):
        cell = referee(pose)
        px = cell.load()
        for y in range(32):
            for x in range(32):
                r, g, b, a = px[x, y]
                px[x, y] = (r, g, b, 255) if a >= 110 else (0, 0, 0, 0)
        sheet.alpha_composite(cell, (k * 32, 0))
    return sheet


# ---- big banners: white letters, red outline, a dark shadow ------------------------------

BANNERS = ['TOUCHDOWN!', 'FIELD GOAL!', 'SAFETY!', 'INTERCEPTION!', 'FUMBLE!', 'SWITCH SIDES', 'HALF TIME!']
BANNER_W, BANNER_H = 568, 48


def banner(text):
    f = font('ariblk.ttf', 100)
    probe = ImageDraw.Draw(Image.new('RGBA', (8, 8)))
    bb = probe.textbbox((0, 0), text, font=f, stroke_width=9)
    tim = Image.new('RGBA', (bb[2] - bb[0] + 40, bb[3] - bb[1] + 40), (0, 0, 0, 0))
    ImageDraw.Draw(tim).text((20 - bb[0], 20 - bb[1]), text, font=f, fill=(255, 255, 255, 255),
                             stroke_width=9, stroke_fill=(220, 30, 30, 255))
    w = min(BANNER_W - 4, int(tim.width * (BANNER_H - 4) / tim.height * 2.1))
    tim = tim.resize((w, BANNER_H - 4), Image.LANCZOS)
    out = Image.new('RGBA', (BANNER_W, BANNER_H), (0, 0, 0, 0))
    x0 = (BANNER_W - 2 - w) // 2
    shadow = Image.new('RGBA', tim.size, (8, 8, 12, 255))
    out.paste(shadow, (x0 + 3, 4), tim)
    out.alpha_composite(tim, (x0, 1))
    px = out.load()
    for y in range(BANNER_H):                   # three colours, no smoothing
        for x in range(BANNER_W):
            r, g, b, a = px[x, y]
            if a < 128:
                px[x, y] = (0, 0, 0, 0)
            elif r < 60 and g < 60:
                px[x, y] = (8, 8, 12, 255)
            elif g > 150:
                px[x, y] = (255, 255, 255, 255)
            else:
                px[x, y] = (230, 50, 40, 255)
    return out


def big_text(text, h, stretch=2.1, ref=None):
    """text in the banners' style (white, red outline, dark shadow), h pixels tall, cropped:
    the final score screen's FINAL, its digits and the dash (build_assets.py final_page).
    ref: crop to that text's height instead (the dash, drawn to the digits' scale)"""
    f = font('ariblk.ttf', 100)
    probe = ImageDraw.Draw(Image.new('RGBA', (8, 8)))
    bb = probe.textbbox((0, 0), text, font=f, stroke_width=9)
    vb = probe.textbbox((0, 0), ref, font=f, stroke_width=9) if ref else bb
    top, bot = min(bb[1], vb[1]), max(bb[3], vb[3])
    tim = Image.new('RGBA', (bb[2] - bb[0] + 40, bot - top + 40), (0, 0, 0, 0))
    ImageDraw.Draw(tim).text((20 - bb[0], 20 - top), text, font=f, fill=(255, 255, 255, 255),
                             stroke_width=9, stroke_fill=(220, 30, 30, 255))
    box = tim.getbbox()
    if ref:
        box = (box[0], 20 + vb[1] - top, box[2], 20 + vb[3] - top)
    tim = tim.crop(box)
    w = int(tim.width * (h - 4) / tim.height * stretch)
    tim = tim.resize((w, h - 4), Image.LANCZOS)
    out = Image.new('RGBA', (w + 3, h), (0, 0, 0, 0))
    shadow = Image.new('RGBA', tim.size, (8, 8, 12, 255))
    out.paste(shadow, (3, 3), tim)
    out.alpha_composite(tim, (0, 0))
    px = out.load()
    for y in range(out.height):
        for x in range(out.width):
            r, g, b, a = px[x, y]
            if a < 128:
                px[x, y] = (0, 0, 0, 0)
            elif r < 60 and g < 60:
                px[x, y] = (8, 8, 12, 255)
            elif g > 150:
                px[x, y] = (255, 255, 255, 255)
            else:
                px[x, y] = (230, 50, 40, 255)
    return out


def banners():
    sheet = Image.new('RGBA', (BANNER_W, BANNER_H * len(BANNERS)), (0, 0, 0, 0))
    for k, t in enumerate(BANNERS):
        sheet.alpha_composite(banner(t), (0, k * BANNER_H))
    return sheet


# ---- the title picture (640 x 184; drawn at 640 x 345 square pixels, then squashed) -------

def title():
    W, H = 640, 345
    rnd = random.Random(1965)
    im = Image.new('RGB', (W, H))
    px = im.load()
    for y in range(H):                          # night sky
        t = y / 190
        c = (int(6 + 34 * t), int(8 + 14 * t), int(30 + 46 * t))
        for x in range(W):
            px[x, y] = c
    d = ImageDraw.Draw(im, 'RGBA')
    for _ in range(90):
        x, y = rnd.randrange(W), rnd.randrange(110)
        v = rnd.randint(120, 230)
        d.point((x, y), fill=(v, v, v + 20 if v < 236 else 255))
    # the far stands: a curved bowl full of people, flashes here and there
    horizon = 196
    d.polygon([(0, 150), (160, 128), (320, 122), (480, 128), (640, 150), (640, horizon), (0, horizon)],
              fill=(26, 24, 40))
    shirts = [(200, 40, 40), (240, 200, 60), (230, 230, 230), (40, 70, 170), (120, 120, 130),
              (60, 160, 220), (250, 140, 30), (60, 170, 80)]
    for y in range(132, horizon - 6, 3):
        for x in range(0, W, 3):
            top = 150 - (150 - 122) * (1 - ((x - 320) / 320) ** 2)
            if y < top + 3:
                continue
            if rnd.random() < 0.8:
                c = shirts[rnd.randrange(len(shirts))]
                k = 0.45 + 0.4 * (y - 130) / 70
                d.rectangle((x, y, x + 1, y + 1), fill=tuple(int(v * k) for v in c))
    for _ in range(40):
        x, y = rnd.randrange(W), rnd.randrange(136, horizon - 8)
        d.ellipse((x - 1, y - 1, x + 1, y + 1), fill=(255, 255, 240))
    d.rectangle((0, horizon - 8, W, horizon), fill=(20, 40, 110))
    d.line((0, horizon - 8, W, horizon - 8), fill=(255, 206, 60))
    bf = font('arialbd.ttf', 7)
    for x in range(10, W, 120):
        d.text((x, horizon - 7), 'MEGA65', font=bf, fill=(240, 240, 240))
    # light towers with glowing banks of lamps
    glow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    for cx in (60, 580):
        for r in range(70, 0, -4):
            a = int(60 * (1 - r / 70) ** 2)
            gd.ellipse((cx - r * 1.3, 40 - r, cx + r * 1.3, 40 + r), fill=(255, 250, 220, a))
    im.paste(Image.alpha_composite(im.convert('RGBA'), glow).convert('RGB'))
    d = ImageDraw.Draw(im, 'RGBA')
    for cx in (60, 580):
        d.line((cx, 52, cx, horizon - 8), fill=(60, 60, 74), width=4)
        d.rectangle((cx - 26, 26, cx + 26, 52), fill=(50, 50, 60))
        for ly in range(29, 50, 6):
            for lx in range(cx - 23, cx + 23, 6):
                d.ellipse((lx, ly, lx + 4, ly + 4), fill=(255, 255, 236))
    # the field in perspective: stripes and yard lines toward a vanishing point
    vx, vy = 320, -260
    def at(X, y):                               # X: -1..1 across the near edge at y = H
        return vx + (X * 900 - 0) * (y - vy) / (H - vy)
    for k in range(-12, 12):
        x0, x1 = k / 12, (k + 1) / 12
        col = (64, 140, 56) if k % 2 == 0 else (52, 120, 46)
        d.polygon([(at(x0, horizon), horizon), (at(x1, horizon), horizon), (at(x1, H), H), (at(x0, H), H)],
                  fill=col)
    for k in range(-12, 13):
        x0 = k / 12
        d.line((at(x0, horizon), horizon, at(x0, H), H), fill=(240, 240, 232), width=2)
    for y in range(horizon, H):                 # haze toward the stands
        a = int(120 * max(0, 1 - (y - horizon) / 60))
        d.line((0, y, W, y), fill=(30, 40, 60, a))
    # the players: a quarterback throwing (left), a receiver reaching (right)
    def silhouette(fig, scale, rim):
        fig = fig.resize((int(fig.width * scale), int(fig.height * scale)), Image.LANCZOS)
        a = fig.split()[3].point(lambda v: 255 if v > 100 else 0)
        out = Image.new('RGBA', fig.size, (0, 0, 0, 0))
        lit = Image.new('RGBA', fig.size, rim + (255,))
        out.paste(lit, (0, 0), a)
        inner = Image.new('L', fig.size, 0)
        inner.paste(a, (3, 2))
        inner = Image.composite(inner, Image.new('L', fig.size, 0), a)
        out.paste(Image.new('RGBA', fig.size, (10, 10, 18, 255)), (0, 0), inner)
        return out
    d = ImageDraw.Draw(im, 'RGBA')
    # the goalposts at the far end, and the ball on its way through them
    gold, dark = (255, 214, 40), (170, 130, 20)
    gx, base = 320, horizon + 26
    d.ellipse((gx - 20, base - 3, gx + 20, base + 3), fill=(30, 70, 30))
    d.line((gx, base, gx, base - 40), fill=dark, width=5)
    d.line((gx - 1, base, gx - 1, base - 40), fill=gold, width=2)
    d.line((gx - 70, base - 40, gx + 70, base - 40), fill=gold, width=4)
    for ux in (gx - 70, gx + 70):
        d.line((ux, base - 40, ux, base - 150), fill=gold, width=4)
        d.line((ux + 2, base - 40, ux + 2, base - 150), fill=dark, width=1)
    # the teams' logos (the decals' larger originals) in two rows across the field
    sheet = Image.open(os.path.join(OUT, 'logos_src.png')).convert('RGB')
    boxes = [b for b in DECALS if isinstance(b, tuple)]
    rows = [boxes[:8], boxes[8:]]
    for r, row in enumerate(rows):
        cy = 248 + r * 52
        step = W / len(row)
        for k, box in enumerate(row):
            lg = _title_logo(sheet.crop(box), int(step) - 14, 40)
            im.paste(lg, (int(step * k + (step - lg.width) / 2), int(cy - lg.height / 2)), lg)
    d = ImageDraw.Draw(im, 'RGBA')
    pts = [(90 + t * 240, 330 - 230 * t + 40 * t * t) for t in [i / 40 for i in range(41)]]
    for i in range(1, 34):
        d.line(pts[i - 1] + pts[i], fill=(255, 255, 255, 20 + i * 5), width=3)
    bx, by = pts[34]
    ball = Image.new('RGBA', (90, 90), (0, 0, 0, 0))
    bd = ImageDraw.Draw(ball)
    bd.ellipse((12, 30, 78, 60), fill=(126, 62, 24), outline=(40, 20, 8), width=3)
    bd.ellipse((22, 34, 50, 42), fill=(170, 96, 50))
    bd.line((32, 41, 58, 41), fill=(250, 250, 240), width=3)
    for lx in range(35, 58, 5):
        bd.line((lx, 37, lx, 45), fill=(250, 250, 240), width=2)
    ball = ball.rotate(35, resample=Image.BICUBIC)
    im.paste(ball, (int(bx - 45), int(by - 45)), ball)
    # the logo
    def logo_text(text, size, fill_top, fill_bot, stroke, sw):
        f = font('ariblk.ttf', size)
        bb = d.textbbox((0, 0), text, font=f, stroke_width=sw)
        w, h = bb[2] - bb[0], bb[3] - bb[1]
        mask = Image.new('L', (w + 8, h + 8), 0)
        ImageDraw.Draw(mask).text((4 - bb[0], 4 - bb[1]), text, font=f, fill=255)
        smask = Image.new('L', (w + 8, h + 8), 0)
        ImageDraw.Draw(smask).text((4 - bb[0], 4 - bb[1]), text, font=f, fill=255, stroke_width=sw,
                                   stroke_fill=255)
        grad = Image.new('RGB', (w + 8, h + 8))
        gp = grad.load()
        for y in range(h + 8):
            t = y / (h + 8)
            c = tuple(int(a + (b - a) * t) for a, b in zip(fill_top, fill_bot))
            if abs(t - 0.45) < 0.04:
                c = tuple(min(255, v + 60) for v in c)
            for x in range(w + 8):
                gp[x, y] = c
        layer = Image.new('RGBA', (w + 8, h + 8), (0, 0, 0, 0))
        layer.paste(Image.new('RGBA', layer.size, stroke + (255,)), (0, 0), smask)
        layer.paste(grad, (0, 0), mask)
        return layer
    top = logo_text('RETRO', 50, (120, 250, 255), (230, 80, 220), (40, 16, 90), 5)
    top = top.transform((top.width + 24, top.height), Image.AFFINE, (1, 0.25, -20, 0, 1, 0), Image.BICUBIC)
    big = logo_text('GRIDIRON', 74, (255, 236, 120), (230, 120, 20), (120, 10, 14), 6)
    bx0 = (W - big.width) // 2
    for layer, (x, y) in ((top, ((W - top.width) // 2, 4)), (big, (bx0, 56))):
        sh = Image.new('RGBA', layer.size, (0, 0, 0, 160))
        im.paste(sh, (x + 5, y + 6), layer.split()[3])
        im.paste(layer, (x, y), layer)
    return im.resize((640, 184), Image.LANCZOS)


# ---- helmets (options screen): one per kit, 96 x 48, facing right; decals per team -----

HELMET_W, HELMET_H = 96, 48
# per team (screens.asm's order): a box of logos_src.png (the user's logo sheet) or a text
DECALS = [(45, 110, 575, 235),      # MEGA65
          (605, 50, 825, 218),      # COMMODORE (the C= alone)
          (890, 100, 1215, 240),    # SINCLAIR
          (1385, 485, 1955, 670),   # ACORN
          (1830, 105, 2135, 245),   # MSX
          (655, 300, 1020, 445),    # IBM
          (1605, 50, 1820, 265),    # ATARI
          (100, 255, 310, 450),     # APPLE (the apple alone)
          (1240, 90, 1580, 255),    # SPECTRUM
          (390, 280, 595, 450),     # MACINTOSH (the face alone)
          (1695, 285, 2125, 440),   # AMIGA
          (230, 520, 785, 655),     # AMSTRAD
          (1035, 325, 1395, 445),   # TANDY
          (1425, 300, 1675, 460),   # CPC
          (855, 515, 1310, 660)]    # TRS-80
DECAL_W, DECAL_H = 64, 24
DECAL_BOX = (62, 22)                                    # the logo inside, outline included


def helmet(team):
    s = 4
    W, H = HELMET_W * s, int(HELMET_H * ASPECT * s)       # square-pixel canvas
    im = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    shell, dark = team['helmet'], shade(team['helmet'], -60)
    out = (16, 16, 20, 255)
    cx, cy, r = W * 0.41, H * 0.48, H * 0.40
    rx, ry = r * 1.06, r
    # the shell: a dome over the top, then (front to back) the brow, the face opening, the
    # jaw flap down to the chin, a near-straight bottom edge and the flared back at the neck
    import math
    pts = [(cx + rx * math.cos(math.radians(a)), cy + ry * math.sin(math.radians(a)))
           for a in range(160, 346, 5)]
    for fx, fy in ((1.00, -0.16), (0.93, -0.04), (0.66, 0.06), (0.62, 0.30), (0.70, 0.60),
                   (0.72, 0.88), (0.62, 1.00), (0.35, 0.92), (0.00, 0.80), (-0.45, 0.70),
                   (-0.80, 0.64), (-0.96, 0.66), (-1.00, 0.60), (-0.97, 0.48)):
        pts.append((cx + rx * fx, cy + ry * fy))
    d.polygon(pts, fill=shell + (255,))
    # shading: darker toward the bottom and the back, a highlight on top
    sh = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse((cx - rx * 1.1, cy - ry * 0.05, cx + rx * 1.1, cy + ry * 1.5), fill=dark + (110,))
    mask = Image.new('L', (W, H), 0)
    ImageDraw.Draw(mask).polygon(pts, fill=255)
    im.paste(Image.alpha_composite(im, sh), (0, 0), mask)
    d = ImageDraw.Draw(im)
    d.ellipse((cx - rx * 0.6, cy - ry * 0.9, cx + rx * 0.3, cy - ry * 0.5), fill=shade(shell, 80) + (255,))
    # the centre stripe over the top
    d.arc((cx - rx * 0.97, cy - ry * 0.95, cx + rx * 0.97, cy + ry * 0.95), 200, 330, fill=team['stripe'] + (255,),
          width=int(4.8 * s))
    # the bottom edge's rim, then the outline
    d.line([(cx + rx * fx, cy + ry * fy) for fx, fy in ((0.60, 0.95), (0.35, 0.87), (0.00, 0.75),
                                                        (-0.45, 0.65), (-0.80, 0.59))],
           fill=dark + (255,), width=int(2 * s), joint='curve')
    d.line(pts + [pts[0]], fill=out, width=int(1.6 * s), joint='curve')
    # the face mask: bars from the brow and the jaw out to a front upright, down to the chin
    mask_c = team['mask'] + (255,)
    fx = cx + rx * 1.36
    bars = [((cx + rx * 0.96, cy - ry * 0.06), (fx, cy + ry * 0.04)),
            ((cx + rx * 0.66, cy + ry * 0.36), (fx, cy + ry * 0.40)),
            ((cx + rx * 0.70, cy + ry * 0.70), (fx - rx * 0.03, cy + ry * 0.76)),
            ((fx, cy + ry * 0.02), (fx - rx * 0.08, cy + ry * 1.02)),
            ((fx - rx * 0.08, cy + ry * 1.02), (cx + rx * 0.66, cy + ry * 0.98)),
            ((cx + rx * 0.66, cy + ry * 0.10), (cx + rx * 0.72, cy + ry * 0.84))]
    for w, col in ((3.4, out), (2.0, mask_c)):
        for a, b in bars:
            d.line((a, b), fill=col, width=int(w * s))
    small = im.resize((HELMET_W, HELMET_H), Image.LANCZOS)
    px = small.load()
    for y in range(HELMET_H):
        for x in range(HELMET_W):
            r_, g, b, a = px[x, y]
            px[x, y] = (r_, g, b, 255) if a >= 110 else (0, 0, 0, 0)
    for y in range(HELMET_H):                       # (no lone pixels left by the resize)
        for x in range(HELMET_W):
            if px[x, y][3] and not any(0 <= x + dx < HELMET_W and 0 <= y + dy < HELMET_H and
                                       px[x + dx, y + dy][3] for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                px[x, y] = (0, 0, 0, 0)
    return small


def helmets():
    sheet = Image.new('RGBA', (HELMET_W, HELMET_H * len(KITS)), (0, 0, 0, 0))
    for k, team in enumerate(KITS):
        sheet.alpha_composite(helmet(team), (0, k * HELMET_H))
    return sheet


def _sticker(im):
    """a logo on black (RGB, square pixels) -> a DECAL_W x DECAL_H decal: fitted into
    DECAL_BOX with the screen's tall pixels, a dark outline round it, centred"""
    rgb = im.convert('RGB')
    alpha = rgb.convert('L').point(lambda v: 255 if v > 40 else 0)
    bb = alpha.getbbox()
    rgb, alpha = rgb.crop(bb), alpha.crop(bb)
    bw, bh = DECAL_BOX[0] - 2, DECAL_BOX[1] - 2
    k = min(bw / rgb.width, bh * ASPECT / rgb.height)
    w, h = max(1, round(rgb.width * k)), max(1, round(rgb.height * k / ASPECT))
    src = rgb.copy()
    src.putalpha(alpha)
    small = src.resize((w, h), Image.LANCZOS)
    out = Image.new('RGBA', (DECAL_W, DECAL_H), (0, 0, 0, 0))
    x0, y0 = (DECAL_W - w) // 2, (DECAL_H - h) // 2
    sp = small.load()
    op = out.load()
    on = [[sp[x, y][3] >= 100 for x in range(w)] for y in range(h)]
    for y in range(h):                                  # the outline: 1 px round the logo
        for x in range(w):
            if on[y][x]:
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        op[x0 + x + dx, y0 + y + dy] = (16, 16, 20, 255)
    for y in range(h):
        for x in range(w):
            if on[y][x]:
                r, g, b, a = sp[x, y]
                op[x0 + x, y0 + y] = (r, g, b, 255)
    return out


def _title_logo(im, bw, bh):
    """a logo on black (square pixels) -> fitted into bw x bh, black see-through, with a
    2 px dark outline (the title picture)"""
    rgb = im.convert('RGB')
    alpha = rgb.convert('L').point(lambda v: 255 if v > 40 else 0)
    bb = alpha.getbbox()
    rgb, alpha = rgb.crop(bb), alpha.crop(bb)
    k = min((bw - 4) / rgb.width, (bh - 4) / rgb.height)
    w, h = max(1, round(rgb.width * k)), max(1, round(rgb.height * k))
    src = rgb.copy()
    src.putalpha(alpha)
    small = src.resize((w, h), Image.LANCZOS)
    a = small.split()[3].point(lambda v: 255 if v >= 110 else 0)
    out = Image.new('RGBA', (w + 4, h + 4), (0, 0, 0, 0))
    edge = Image.new('L', out.size, 0)
    for dy in range(5):
        for dx in range(5):
            if abs(dx - 2) + abs(dy - 2) <= 3:
                edge.paste(255, (dx, dy, dx + w, dy + h), a)
    out.paste((14, 14, 22, 255), (0, 0), edge)
    out.paste(small.convert('RGB'), (2, 2), a)
    return out


def decal(spec, sheet=None):
    if isinstance(spec, tuple):
        return _sticker(sheet.crop(spec))
    f = font('ariblk.ttf', 60)
    probe = ImageDraw.Draw(Image.new('RGBA', (8, 8)))
    bb = probe.textbbox((0, 0), spec, font=f)
    tim = Image.new('RGB', (bb[2] - bb[0] + 20, bb[3] - bb[1] + 20), (0, 0, 0))
    ImageDraw.Draw(tim).text((10 - bb[0], 10 - bb[1]), spec, font=f, fill=(255, 255, 255))
    return _sticker(tim)


def decals():
    src = Image.open(os.path.join(OUT, 'logos_src.png')).convert('RGB')
    sheet = Image.new('RGBA', (DECAL_W * len(DECALS), DECAL_H), (0, 0, 0, 0))
    for k, t in enumerate(DECALS):
        sheet.alpha_composite(decal(t, src), (k * DECAL_W, 0))
    return sheet


FINAL_H = 40                    # final.png: FINAL (rows 0..39), the digits 0..9, then the dash
DIGIT_W, DIGIT_H = 64, 48       # a digit's cell (8 x 6 characters)


def final():
    """the final score screen: FINAL and the dash between the scores, drawn on the board,
    and the score's digits (build_assets.py puts them on the board's colour; src/stats.asm
    writes the digits' characters into the map)"""
    sheet = Image.new('RGBA', (10 * DIGIT_W, FINAL_H + 2 * DIGIT_H), (0, 0, 0, 0))
    t = big_text('FINAL', FINAL_H)
    sheet.alpha_composite(t, ((sheet.width - t.width) // 2, 0))
    stretch = 2.1
    while True:
        digs = [big_text(str(d), DIGIT_H, stretch) for d in range(10)]
        if max(g.width for g in digs) <= DIGIT_W - 2:
            break
        stretch -= 0.05
    for d, g in enumerate(digs):
        sheet.alpha_composite(g, (d * DIGIT_W + (DIGIT_W - g.width) // 2, FINAL_H))
    dash = big_text('-', DIGIT_H, stretch, ref='0')             # the digits' size and height
    sheet.alpha_composite(dash, ((DIGIT_W - dash.width) // 2, FINAL_H + DIGIT_H))
    return sheet


PARTS = {'helmets': helmets, 'decals': decals, 'field': field, 'players': players, 'misc': misc, 'referee': referee_sheet,
         'banners': banners, 'title': title, 'final': final}


def main():
    import sys
    os.makedirs(OUT, exist_ok=True)
    for name in sys.argv[1:] or list(PARTS):
        PARTS[name]().save(os.path.join(OUT, name + '.png'))
        print('wrote', name + '.png')


if __name__ == '__main__':
    main()
