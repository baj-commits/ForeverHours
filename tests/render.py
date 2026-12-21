"""Draws what the addon would put on screen, using the mock client. A guide to layout, not a screenshot:
the game's own font, artwork and window frames are not included.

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
def width(t, size): return font(100).getlength(strip(t)) * size / 100

def runs(text, base):
    out, colour = [], base
    for part in re.split(r"(\|c[0-9a-fA-F]{8}|\|r)", text):
        if part.startswith("|c") and len(part) == 10: colour = tuple(int(part[i:i + 2], 16) for i in (4, 6, 8))
        elif part == "|r": colour = base
        elif part: out.append((part, colour))
    return out

def wrap(text, size, limit, on):
    """Lines of (text, colour) runs."""
    lines = []
    for para in text:
        line, w = [], 0
        for chunk, colour in para:
            for word in re.findall(r"\s*\S+|\s+", chunk):
                ww = font(size).getlength(word)
                if on and limit and w + ww > limit * 1.04 + 1 and line:
                    lines.append(line); line, w, word = [], 0, word.lstrip(); ww = font(size).getlength(word)
                line.append((word, colour)); w += ww
        lines.append(line)
    return lines

def draw(lua, W, root, path):
    rect = lua.eval("function(W, f) return W:Rect(f) end")
    l, b, r, t = rect(W, root)
    pad = 12 if root.__name != "AuctionHouseFrame" else 74
    H = round(t - b) + 2 * pad
    img = Image.new("RGBA", (round(r - l) + 2 * pad, H), (58, 66, 58, 255))
    items = lua.eval("""function(W, f) local o = {} for i, d in ipairs(W:DrawList(f)) do local x = d.f
      local s = x:GetEffectiveScale()
      o[i] = { d.l, d.b, d.r, d.t, d.alpha, x.__type == "EditBox" and "FontString" or x.__type, x.__color, x.__file or x.__atlas, x.__text, x.__fontSize and x.__fontSize * s, x.__textColor, x.__justify,
        x.__wrap ~= false and x.__type ~= 'EditBox', x.__vertex, (x.__spacing or 0) * s, x.__maxLines, x.__justifyV, x.__h and true or false, x.__w ~= nil or #(x.__points or {}) > 1 } end return o end""")(W, root)
    for i in range(1, len(items) + 1):
        d = items[i]
        x0, y0, x1, y1 = d[1] - l + pad, H - (d[4] - b) - pad, d[3] - l + pad, H - (d[2] - b) - pad
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        p = ImageDraw.Draw(layer)
        if x1 <= x0 or y1 <= y0: continue
        if d[6] == "FontString":
            if not d[9]: continue
            size = d[10] or 12
            tc = d[11]
            base = tuple(round(255 * tc[k]) for k in (1, 2, 3)) if tc else (255, 255, 255)
            limit = x1 - x0
            colour_state, paras = base, []
            for para in d[9].split("\n"):
                rs = runs(para, base); paras.append(rs)
            lines = wrap(paras, size, limit, d[13])
            if d[16]: lines = lines[:d[16]]
            lh = size * 1.2 + d[15]
            total = lh * len(lines) - d[15]
            y = y0 if d[17] == "TOP" or not d[18] else y0 + ((y1 - y0) - total) / 2
            for line in lines:
                w = sum(font(size).getlength(s) for s, _ in line)
                x = x0 if d[12] == "LEFT" else x1 - w if d[12] == "RIGHT" else (x0 + x1 - w) / 2
                x = max(x, x0) if not d[13] else x
                for s, c in line:
                    if not d[13] and d[19] and x + font(size).getlength(s) > x1 + 3:   # cut off with dots, as the game does
                        while s and x + font(size).getlength(s + "...") > x1: s = s[:-1]
                        p.text((x, y), s + "...", font=font(size), fill=c + (255,)); break
                    p.text((x, y), s, font=font(size), fill=c + (255,)); x += font(size).getlength(s)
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
            if file: tex = Image.open(file).convert("RGBA").resize(box, Image.LANCZOS)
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
