"""Draws what the addon would put on screen, using the mock client. A guide to layout, not a screenshot:
the game's own font and artwork are not included. Blizzard's buttons, lists and frames are drawn as simple
look-alikes (see art below), so only their place and size mean something.

  python tests/render.py <scene.lua> <out folder> [name filter]     (needs: pip install lupa pillow)

scene.lua returns { { name = "...", world = W, frame = <frame to draw> }, ... }.
"""
import os, re, sys, time, importlib
from PIL import Image, ImageDraw, ImageFont

FONT = next((f for f in ("C:/Windows/Fonts/trebuc.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf") if os.path.exists(f)), None)
fonts = {}
def font(size):
    size = max(4, round(size))
    if size not in fonts: fonts[size] = ImageFont.truetype(FONT, size) if FONT else ImageFont.load_default()
    return fonts[size]
def strip(t): return re.sub(r"\|c[0-9a-fA-F]{8}|\|r|\|T.*?\|t|\|A.*?\|a", "", t)
COIN = {"\x01": (240, 196, 60), "\x02": (190, 196, 204), "\x03": (196, 122, 70)}   # coin pictures inside text
def width(t, size): return font(100).getlength(strip(t)) * size / 100

def runs(text, base):
    for n, c in enumerate(("gold", "silver", "copper"), 1): text = re.sub(r"\|A:coin-%s.*?\|a" % c, chr(n), text)
    out, colour = [], base
    for part in re.split(r"(\|c[0-9a-fA-F]{8}|\|r)", text):
        if part.startswith("|c") and len(part) == 10: colour = tuple(int(part[i:i + 2], 16) for i in (4, 6, 8))
        elif part == "|r": colour = base
        elif part: out.append((part, colour))
    return out

def advance(s, size):
    coins = sum(s.count(c) for c in COIN)
    return font(size).getlength("".join(c for c in s if c not in COIN)) + coins * SCALE * 12
def write(p, xy, s, size, fill):
    x, y = xy
    for part in re.split("([\x01-\x03])", s):
        if part in COIN:
            q, c = SCALE, COIN[part]
            p.ellipse([x + 1.5 * q, y + size * 0.62 - 4.5 * q, x + 10.5 * q, y + size * 0.62 + 4.5 * q], fill=c + (255,), outline=tuple(v // 2 for v in c) + (255,))
            x += 12 * q
        elif part: p.text((x, y), part, font=font(size), fill=fill); x += font(size).getlength(part)

def grad(size, top, bottom):
    g = Image.new("RGBA", (1, 64))
    for y in range(64): g.putpixel((0, y), tuple(round(a + (b - a) * y / 63) for a, b in zip(top, bottom)) + (255,))
    return g.resize(size)
def stone(size, base, spread):
    import random
    rnd = random.Random(5)
    n = Image.new("L", (max(1, size[0] // 3), max(1, size[1] // 3)))
    n.putdata([rnd.randrange(256) for _ in range(n.width * n.height)])
    n = n.resize(size, Image.BICUBIC)
    return Image.merge("RGBA", [n.point(lambda v, b=b: max(0, min(255, b + (v - 128) * spread // 128))) for b in base] + [Image.new("L", size, 255)])
def art(kind, size):
    """A look-alike of one of Blizzard's pictures, or None for a plain one."""
    w, h = size
    img = Image.new("RGBA", size, (0, 0, 0, 0)); p = ImageDraw.Draw(img); q = SCALE
    box = [0, 0, w - 1, h - 1]
    if kind == "button":
        img = grad(size, (150, 28, 20), (74, 8, 6)); p = ImageDraw.Draw(img)
        p.rectangle(box, outline=(46, 34, 24, 255), width=q); p.rectangle([q, q, w - 1 - q, h - 1 - q], outline=(150, 112, 62, 255), width=max(1, q // 2))
    elif kind in ("tab", "tab on"):
        img = grad(size, (66, 60, 54), (40, 36, 33)) if kind == "tab on" else grad(size, (44, 40, 37), (26, 23, 21)); p = ImageDraw.Draw(img)
        p.rectangle(box, outline=(128, 112, 88, 255), width=q)
    elif kind == "window" or "Background-Rock" in kind: img = stone(size, (46, 42, 39), 9)
    elif kind == "inset":
        img = stone(size, (35, 32, 30), 6); p = ImageDraw.Draw(img); p.rectangle(box, outline=(14, 12, 10, 255), width=q); p.line([0, h - 1, w, h - 1], fill=(92, 82, 68, 255), width=q); p.line([w - 1, 0, w - 1, h], fill=(92, 82, 68, 255), width=q)
    elif kind == "dialog": p.rectangle(box, fill=(12, 11, 10, 255), outline=(126, 112, 90, 255), width=3 * q)
    elif kind in ("input", "gold"): p.rectangle(box, fill=(10, 9, 8, 255), outline=(112, 100, 82, 255), width=q)
    elif kind == "header": img = grad(size, (76, 68, 60), (44, 39, 35)); p = ImageDraw.Draw(img); p.rectangle(box, outline=(108, 96, 80, 255), width=q)
    elif kind == "portrait": p.ellipse(box, fill=(70, 60, 50, 255), outline=(170, 140, 80, 255), width=3 * q)
    elif kind == "common-dropdown-textholder": p.rounded_rectangle([8 * q, 7 * q, w - 8 * q, h - 9 * q], 3 * q, fill=(14, 13, 12, 255), outline=(118, 106, 88, 255), width=q)
    elif kind.startswith("common-dropdown-a-button"):
        p.ellipse([w * .1, h * .1, w * .9, h * .9], fill=(120, 24, 18, 255), outline=(150, 118, 70, 255), width=q); p.polygon([(w * .32, h * .42), (w * .68, h * .42), (w * .5, h * .66)], fill=(255, 209, 0, 255))
    elif kind == "common-dropdown-bg": p.rounded_rectangle([10 * q, 3 * q, w - 10 * q, h - 6 * q], 4 * q, fill=(20, 18, 17, 240), outline=(118, 106, 88, 255), width=q)
    elif kind == "auctionhouse-background-index": img = stone(size, (20, 18, 17), 5)
    elif kind == "auctionhouse-rowstripe-1": p.rectangle(box, fill=(255, 255, 255, 12))
    elif kind == "auctionhouse-ui-row-select": p.rectangle(box, fill=(255, 200, 60, 58))
    elif kind == "auctionhouse-ui-sortarrow": p.polygon([(w * .15, h * .3), (w * .85, h * .3), (w * .5, h * .8)], fill=(230, 220, 200, 255))
    elif "thumb" in kind: p.rectangle([w * .15, 0, w * .85, h], fill=(150, 138, 118, 255))
    elif "track" in kind: p.rectangle([w * .4, 0, w * .6, h], fill=(70, 64, 56, 255))
    elif kind.endswith("UI-CheckBox-Up"): p.rectangle([w * .2, h * .2, w * .8, h * .8], fill=(16, 14, 12, 255), outline=(140, 124, 98, 255), width=q)
    elif kind.endswith("UI-CheckBox-Check"): p.line([(w * .28, h * .5), (w * .45, h * .7), (w * .8, h * .22)], fill=(255, 209, 0, 255), width=3 * q)
    elif kind in ("auctionhouse-rowstripe-2", "_UI-Frame-TopTileStreaks"): pass
    else: return None
    return img
SCALE = 2

def wrap(text, size, limit, on):
    """Lines of (text, colour) runs."""
    lines = []
    for para in text:
        line, w = [], 0
        for chunk, colour in para:
            for word in re.findall(r"\s*\S+|\s+", chunk):
                ww = advance(word, size)
                if on and limit and w + ww > limit * 1.04 + 1 and line:
                    lines.append(line); line, w, word = [], 0, word.lstrip(); ww = advance(word, size)
                line.append((word, colour)); w += ww
        lines.append(line)
    return lines

def draw(lua, W, root, path):
    rect = lua.eval("function(W, f) return W:Rect(f) end")
    S = SCALE   # drawn at twice the size
    l, b, r, t = (v * S for v in rect(W, root))
    pad = 12 * S if root.__name != "AuctionHouseFrame" else 40 * S
    H = round(t - b) + 2 * pad
    img = Image.new("RGBA", (round(r - l) + 2 * pad, H), (58, 66, 58, 255))
    items = lua.eval("""function(W, f) local o = {} for i, d in ipairs(W:DrawList(f)) do local x = d.f
      local s = x:GetEffectiveScale()
      o[i] = { d.l, d.b, d.r, d.t, d.alpha, x.__type == "EditBox" and "FontString" or x.__type, x.__color, x.__art or x.__file or x.__atlas, x.__text, x.__fontSize and x.__fontSize * s, x.__textColor, x.__justify,
        x.__wrap ~= false and x.__type ~= 'EditBox', x.__vertex, (x.__spacing or 0) * s, x.__maxLines, x.__justifyV, x.__h and true or false, x.__w ~= nil or #(x.__points or {}) > 1 } end return o end""")(W, root)
    for i in range(1, len(items) + 1):
        d = items[i]
        x0, y0, x1, y1 = d[1] * S - l + pad, H - (d[4] * S - b) - pad, d[3] * S - l + pad, H - (d[2] * S - b) - pad
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        p = ImageDraw.Draw(layer)
        if x1 <= x0 or y1 <= y0: continue
        if d[6] == "FontString":
            if not d[9]: continue
            size = (d[10] or 12) * S
            tc = d[11]
            base = tuple(round(255 * tc[k]) for k in (1, 2, 3)) if tc else (255, 255, 255)
            limit = x1 - x0
            colour_state, paras = base, []
            for para in d[9].split("\n"):
                rs = runs(para, base); paras.append(rs)
            lines = wrap(paras, size, limit, d[13])
            if d[16]: lines = lines[:d[16]]
            lh = size * 1.2 + (d[15] * S)
            total = lh * len(lines) - (d[15] * S)
            y = y0 if d[17] == "TOP" or not d[18] else y0 + ((y1 - y0) - total) / 2
            for line in lines:
                w = sum(advance(s, size) for s, _ in line)
                x = x0 if d[12] == "LEFT" else x1 - w if d[12] == "RIGHT" else (x0 + x1 - w) / 2
                x = max(x, x0) if not d[13] else x
                for s, c in line:
                    if not d[13] and d[19] and x + advance(s, size) > x1 + 3:   # cut off with dots, as the game does
                        while s and x + advance(s + "...", size) > x1: s = s[:-1]
                        write(p, (x, y), s + "...", size, c + (255,)); break
                    write(p, (x, y), s, size, c + (255,)); x += advance(s, size)
                y += lh
        elif d[6] == "Line": continue
        elif d[7]:
            c = d[7]
            if round(x1) <= round(x0) or round(y1) <= round(y0): continue
            p.rectangle([round(x0), round(y0), round(x1) - 1, round(y1) - 1], fill=tuple(round(255 * min(1, c[k])) for k in (1, 2, 3)) + (round(255 * (1 if c[4] is None else c[4])),))
        elif d[8]:
            name = str(d[8]).replace("\\", "/")
            local = name.split("AddOns/", 1)[-1]
            file = next((local + e for e in ("", ".tga", ".png") if os.path.isfile(local + e)), None)
            box = (max(1, round(x1 - x0)), max(1, round(y1 - y0)))
            drawn = None if file else art(name.rsplit("/", 1)[-1] if "/" in name else name, box)
            if drawn: tex = drawn
            elif file: tex = Image.open(file).convert("RGBA").resize(box, Image.LANCZOS)
            else: tex = Image.new("RGBA", box, (110, 100, 80, 255))
            v = d[14]
            if v: tex = Image.merge("RGBA", [ch.point(lambda q, m=v[k] or 1: round(q * min(1, m))) for ch, k in zip(tex.split(), (1, 2, 3, 4))])
            layer.paste(tex, (round(x0), round(y0)))
        if d[5] < 1: layer.putalpha(layer.getchannel("A").point(lambda q: round(q * d[5])))
        img = Image.alpha_composite(img, layer)
    img.convert("RGB").save(path)
    print(path, img.size)

if __name__ == "__main__":
    scene, out = sys.argv[1], sys.argv[2]
    only = sys.argv[3] if len(sys.argv) > 3 else ""
    lua = importlib.import_module("lupa.lua51").LuaRuntime(unpack_returned_tuples=True)
    lua.globals().HIRES_CLOCK, lua.globals().TEXT_WIDTH = time.perf_counter, width
    lua.globals().RENDER_FILTER = only
    os.makedirs(out, exist_ok=True)
    shots = lua.eval("dofile")(scene)
    for i in range(1, len(shots) + 1):
        s = shots[i]
        if only in s["name"]: draw(lua, s["world"], s["frame"], os.path.join(out, s["name"] + ".png"))
