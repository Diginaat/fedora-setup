#!/usr/bin/env python3
"""Build the Bibata Modern Classic cursors from Bibata's original vector drawings:

  1. ICONS_DIR/Bibata-Modern-Classic-Shadow/   a cursor theme with a soft drop shadow
     (right and below), all 14 sizes, animated cursors included
  2. SVG_DIR/Bibata-Modern-Classic-Shadow/     the same shadowed drawings as SVG, and
     SVG_DIR/Bibata-Modern-Classic/            the plain drawings, both for cursor-shake,
     so the shaken cursor stays sharp at any size

Usage:  python3 -I make-bibata-cursors.py SOURCE.tar.gz ICONS_DIR SVG_DIR
  e.g.  python3 -I make-bibata-cursors.py v2.0.7.tar.gz ~/.local/share/icons ~/.local/share/cursor-shake

SOURCE.tar.gz is the Bibata_Cursor source release (github.com/ful1e5/Bibata_Cursor, GPL-3.0).
The archive is only read, never extracted to disk. Needs python3-gobject, python3-cairo, librsvg2.
"""
import json
import math
import os
import posixpath
import re
import struct
import sys
import tarfile
import tomllib

import gi

gi.require_version('Rsvg', '2.0')
from gi.repository import Rsvg  # noqa: E402
import cairo  # noqa: E402

THEME = 'Bibata-Modern-Classic'
SHADOW_THEME = THEME + '-Shadow'
# From Bibata's render.json, entry "Bibata-Modern-Classic": black fill, white outline
COLORS = {'#00FF00': '#000000', '#0000FF': '#FFFFFF', '#FF0000': '#000000'}
# Drop shadow, in the drawings' 256-unit coordinates: offset right (+x) and down (+y)
SHADOW_DX, SHADOW_DY, SHADOW_BLUR, SHADOW_OPACITY = 12, 14, 12, 0.6
PAD = math.ceil(3 * SHADOW_BLUR + max(abs(SHADOW_DX), abs(SHADOW_DY)))  # room for the shadow
CANVAS = 256


def shadow_svg(text):
    """Wrap a cursor drawing in a bigger canvas with a drop-shadow filter."""
    body = re.sub(r'<\?xml[^>]*\?>', '', text).strip()
    span = CANVAS + 2 * PAD
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{span}" height="{span}" '
            f'viewBox="{-PAD} {-PAD} {span} {span}">'
            f'<defs><filter id="cursor-shadow" filterUnits="userSpaceOnUse" x="{-PAD}" y="{-PAD}" '
            f'width="{span}" height="{span}" color-interpolation-filters="sRGB">'
            f'<feDropShadow dx="{SHADOW_DX}" dy="{SHADOW_DY}" stdDeviation="{SHADOW_BLUR}" '
            f'flood-color="#000000" flood-opacity="{SHADOW_OPACITY}"/></filter></defs>'
            f'<g filter="url(#cursor-shadow)">{body}</g></svg>')


def render(svg_text, size, hot):
    """Draw a shadowed drawing for a `size` px cursor.
    Returns (width, height, xhot, yhot, premultiplied ARGB bytes)."""
    k = size / CANVAS
    pad_px = math.ceil(PAD * k)
    n = size + 2 * pad_px
    surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, n, n)
    viewport = Rsvg.Rectangle()
    viewport.x = viewport.y = pad_px - PAD * k
    viewport.width = viewport.height = (CANVAS + 2 * PAD) * k
    Rsvg.Handle.new_from_data(svg_text.encode('utf-8')).render_document(cairo.Context(surface), viewport)
    surface.flush()
    xhot = min(n - 1, pad_px + int(hot[0] * k))  # int(): same rounding as Bibata's own build
    yhot = min(n - 1, pad_px + int(hot[1] * k))
    return n, n, xhot, yhot, bytes(surface.get_data())


def write_xcursor(path, images):
    """images: [(nominal size, w, h, xhot, yhot, delay ms, ARGB bytes)] in display order."""
    toc, chunks = [], []
    pos = 16 + 12 * len(images)
    for nominal, w, h, xhot, yhot, delay, pixels in images:
        toc.append(struct.pack('<III', 0xfffd0002, nominal, pos))
        chunk = struct.pack('<9I', 36, 0xfffd0002, nominal, 1, w, h, xhot, yhot, delay) + pixels
        chunks.append(chunk)
        pos += len(chunk)
    with open(path, 'wb') as f:
        f.write(struct.pack('<4sIII', b'Xcur', 16, 0x10000, len(images)))
        f.write(b''.join(toc))
        f.write(b''.join(chunks))


def read_source(src):
    """[(x11 name, [alternate names], (xhot, yhot), delay, [svg text per frame])] from the archive."""
    with tarfile.open(src) as tar:
        members = {m.name.rstrip('/'): m for m in tar.getmembers()}
        root = next(iter(members)).split('/')[0]

        def resolve(name):  # follow symlinks inside the archive (svg/modern/* -> svg/groups/*)
            member = members.get(name)
            for _ in range(10):
                if member is None or not member.issym():
                    break
                name = posixpath.normpath(posixpath.join(posixpath.dirname(name), member.linkname))
                member = members.get(name)
            return name, member

        def read(name):
            _name, member = resolve(name)
            if member is None or not member.isfile():
                return None
            text = tar.extractfile(member).read().decode('utf-8')
            for placeholder, color in COLORS.items():
                text = re.sub(re.escape(placeholder), color, text, flags=re.IGNORECASE)
            return text

        config = tomllib.loads(read(f'{root}/configs/normal/x.build.toml'))['cursors']
        fallback = config.get('fallback_settings', {})
        modern = f'{root}/svg/modern/'
        cursors = []
        for key, c in config.items():
            if key == 'fallback_settings':
                continue
            name = c.get('x11_name', key)
            base = c.get('png', key).split('.')[0].removesuffix('-*')  # 'wait-*.png' -> 'wait'
            frame = read(modern + base + '.svg')
            if frame is not None:
                frames = [frame]
            else:  # animated cursor: a folder of numbered frames
                folder, member = resolve(modern + base)
                names = sorted(n for n in members if n.startswith(folder + '/') and n.endswith('.svg'))
                frames = [t for t in map(read, names) if t] if member is not None and member.isdir() else []
            if not frames:
                continue
            hot = (c.get('x_hotspot', fallback.get('x_hotspot', 128)),
                   c.get('y_hotspot', fallback.get('y_hotspot', 128)))
            delay = c.get('x11_delay', fallback.get('x11_delay', 40))
            sizes = c.get('x11_sizes', fallback.get('x11_sizes', [24]))
            cursors.append((name, c.get('x11_symlinks', []), hot, delay, sizes, frames))
        return cursors


def main(src, icons_dir, svg_dir):
    cursors = read_source(src)

    # 1. Cursor theme with shadow
    theme_dir = os.path.join(icons_dir, SHADOW_THEME)
    cdir = os.path.join(theme_dir, 'cursors')
    os.makedirs(cdir, exist_ok=True)
    for name, links, hot, delay, sizes, frames in cursors:
        shadowed = [shadow_svg(f) for f in frames]
        images = []
        for size in sizes:
            for svg in shadowed:
                w, h, xhot, yhot, pixels = render(svg, size, hot)
                images.append((size, w, h, xhot, yhot, delay, pixels))
        write_xcursor(os.path.join(cdir, name), images)
        for link in links:
            path = os.path.join(cdir, link)
            if os.path.lexists(path):
                os.remove(path)
            os.symlink(name, path)
    index = (f'[Icon Theme]\nName={SHADOW_THEME}\n'
             'Comment=Bibata Modern Classic with a soft drop shadow (built from the Bibata source, GPL-3.0)\n'
             f'Inherits="{THEME}"\n')
    for fname in ('index.theme', 'cursor.theme'):
        with open(os.path.join(theme_dir, fname), 'w', encoding='utf-8') as f:
            f.write(index)

    # 2. Drawings for cursor-shake: plain, and with shadow
    for theme, pad, wrap in ((THEME, 0, None), (SHADOW_THEME, PAD, shadow_svg)):
        out = os.path.join(svg_dir, theme)
        os.makedirs(out, exist_ok=True)
        hotspots = {}
        for name, _links, hot, _delay, _sizes, frames in cursors:
            with open(os.path.join(out, name + '.svg'), 'w', encoding='utf-8') as f:
                f.write(wrap(frames[0]) if wrap else frames[0])
            hotspots[name] = list(hot)
        with open(os.path.join(out, 'hotspots.json'), 'w', encoding='utf-8') as f:
            json.dump({'canvas': CANVAS, 'pad': pad, 'hotspots': hotspots}, f, indent=1, sort_keys=True)
    print(f'{len(cursors)} cursors')


if __name__ == '__main__':
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
