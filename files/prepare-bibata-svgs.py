#!/usr/bin/env python3
"""Make sharp vector versions of the Bibata Modern Classic cursors for cursor-shake,
so the shaken cursor stays crisp at any size instead of stretching the 96 px bitmaps.

Usage:  python3 -I prepare-bibata-svgs.py SOURCE.tar.gz OUT_DIR

SOURCE.tar.gz is the Bibata_Cursor source release (github.com/ful1e5/Bibata_Cursor, GPL-3.0).
Writes OUT_DIR/<cursor name>.svg in the Classic colours (black fill, white outline) and
OUT_DIR/hotspots.json (the tip of each cursor, in 256-unit drawing coordinates).
The archive is only read, never extracted to disk.
"""
import json
import os
import posixpath
import re
import sys
import tarfile
import tomllib

# From Bibata's render.json, entry "Bibata-Modern-Classic"
COLORS = {'#00FF00': '#000000', '#0000FF': '#FFFFFF', '#FF0000': '#000000'}


def main(src, out):
    with tarfile.open(src) as tar:
        members = {m.name.rstrip('/'): m for m in tar.getmembers()}
        root = next(iter(members)).split('/')[0]

        def resolve(name):
            """Follow symlinks inside the archive (svg/modern/* point into svg/groups/)."""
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
            return tar.extractfile(member).read()

        config = tomllib.loads(read(f'{root}/configs/normal/x.build.toml').decode())
        cursors = config['cursors']
        fallback = cursors.get('fallback_settings', {})
        modern = f'{root}/svg/modern/'
        hotspots = {}
        os.makedirs(out, exist_ok=True)
        for key, c in cursors.items():
            if key == 'fallback_settings':
                continue
            name = c.get('x11_name', key)
            if '/' in name or name.startswith('.'):
                continue
            base = c.get('png', key).split('.')[0].removesuffix('-*')  # 'wait-*.png' -> 'wait'
            data = read(modern + base + '.svg')
            if data is None:  # animated cursor: a folder of frames, use the first one
                folder, member = resolve(modern + base)
                if member is not None and member.isdir():
                    frames = sorted(n for n in members if n.startswith(folder + '/') and n.endswith('.svg'))
                    data = read(frames[0]) if frames else None
            if data is None:
                continue
            text = data.decode('utf-8')
            for placeholder, color in COLORS.items():
                text = re.sub(re.escape(placeholder), color, text, flags=re.IGNORECASE)
            with open(os.path.join(out, name + '.svg'), 'w', encoding='utf-8') as f:
                f.write(text)
            hotspots[name] = [c.get('x_hotspot', fallback.get('x_hotspot', 128)),
                              c.get('y_hotspot', fallback.get('y_hotspot', 128))]
    with open(os.path.join(out, 'hotspots.json'), 'w', encoding='utf-8') as f:
        json.dump({'canvas': 256, 'hotspots': hotspots}, f, indent=1, sort_keys=True)
    print(len(hotspots))


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
