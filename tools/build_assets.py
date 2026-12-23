"""Build-time asset compiler: src/assets -> src/gen + target/assets. build.bat runs it.

Reads (made by tools/art.py and tools/crowd.py, then free to edit by hand):
  field.png     2112 x 184 field picture; the end zones are painted EZ_KEY (magenta) with
                white letters: their mixes become a palette ramp in the home kit's colour
  players.png   16 x 24 player cells: 10 frames a row, one row per kit (art.py KITS)
  misc.png      16 x 8 cells: ball x4, shadow, P1 / P2 rings, arrow, flag, first-down line,
                the green and red triangles (frames 20, 21: their bands are cycled colours)
  referee.png   32 x 32 cells: the referee's walk and signals (art.py REF_POSES)
  banners.png   568 x 48 rows: TOUCHDOWN!, FIELD GOAL!, SAFETY!, INTERCEPTION!, FUMBLE!,
                SWITCH SIDES, HALF TIME! (art.py BANNERS)
  title.png     640 x 184 title picture
  final.png     640 x 136: FINAL (40 rows), the digits 0-9 in 64 x 48 cells, then the dash
                (the final score screen; white / red / near black, the rest see-through)
  crowd_murmur.wav, crowd_roar.wav (10000 Hz), whistle.wav (16000 Hz), 8-bit mono
Writes:
  src/gen/palette.asm   256 colours (the field's; see the layout below), the title's 168
  src/gen/assets.asm    sizes, frame layout, attic and chip addresses (constants only)
  src/gen/tables.asm    kit palettes and colours, banner tile counts (data: included last)
  src/gen/manifest.asm  packed files and their attic addresses (lib/files/manifest.asm)
  target/assets/*       the packed files, and files.txt for build.bat
Palette: 0-15 fixed (FIXED), 16-23 the end-zone ramp (set at run time from the home kit),
  24-183 the field (the title picture uses 16-183 while it shows), 184-207 the home kit,
  208-231 the away kit (both set at run time), 232-254 ball, markers, flag and referee.
  255 stays unused: FCM pixel $FF takes the cell's colour-RAM colour (the HUD glyphs).
Formats (src/assets/README.md):
  FTILE*  the field's distinct 8x8 characters, 64 bytes each, copied to TILE_CHIP
  FMAP*   264 x 23 words: the screen character number of each field cell
  KITS*   for each kit, its 10 player frames twice: drawn with the home colours (184..),
          then with the away colours (208..): KIT_BYTES each
  SPRCHR* the misc frames. A frame of W columns x H rows is 1 + W * (H + 1) characters:
          a blank, then each column's H characters and a blank (RRB GOTOX Y-offset)
  REFCHR* each referee pose as two 16-px halves (left, right) of 2 x 4 characters
  BANNR*  each banner at BANNER_STRIDE: a 71 x 6 byte map (tile numbers, 0 = blank), padded
          to 512 bytes, then its tiles
  TTILE*, TMAP*  the title's tiles (loaded over the field tiles) and its 81 x 23 word map
  WHSTL*  the whistle loop, 8-bit signed
"""
import os
import sys
import wave

from PIL import Image

import m65assets as m

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from art import (KITS, REF_POSES, BANNERS, BANNER_W, BANNER_H, EZ_KEY, HELMET_W, HELMET_H,  # noqa: E402
                 DECALS, DECAL_W, DECAL_H, FINAL_H, DIGIT_W, DIGIT_H)
import playbook_art  # noqa: E402

A = m.SRC_ASSETS
FIXED = [
    (0, 0, 0),          # 0  black / see-through in sprites
    (255, 255, 255),    # 1  white
    (14, 20, 44),       # 2  HUD panel
    (36, 48, 92),       # 3  HUD panel light
    (255, 220, 40),     # 4  yellow
    (230, 50, 40),      # 5  red
    (40, 120, 255),     # 6  line of scrimmage blue
    (255, 226, 0),      # 7  first-down yellow
    (150, 150, 160),    # 8  grey
    (226, 60, 56),      # 9  home colour (text; set from the kit at run time)
    (90, 140, 255),     # 10 away colour (text; set from the kit at run time)
    (90, 230, 90),      # 11 green
    (255, 150, 30),     # 12 orange
    (60, 230, 255),     # 13 cyan
    (70, 70, 84),       # 14 dark grey
    (8, 8, 12),         # 15 near black
]
EZ_RAMP = 8
PAL_EZ = 16
PAL_FIELD = PAL_EZ + 2 * EZ_RAMP       # the left end zone's ramp, then the right one's
FIELD_COLOURS = 144
PAL_SHIM = PAL_FIELD + FIELD_COLOURS    # 176: the triangle's 4 green and 4 red bands (cycled)
SHIM_N = 4
TITLE_COLOURS = 168                     # entries 16..183
KIT_COLOURS = 24
PAL_HOME = PAL_SHIM + 2 * SHIM_N        # 184
PAL_AWAY = PAL_HOME + KIT_COLOURS       # 208
PAL_MISC = PAL_AWAY + KIT_COLOURS       # 232
MISC_COLOURS = 255 - PAL_MISC           # 23

ATTIC_TILES = 0x8000000
ATTIC_MAP = 0x8040000
ATTIC_SPRCHR = 0x8050000
ATTIC_CROWD0 = 0x8060000
ATTIC_CROWD1 = 0x8070000
ATTIC_KITS = 0x8080000
ATTIC_REF = 0x80B0000
ATTIC_BANNERS = 0x8140000                # (after the decals; 5 x $4000)
ATTIC_TTILES = 0x80D0000
ATTIC_TMAP = 0x80F0000
ATTIC_WHISTLE = 0x80F8000
ATTIC_HELMS = 0x8100000
ATTIC_DECALS = 0x8130000                # (the helmets take 135 KB)
BANNER_STRIDE = 0x4000
ATTIC_BOOK = 0x8160000                  # the playbook pages, BOOK_STRIDE each
BOOK_STRIDE = 0x20000
BOOK_MAP_SPACE = 0x1000                 # each page: its 81 x 23 word map, then its tiles
CROWD_RATE = 10000
WHISTLE_RATE = 16000
CROWD_MAX = 0x6000                      # each loop's chip-RAM space (src/sound.asm:
CROWD_CHIP = 0x50000                    # $50000 and $56000, below the map at $5C000)
WHISTLE_MAX = 0x1000                    # chip $5F000 (after the field map)

TILE_CHIP = 0x20000         # the tiles; after them the overlay area (banner tiles or the
TILE_END = CROWD_CHIP       # staged referee frames) up to the crowd loops
REF_STAGE_CHARS = 6 * 22    # walk x2, stand, two signal frames, pointing

COLS, ROWS = 264, 23
PLAYER_FRAMES = 10
PLAYER_FRAME_CHARS = 9
KIT_BYTES = PLAYER_FRAMES * PLAYER_FRAME_CHARS * 64
MISC_FRAMES = 22
MISC_PLAIN = 20                         # frames 20, 21: the shimmer triangles (own colours)
REF_FRAMES = len(REF_POSES)
BANNER_COLS, BANNER_ROWS = BANNER_W // 8, BANNER_H // 8


def read_wav(name, rate, limit):
    """an 8-bit mono WAV -> 8-bit signed bytes"""
    with wave.open(os.path.join(A, name), 'rb') as w:
        if (w.getframerate(), w.getsampwidth(), w.getnchannels()) != (rate, 1, 1):
            raise SystemExit('%s: must be %d Hz, 8-bit mono' % (name, rate))
        data = w.readframes(w.getnframes())
    if len(data) > limit:
        raise SystemExit('%s: over %d samples' % (name, limit))
    return bytes((b - 128) & 255 for b in data)


def rgb_quant(img_rgba, ncol):
    """quantize the opaque pixels of an RGBA picture -> (palette list, lookup dict)"""
    px = [p[:3] for p in img_rgba.getdata() if p[3] >= 128]
    strip = Image.new('RGB', (len(px), 1))
    strip.putdata(px)
    q = strip.quantize(colors=ncol, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    pal = q.getpalette()[:ncol * 3]
    pal = [tuple(pal[i * 3:i * 3 + 3]) for i in range(ncol)]
    pal += [(0, 0, 0)] * (ncol - len(pal))
    lookup = {}
    for c, i in zip(px, q.getdata()):
        lookup[c] = i
    return pal, lookup


def ez_level(p):
    """an end-zone pixel (a mix of EZ_KEY magenta and white) -> ramp step 0..7, else None"""
    r, g, b = p
    if r >= 200 and b >= 200 and r - g >= 14:
        return min(EZ_RAMP - 1, int(g * EZ_RAMP / (r - 10)))
    return None


def tiles_of(idx, width, rows, cols, base_char, stride_cols=None, blank_last=False):
    """an indexed picture -> (tiles, map of character numbers)"""
    tiles, tile_of, cmap = [], {}, []
    for k in range(rows):
        for c in range(cols):
            t = bytes(idx[(k * 8 + y) * width + c * 8 + x] for y in range(8) for x in range(8))
            if t not in tile_of:
                tile_of[t] = len(tiles)
                tiles.append(t)
            cmap.append(base_char + tile_of[t])
        if blank_last:
            t = bytes(64)
            if t not in tile_of:
                tile_of[t] = len(tiles)
                tiles.append(t)
            cmap.append(base_char + tile_of[t])
    return tiles, cmap


FIN_ROW0 = 16                           # the final score screen's digits: rows 16..21
FIN_TEXT_Y = 80                         # FINAL: rows 10..14 (the helmets 1..6, the names 8)


def final_page():
    """the final score screen: the board with FINAL in the middle and chalk lines between
    the teams (the game draws the helmets, the names and the score); and the digits' tiles,
    every character of every digit in order (not shared: the game works out their numbers)"""
    sheet = Image.open(os.path.join(A, 'final.png')).convert('RGBA')
    assert sheet.size == (10 * DIGIT_W, FINAL_H + 2 * DIGIT_H), 'final.png is the wrong size'
    board = playbook_art.BOARD

    def ink(p):
        r, g, b, a = p
        if a < 128:
            return board
        if r < 60 and g < 60:
            return 15
        return 1 if g > 150 else 5

    page = Image.new('P', (640, 184), board)
    word = sheet.crop((0, 0, sheet.width, FINAL_H))
    page.putdata([ink(word.getpixel((x, y - FIN_TEXT_Y))) if FIN_TEXT_Y <= y < FIN_TEXT_Y + FINAL_H else
                  board for y in range(184) for x in range(640)])
    from PIL import ImageDraw
    d = ImageDraw.Draw(page)
    d.line([(320, 6), (320, 72)], fill=playbook_art.CHALK)          # between the helmets
    d.rectangle([16, 2, 623, 181], outline=playbook_art.DARK)
    dash = sheet.crop((0, FINAL_H + DIGIT_H, DIGIT_W, FINAL_H + 2 * DIGIT_H))   # between the scores,
    x0, y0 = 320 - DIGIT_W // 2, FIN_ROW0 * 8 - 3                    # centred on the middle line
    # (3 up: the font's hyphen sits a little below the digits' middle)
    for y in range(DIGIT_H):
        for x in range(DIGIT_W):
            p = dash.getpixel((x, y))
            if p[3] >= 128:
                page.putpixel((x0 + x, y0 + y), ink(p))
    tiles = []
    for dg in range(10):
        for r in range(DIGIT_H // 8):
            for c in range(DIGIT_W // 8):
                tiles.append(bytes(ink(sheet.getpixel((dg * DIGIT_W + c * 8 + x, FINAL_H + r * 8 + y)))
                                   for y in range(8) for x in range(8)))
    return page, tiles


def field_data():
    img = Image.open(os.path.join(A, 'field.png')).convert('RGB')
    assert img.size == (COLS * 8, ROWS * 8), 'field.png must be %d x %d' % (COLS * 8, ROWS * 8)
    px = list(img.getdata())
    levels = [ez_level(p) for p in px]
    plain = img.copy()
    plain.putdata([(44, 104, 44) if lv is not None else p for p, lv in zip(px, levels)])
    q = plain.quantize(colors=FIELD_COLOURS, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    pal = q.getpalette()[:FIELD_COLOURS * 3]
    pal = [tuple(pal[i * 3:i * 3 + 3]) for i in range(FIELD_COLOURS)]
    half = COLS * 8 // 2
    idx = [PAL_EZ + lv + (EZ_RAMP if n % (COLS * 8) >= half else 0) if lv is not None else PAL_FIELD + i
           for n, (i, lv) in enumerate(zip(q.getdata(), levels))]
    tiles, fmap = tiles_of(idx, COLS * 8, ROWS, COLS, TILE_CHIP // 64)
    return pal, tiles, fmap


def title_data():
    img = Image.open(os.path.join(A, 'title.png')).convert('RGB')
    assert img.size == (640, 184), 'title.png must be 640 x 184'
    q = img.quantize(colors=TITLE_COLOURS, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.FLOYDSTEINBERG)
    pal = q.getpalette()[:TITLE_COLOURS * 3]
    pal = [tuple(pal[i * 3:i * 3 + 3]) for i in range(TITLE_COLOURS)]
    pal += [(0, 0, 0)] * (TITLE_COLOURS - len(pal))
    idx = [PAL_EZ + i for i in q.getdata()]
    return pal, tiles_of(idx, 640, 23, 80, TILE_CHIP // 64, blank_last=True)


def cell_chars(cell, index, w_chars, h_chars):
    """one sprite cell (RGBA image) -> the frame's characters (blank, column, blank, ...)"""
    blank = bytes(64)
    out = bytearray(blank)
    px = cell.load()
    for cx in range(w_chars):
        for cy in range(h_chars):
            ch = bytearray(64)
            for y in range(8):
                for x in range(8):
                    p = px[cx * 8 + x, cy * 8 + y]
                    if p[3] >= 128:
                        ch[y * 8 + x] = index(p[:3])
            out += ch
        out += blank
    return bytes(out)


def obj_columns(img, index, rows):
    """a picture 16*n wide -> its n 16-px objects, each 1 + 2 * (rows + 1) characters"""
    out = bytearray()
    for o in range(img.width // 16):
        out += cell_chars(img.crop((o * 16, 0, o * 16 + 16, rows * 8)), index, 2, rows)
    return bytes(out)


def kit_data(players, helms):
    """-> (24-colour palettes, the KITS bytes, the HELMS bytes): each kit's players and
    helmet share its colours"""
    pals, data, hdata = [], bytearray(), bytearray()
    for k in range(len(KITS)):
        row = players.crop((0, k * 24, PLAYER_FRAMES * 16, k * 24 + 24))
        hel = helms.crop((0, k * HELMET_H, HELMET_W, (k + 1) * HELMET_H))
        both = Image.new('RGBA', (max(row.width, hel.width), 24 + HELMET_H), (0, 0, 0, 0))
        both.paste(row, (0, 0))
        both.paste(hel, (0, 24))
        pal, look = rgb_quant(both, KIT_COLOURS)
        pals.append(pal)
        for base in (PAL_HOME, PAL_AWAY):
            for f in range(PLAYER_FRAMES):
                cell = row.crop((f * 16, 0, f * 16 + 16, 24))
                data += cell_chars(cell, lambda c: base + look[c], 2, 3)
            hdata += obj_columns(hel, lambda c: base + look[c], HELMET_H // 8)
    return pals, bytes(data), bytes(hdata)


def banner_data(sheet):
    """-> [(map bytes, tiles)] per banner; tile 0 is blank"""
    out = []
    look = {(255, 255, 255): 1, (230, 50, 40): 5, (8, 8, 12): 15}
    for b in range(len(BANNERS)):
        img = sheet.crop((0, b * BANNER_H, BANNER_W, (b + 1) * BANNER_H))
        px = img.load()
        tiles, tile_of, bmap = [bytes(64)], {bytes(64): 0}, bytearray()
        for cy in range(BANNER_ROWS):
            for cx in range(BANNER_COLS):
                t = bytes(look[px[cx * 8 + x, cy * 8 + y][:3]] if px[cx * 8 + x, cy * 8 + y][3] >= 128 else 0
                          for y in range(8) for x in range(8))
                if t not in tile_of:
                    tile_of[t] = len(tiles)
                    tiles.append(t)
                bmap.append(tile_of[t])
        assert len(tiles) < 256
        out.append((bytes(bmap), tiles))
    return out


def build():
    fpal, tiles, fmap = field_data()
    tpal, (ttiles, tmap) = title_data()
    players = Image.open(os.path.join(A, 'players.png')).convert('RGBA')
    assert players.height == 24 * len(KITS), 'players.png needs a row for each of the %d kits' % len(KITS)
    misc = Image.open(os.path.join(A, 'misc.png')).convert('RGBA')
    ref = Image.open(os.path.join(A, 'referee.png')).convert('RGBA')
    dec = Image.open(os.path.join(A, 'decals.png')).convert('RGBA')
    helms = Image.open(os.path.join(A, 'helmets.png')).convert('RGBA')
    assert misc.width >= MISC_FRAMES * 16 and ref.width >= REF_FRAMES * 32
    assert dec.width >= DECAL_W * len(DECALS) and helms.height >= HELMET_H * len(KITS)
    both = Image.new('RGBA', (max(misc.width, ref.width), 8 + 32), (0, 0, 0, 0))
    both.paste(misc.crop((0, 0, MISC_PLAIN * 16, 8)), (0, 0))
    both.paste(ref, (0, 8))
    mpal, mlook = rgb_quant(both, MISC_COLOURS)
    # the decals have their own colours, in the misc entries while the options screen shows
    dpal, dlook = rgb_quant(dec, MISC_COLOURS)

    def mindex(c):
        return PAL_MISC + mlook[c]

    def sindex(c):
        if c == (8, 8, 12):
            return 15
        if c[2] == 3 and 254 in c[:2]:
            green = c[1] == 254
            return PAL_SHIM + (0 if green else SHIM_N) + (c[0] if green else c[1]) - 1
        raise SystemExit('misc.png: colour %s in a triangle frame' % (c,))

    pal = FIXED + [m.mix((255, 0, 255), (255, 255, 255), i / (EZ_RAMP - 1)) for i in range(EZ_RAMP)] * 2 + fpal
    pal += [(60, 220, 60)] * SHIM_N + [(230, 40, 40)] * SHIM_N
    pal += [(0, 0, 0)] * (2 * KIT_COLOURS) + mpal
    assert len(pal) <= 255

    kpals, kits, helm_b = kit_data(players, helms)
    dec_b = bytearray()
    for k in range(len(DECALS)):
        dec_b += obj_columns(dec.crop((k * DECAL_W, 0, (k + 1) * DECAL_W, DECAL_H)),
                             lambda c: PAL_MISC + dlook[c], DECAL_H // 8)

    misc_b = bytearray()
    for f in range(MISC_FRAMES):
        misc_b += cell_chars(misc.crop((f * 16, 0, f * 16 + 16, 8)), mindex if f < MISC_PLAIN else sindex, 2, 1)
    ref_b = bytearray()
    for f in range(REF_FRAMES):
        for half in range(2):
            ref_b += cell_chars(ref.crop((f * 32 + half * 16, 0, f * 32 + half * 16 + 16, 32)), mindex, 2, 4)
    ref_frame_bytes = len(ref_b) // REF_FRAMES

    ban = banner_data(Image.open(os.path.join(A, 'banners.png')).convert('RGBA'))
    ban_b = bytearray()
    for bmap, btiles in ban:
        part = bytearray(bmap) + bytes(512 - len(bmap)) + b''.join(btiles)
        assert len(part) <= BANNER_STRIDE
        ban_b += part + bytes(BANNER_STRIDE - len(part))

    ovl_chip = (TILE_CHIP + len(tiles) * 64 + 255) & ~255
    ovl_chars = (TILE_END - ovl_chip) // 64
    helm_chars = len(helm_b) // 64 // (2 * len(KITS))
    dec_chars = len(dec_b) // 64 // len(DECALS)
    need = max(REF_STAGE_CHARS, max(len(t) for _, t in ban), 2 * (helm_chars + dec_chars))
    assert need <= ovl_chars, 'field tiles leave %d overlay characters, %d needed' % (ovl_chars, need)
    assert len(ttiles) * 64 <= TILE_END - TILE_CHIP, 'too many title characters'

    # the playbook pages: drawn in the fixed colours, so they need no palette of their own
    pages, book_off = playbook_art.book_pages()
    book_parts, book_tiles = [], []
    fin_page, fin_digits = final_page()
    for p, img in enumerate(pages + [playbook_art.stats_page(), fin_page]):  # (the stats, the final)
        ptiles, pmap = tiles_of(list(img.getdata()), 640, 23, 80, TILE_CHIP // 64, blank_last=True)
        if img is fin_page:                     # the digits' characters follow, in order
            fin_dchar0 = TILE_CHIP // 64 + len(ptiles)
            ptiles = ptiles + fin_digits
            assert TILE_CHIP + len(ptiles) * 64 <= ovl_chip, \
                'the final score page runs into the overlay area (the helmets go there)'
        pm = b''.join(bytes([t & 255, t >> 8]) for t in pmap)
        part = pm + bytes(BOOK_MAP_SPACE - len(pm)) + b''.join(ptiles)
        assert len(part) <= BOOK_STRIDE and len(ptiles) * 64 <= TILE_END - TILE_CHIP, 'playbook page too big'
        book_parts.append(('BOOK%d' % p, part, ATTIC_BOOK + p * BOOK_STRIDE))
        book_tiles.append(len(ptiles))

    fmap_b = b''.join(bytes([t & 255, t >> 8]) for t in fmap)
    tmap_b = b''.join(bytes([t & 255, t >> 8]) for t in tmap)
    crowd = [read_wav('crowd_murmur.wav', CROWD_RATE, CROWD_MAX), read_wav('crowd_roar.wav', CROWD_RATE, CROWD_MAX)]
    whistle = read_wav('whistle.wav', WHISTLE_RATE, WHISTLE_MAX)

    m.write_palette(pal)
    with open(os.path.join(m.GEN, 'palette.asm'), 'a') as f:
        f.write('\n'.join(m.asm_bytes('title_rgb', bytes(c for rgb in tpal for c in rgb))) + '\n')

    files = []
    areas = []
    for prefix, data, attic in (('FTILE', b''.join(tiles), ATTIC_TILES), ('FMAP', fmap_b, ATTIC_MAP),
                                ('SPRCHR', bytes(misc_b), ATTIC_SPRCHR),
                                ('CRWDM', crowd[0], ATTIC_CROWD0), ('CRWDR', crowd[1], ATTIC_CROWD1),
                                ('KITS', kits, ATTIC_KITS), ('REFCHR', bytes(ref_b), ATTIC_REF),
                                ('BANNR', bytes(ban_b), ATTIC_BANNERS),
                                ('TTILE', b''.join(ttiles), ATTIC_TTILES), ('TMAP', tmap_b, ATTIC_TMAP),
                                ('WHSTL', whistle, ATTIC_WHISTLE),
                                ('HELMS', helm_b, ATTIC_HELMS), ('DECAL', bytes(dec_b), ATTIC_DECALS),
                                *book_parts):
        for name, off, ln in m.write_parts(prefix, data):
            files.append((name, attic + off, ln))
        areas.append((attic, attic + len(data), prefix))
    areas.sort()
    for (a0, a1, n0), (b0, b1, n1) in zip(areas, areas[1:]):
        assert a1 <= b0, 'attic: %s ($%07x-$%07x) runs into %s ($%07x)' % (n0, a0, a1, n1, b0)
    m.write_manifest(files)

    m.write_gen('assets.asm', [
        'FIELD_TILES             = %d' % len(tiles),
        'FIELD_COLS              = %d' % COLS,
        'FIELD_ROWS              = %d' % ROWS,
        'TILE_CHIP               = $%05x' % TILE_CHIP,
        'OVL_CHIP                = $%05x   ; banner tiles or staged referee frames' % ovl_chip,
        'OVL_CHARS               = %d' % ovl_chars,
        'ATTIC_TILES             = $%07x' % ATTIC_TILES,
        'ATTIC_MAP               = $%07x' % ATTIC_MAP,
        'ATTIC_SPRCHR            = $%07x' % ATTIC_SPRCHR,
        'ATTIC_KITS              = $%07x' % ATTIC_KITS,
        'ATTIC_REF               = $%07x' % ATTIC_REF,
        'ATTIC_BANNERS           = $%07x' % ATTIC_BANNERS,
        'ATTIC_TTILES            = $%07x' % ATTIC_TTILES,
        'ATTIC_TMAP              = $%07x' % ATTIC_TMAP,
        'ATTIC_WHISTLE           = $%07x' % ATTIC_WHISTLE,
        'TILE_BYTES              = %d' % (len(tiles) * 64),
        'MAP_BYTES               = %d' % len(fmap_b),
        'TTILE_BYTES             = %d' % (len(ttiles) * 64),
        'TMAP_BYTES              = %d' % len(tmap_b),
        'TMAP_ROW_BYTES          = %d' % (81 * 2),
        'SPRCHR_BYTES            = %d   ; the misc frames' % len(misc_b),
        'KITS_N                  = %d' % len(KITS),
        'KIT_BYTES               = %d   ; one side of one kit' % KIT_BYTES,
        'KIT_COLOURS             = %d' % KIT_COLOURS,
        'PLAYER_FRAMES           = %d   ; stand, run x4, stance, throw, dive, down, catch' % PLAYER_FRAMES,
        'PLAYER_FRAME_CHARS      = %d   ; 2 columns x 3 rows' % PLAYER_FRAME_CHARS,
        'MISC_FRAME_CHARS        = 5    ; 2 columns x 1 row',
        'MISC_FRAMES             = %d' % MISC_FRAMES,
        'REF_FRAMES              = %d' % REF_FRAMES,
        'REF_FRAME_BYTES         = %d   ; two halves of 1 + 2 * 5 characters' % ref_frame_bytes,
        'BANNER_STRIDE           = $%04x' % BANNER_STRIDE,
        'BANNER_COLS             = %d' % BANNER_COLS,
        'BANNER_ROWS             = %d' % BANNER_ROWS,
        'BANNERS_N               = %d' % len(BANNERS),
        'PAL_EZ                  = %d' % PAL_EZ,
        'PAL_HOME                = %d' % PAL_HOME,
        'PAL_SHIM                = %d   ; the triangle: 4 green bands, then 4 red' % PAL_SHIM,
        'SHIM_N                  = %d' % SHIM_N,
        'PAL_AWAY                = %d' % PAL_AWAY,
        'PAL_SPRITE_FIRST        = %d' % PAL_HOME,
        'ATTIC_CROWD0            = $%07x' % ATTIC_CROWD0,
        'ATTIC_CROWD1            = $%07x' % ATTIC_CROWD1,
        'CROWD0_LEN              = %d   ; murmur loop, 8-bit signed' % len(crowd[0]),
        'CROWD1_LEN              = %d   ; roar loop' % len(crowd[1]),
        'CROWD_RATE              = %d' % CROWD_RATE,
        'WHISTLE_LEN             = %d' % len(whistle),
        'ATTIC_HELMS             = $%07x   ; kit k: home at (k * 2) * HELM_BYTES, away after' % ATTIC_HELMS,
        'ATTIC_DECALS            = $%07x' % ATTIC_DECALS,
        'HELM_CHARS              = %d   ; %d objects of 16 px' % (helm_chars, HELMET_W // 16),
        'HELM_OBJS               = %d' % (HELMET_W // 16),
        'HELM_ROWS               = %d' % (HELMET_H // 8),
        'DECAL_CHARS             = %d' % dec_chars,
        'DECAL_OBJS              = %d' % (DECAL_W // 16),
        'DECAL_ROWS              = %d' % (DECAL_H // 8),
        'WHISTLE_RATE            = %d' % WHISTLE_RATE,
        'ATTIC_BOOK              = $%07x   ; playbook page p at p * BOOK_STRIDE: map, then tiles' % ATTIC_BOOK,
        'BOOK_STRIDE             = $%05x' % BOOK_STRIDE,
        'BOOK_MAP_SPACE          = $%04x' % BOOK_MAP_SPACE,
        'BOOK_PAGES              = %d' % len(pages),
        'BOOK_OFF_PAGES          = %d   ; offense pages first, then the defense' % book_off,
        'BOOK_STATS              = %d   ; (page number of the game stats board)' % len(pages),
        'BOOK_FINAL              = %d   ; (the final score screen)' % (len(pages) + 1),
        'FIN_DCHAR0              = %d   ; its digits: d, row r, column c at d * FIN_DSTEP + r * FIN_DW + c'
        % fin_dchar0,
        'FIN_DW                  = %d' % (DIGIT_W // 8),
        'FIN_DH                  = %d' % (DIGIT_H // 8),
        'FIN_DSTEP               = %d' % (DIGIT_W // 8 * DIGIT_H // 8),
        'FIN_ROW0                = %d   ; the digits\' first row' % FIN_ROW0,
    ],'field tiles, sprite layout, attic addresses')

    lines = ['kit_pal:                ; %d colours a kit, r g b' % KIT_COLOURS]
    for p in kpals:
        lines += m.asm_bytes(None, bytes(c for rgb in p for c in rgb), per_line=24)
    lines += m.asm_bytes('kit_ez', bytes(c for k in KITS for c in k['ez']), per_line=3)
    lines += m.asm_bytes('kit_text', bytes(c for k in KITS for c in k['text']), per_line=3)
    lines.append('kit_name_lo:    .byte ' + ', '.join('<kn_%d' % i for i in range(len(KITS))))
    lines.append('kit_name_hi:    .byte ' + ', '.join('>kn_%d' % i for i in range(len(KITS))))
    for i, k in enumerate(KITS):
        lines.append('kn_%d:           .null "%s"' % (i, k['name']))
    lines += m.asm_bytes('decal_rgb', bytes(c for rgb in dpal for c in rgb), per_line=24)
    lines.append('banner_tiles:   .byte ' + ', '.join(str(len(t)) for _, t in ban))
    lines.append('book_tbytes_lo: .byte ' + ', '.join('<%d' % (n * 64) for n in book_tiles))
    lines.append('book_tbytes_hi: .byte ' + ', '.join('>%d' % (n * 64) for n in book_tiles))
    lines.append('book_tbytes_bk: .byte ' + ', '.join('`%d' % (n * 64) for n in book_tiles))
    m.write_gen('tables.asm', lines, 'kit colours and names, banner sizes')
    print('assets: %d field tiles, %d overlay chars free (%d needed), %d title tiles, %d kits, banners %s, '
          'playbook pages %s tiles' % (len(tiles), ovl_chars, need, len(ttiles), len(KITS),
                                       [len(t) for _, t in ban], book_tiles))


if __name__ == '__main__':
    build()
