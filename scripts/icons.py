"""Logo ve uygulama ikonlarının tek kaynağı (Pillow gerekir):  python scripts/icons.py

İşaret, boru hattından bir W'dir: iki flanşlı dirsek, flanşlı uçlar, tepede vana kolu. Logoda adın ilk harfidir.
İkonlar Apple düzenindedir: kare, kenardan kenara dolu zemin, ortada işaret. Köşeyi iOS keser; kendi köşesini
kesmeyen yerlerde (tarayıcı, eski Android) aynı oranlı köşe dosyaya işlenir. 40 pikselin altında flanşlar çizilmez.
"""
import json, math
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
NAVY, WATER, WHITE, WATER_ON_NAVY = '#1E3A5F', '#2F8FE3', '#F8FAFC', '#4DB1F5'
W, H = 386, 270        # işaretin kutusu
SHARE = .64            # işaretin ikon enine oranı
PIPE, FLANGE = 68, 98  # boru ve flanş genişliği
P1, P2 = (127.69, 214.45), (180.77, 119.18)      # sol dirseğin ve tepenin teğet noktaları


def arc(cx, cy, r, a0, a1, n=80):
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
             cy + r * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]


mir = lambda p: (W - p[0], p[1])
T = math.degrees(math.atan2(P1[1] - 194, P1[0] - 91))
_elbow = lambda top: [(49, top)] + arc(91, 194, 42, 180, T)
_peak = [P1] + arc(193, 126, 14, 180 + T, 360 - T) + [mir(P1)]


def strokes(small):
    """(renk, yol, noktalar, kalınlık, yuvarlak uç mu) — çizim sırasıyla. Renk: flow ya da body."""
    e = 'M{x} {t}V194A42 42 0 0 {s} {p}'
    f = lambda q: f'{q[0]:.2f} {q[1]:.2f}'
    t, out = (70, []) if small else (50, [])
    for col, right in (('flow', True), ('body', False)):
        q = mir if right else (lambda p: p)
        out.append((col, e.format(x=q((49, 0))[0], t=t, s=int(right), p=f(q(P1))), [q(p) for p in _elbow(t)], PIPE, small))
        if not small:
            for y0, y1 in ((36, 62), (142, 164)):
                x = q((49, 0))[0]
                out.append((col, f'M{x} {y0}V{y1}', [(x, y0), (x, y1)], FLANGE, False))
    out.append(('body', f'M{f(P1)}L{f(P2)}A14 14 0 0 1 {f(mir(P2))}L{f(mir(P1))}', _peak, PIPE, True))
    out.append(('body', 'M193 24V90', [(193, 24), (193, 90)], 28, False))
    out.append(('body', 'M137 14H249', [(137, 14), (249, 14)], 28, True))
    return out


# ---------- "alculator" ----------

def letters():
    """Tek dolgu yolu (M L C Z, mutlak). Taban çizgisi işaretin altıyla aynı."""
    s, d = .506, []
    P = lambda x, y: f'{406 + (x - 44) * s:.1f} {270 + (y - 527) * s:.1f}'
    poly = lambda *p: d.append('M' + 'L'.join(P(*q) for q in p) + 'Z')

    def curve(cx, rx, ry, a0, a1):
        n = max(1, math.ceil(abs(a1 - a0) / 90 - 1e-9)); h = math.radians((a1 - a0) / n); k = 4 / 3 * math.tan(h / 4); o = ''
        for i in range(n):
            a = math.radians(a0) + h * i; b = a + h
            o += 'C' + ' '.join((P(cx + rx * (math.cos(a) - k * math.sin(a)), 392.5 + ry * (math.sin(a) + k * math.cos(a))),
                                 P(cx + rx * (math.cos(b) + k * math.sin(b)), 392.5 + ry * (math.sin(b) - k * math.cos(b))),
                                 P(cx + rx * math.cos(b), 392.5 + ry * math.sin(b))))
        return o

    def ring(cx):
        d.append('M' + P(cx + 144.5, 392.5) + curve(cx, 144.5, 140.5, 0, 360) + 'Z')
        d.append('M' + P(cx + 65.5, 392.5) + curve(cx, 65.5, 65.5, 360, 0) + 'Z')

    def free(*parts):     # ('L', x, y) / ('C', 6 sayı)
        d.append('M' + P(*parts[0]) + ''.join(('L' if len(q) == 2 else 'C') + ' '.join(P(*q[i:i + 2]) for i in range(0, len(q), 2))
                                               for q in parts[1:]) + 'Z')

    stem = lambda x, top: poly((x, top), (x + 80, top), (x + 80, 527), (x, 527))
    for dx in (0, 1157):
        ring(188.5 + dx); stem(253 + dx, 258)
    stem(380, 151); stem(1085, 151); ring(1868)
    a, b = 37.6, 39.5     # c'nin ağzı
    d.append('M' + P(641 + 144.5 * math.cos(math.radians(b)), 392.5 + 140.5 * math.sin(math.radians(b))) + curve(641, 144.5, 140.5, b, 360 - b)
             + 'L' + P(641 + 65.5 * math.cos(math.radians(a)), 392.5 - 65.5 * math.sin(math.radians(a))) + curve(641, 65.5, 65.5, 360 - a, a) + 'Z')
    free((782, 258), (862, 258), (862, 402), (862, 438, 879, 458, 909, 458), (939, 458, 959, 437, 959, 402), (959, 258), (1039, 258),
         (1039, 527), (959, 527), (959, 497), (940, 520, 913, 533, 879, 533), (819, 533, 782, 492, 782, 426))
    free((1560, 180), (1640, 180), (1640, 258), (1699, 258), (1699, 330), (1640, 330), (1640, 424), (1640, 447, 1649, 458, 1668, 458),
         (1678, 458, 1688, 456, 1697, 453), (1703, 522), (1687, 529, 1665, 533, 1642, 533), (1589, 533, 1560, 503, 1560, 446), (1560, 330), (1521, 330), (1521, 258), (1560, 258))
    free((2049, 258), (2129, 258), (2129, 297), (2146, 268, 2172, 252, 2204, 252), (2213, 252, 2221, 253, 2227, 256), (2220, 335),
         (2211, 333, 2203, 332, 2194, 332), (2152, 332, 2129, 356, 2129, 404), (2129, 527), (2049, 527))
    return ''.join(d)


LOGO_W = round(406 + (2227 - 44) * .506 + 1)

# ---------- çıktı ----------


def tile(size, rounded=False):
    s = 4 if size >= 1024 else min(8, max(2, 4096 // size))
    n = size * s
    im = Image.new('RGB', (n, n), NAVY)
    d = ImageDraw.Draw(im)
    k = n * SHARE / W
    ox, oy = (n - W * k) / 2, (n - H * k) / 2
    for col, _, pts, width, rnd in strokes(size <= 40):
        c, r = (WHITE if col == 'body' else WATER_ON_NAVY), width * k / 2
        p = [(ox + x * k, oy + y * k) for x, y in pts]
        for i, ((x0, y0), (x1, y1)) in enumerate(zip(p, p[1:])):
            l = math.hypot(x1 - x0, y1 - y0) or 1
            nx, ny = (y1 - y0) / l * r, -(x1 - x0) / l * r
            d.polygon([(x0 + nx, y0 + ny), (x1 + nx, y1 + ny), (x1 - nx, y1 - ny), (x0 - nx, y0 - ny)], fill=c)
            if (i or rnd) and width != FLANGE:
                d.ellipse((x0 - r, y0 - r, x0 + r, y0 + r), fill=c)
        if rnd:
            x, y = p[-1]
            d.ellipse((x - r, y - r, x + r, y + r), fill=c)
    im = im.resize((size, size), Image.LANCZOS)
    if rounded:
        mask = Image.new('L', (n, n), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, n - 1, n - 1), n * .2237, fill=255)  # Apple köşe oranı
        im = im.convert('RGBA')
        im.putalpha(mask.resize((size, size), Image.LANCZOS))
    return im


def save(path, *a, **kw):
    (ROOT / path).parent.mkdir(parents=True, exist_ok=True)
    tile(*a, **kw).save(ROOT / path, optimize=True)


def text(path, s):
    (ROOT / path).parent.mkdir(parents=True, exist_ok=True)
    (ROOT / path).write_text(s, encoding='utf8', newline='\n')


def mark(body, flow, small=False):
    return ''.join(f'<path d="{d}" stroke="{body if c == "body" else flow}" stroke-width="{w}"' + (' stroke-linecap="round"' if r else '') + '/>'
                   for c, d, _, w, r in strokes(small))


def main():
    ios = 'app/ios/Runner/Assets.xcassets/AppIcon.appiconset'
    for i in json.loads((ROOT / ios / 'Contents.json').read_text())['images']:
        save(f"{ios}/{i['filename']}", round(float(i['size'].split('x')[0]) * int(i['scale'][0])))
    for dpi, px in dict(mdpi=48, hdpi=72, xhdpi=96, xxhdpi=144, xxxhdpi=192).items():
        save(f'app/android/app/src/main/res/mipmap-{dpi}/ic_launcher.png', px, rounded=True)
    for px in (192, 512):
        save(f'app/web/icons/Icon-{px}.png', px, rounded=True)
        save(f'app/web/icons/Icon-maskable-{px}.png', px)
    save('app/web/icons/apple-touch-icon.png', 180)
    save('site/apple-touch-icon.png', 180)
    save('app/web/favicon.png', 32, rounded=True)
    save('docs/store/icon-512.png', 512)

    ns = 'xmlns="http://www.w3.org/2000/svg" fill="none"'
    k = 1024 * SHARE / W
    icon = lambda small, rx: (f'<svg {ns} viewBox="0 0 1024 1024"><rect width="1024" height="1024"{rx} fill="{NAVY}"/>'
                              f'<g transform="translate({(1024 - W * k) / 2:.2f} {(1024 - H * k) / 2:.2f}) scale({k:.4f})">{mark(WHITE, WATER_ON_NAVY, small)}</g></svg>\n')
    text('docs/brand/icon.svg', icon(False, ''))
    for f in ('site/favicon.svg', 'panel/favicon.svg'):
        text(f, icon(True, ' rx="229"'))
    word = letters()
    text('docs/brand/mark.svg', f'<svg {ns} viewBox="0 0 {W} {H}">{mark(NAVY, WATER)}</svg>\n')
    for n, b, w in (('logo', NAVY, WATER), ('logo-dark', WHITE, WATER_ON_NAVY)):
        text(f'docs/brand/{n}.svg', f'<svg {ns} viewBox="0 0 {LOGO_W} 274" role="img" aria-label="Walculator">{mark(b, w)}<path fill="{b}" d="{word}"/></svg>\n')
    js = ('// scripts/icons.py yazar; elle düzenlemeyin.\nexport const logo = (cls) => `<svg class="${cls}" viewBox="0 0 %d 274" fill="none" role="img" aria-label="Walculator">%s<path fill="currentColor" d="%s"/></svg>`;\n'
          % (LOGO_W, mark('currentColor', 'var(--logo-flow, #2f8fe3)'), word))
    text('panel/logo.js', js)
    text('site/tools/logo.mjs', js)
    dart = ''.join(f"  ({str(c == 'flow').lower()}, {w}, {str(r).lower()}, '{_dart(p)}'),\n" for c, _, p, w, r in strokes(False))
    text('app/lib/ui/logo_data.dart', '// scripts/icons.py yazar; elle düzenlemeyin.\n\n'
         f'const logoMarkWidth = {W}.0, logoWidth = {LOGO_W}.0, logoHeight = 274.0;\n\n'
         '/// (su rengi mi, kalınlık, yuvarlak uç mu, yol)\nconst logoStrokes = <(bool, double, bool, String)>[\n' + dart.replace(', 68,', ', 68.0,').replace(', 98,', ', 98.0,').replace(', 28,', ', 28.0,')
         + f"];\n\n/// \"alculator\" dolgusu: yalnız M, L, C, Z ve mutlak koordinat.\nconst logoLetters =\n    '{word}';\n")

    # Android uyarlanır ikon: görünen alan 108'in ortadaki 72 birimi; oran Apple ikonuyla aynı.
    k = 72 * SHARE / W
    rows = ''.join(f'        <path android:strokeColor="{WHITE if c == "body" else WATER_ON_NAVY}" android:strokeWidth="{w}" '
                   f'android:strokeLineCap="{"round" if r else "butt"}" android:pathData="{d}" />\n' for c, d, _, w, r in strokes(False))
    text('app/android/app/src/main/res/drawable/ic_launcher_foreground.xml',
         '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n    android:width="108dp" android:height="108dp" '
         f'android:viewportWidth="108" android:viewportHeight="108">\n    <group android:scaleX="{k:.5f}" android:scaleY="{k:.5f}" '
         f'android:translateX="{(108 - W * k) / 2:.3f}" android:translateY="{(108 - H * k) / 2:.3f}">\n{rows}    </group>\n</vector>\n')


def _dart(pts):
    p = pts if len(pts) < 5 else pts[:1] + pts[1:-1:4] + pts[-2:]
    return 'M' + 'L'.join(f'{x:.1f} {y:.1f}' for x, y in p)


if __name__ == '__main__':
    main()
