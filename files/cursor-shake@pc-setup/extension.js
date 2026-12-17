// Shake Cursor for Cinnamon on Wayland: shake the mouse and the pointer grows so you can
// find it, like KDE Plasma's "Shake Cursor". The Wayland twin of ~/.local/bin/cursor-shake
// (which does the same on X11, where this extension stays idle).
//
// On Wayland only the compositor knows where the pointer is and can hide it, so this runs
// inside Cinnamon. When the pointer moves back and forth quickly, the real cursor is hidden
// and a large, sharp copy of it is drawn on top of everything (it never takes clicks). The
// more you keep moving, the bigger it gets (up to 8x by default). It shrinks back when you
// hold the mouse still or click. It never grows in games: not while a mouse button is held,
// not when the cursor is hidden, not in fullscreen or borderless-fullscreen windows or Steam
// games, and not while anything runs with GameMode (gamemoderun).
//
// Sharp at any size: the cursor is drawn from ~/.local/share/cursor-shake/<theme>/<name>.svg
// (made by make-bibata-cursors.py). Wayland apps hand Cinnamon a cursor *image*, not a name,
// so the image is recognised by comparing it with the cursor theme's own images. Unknown
// cursors are scaled up as they are (a bit softer).
//
// Settings: ~/.config/cursor-shake.conf, the same file as the X11 version (read again
// automatically when it changes).

const Clutter = imports.gi.Clutter;
const Cinnamon = imports.gi.Cinnamon;
const Cogl = imports.gi.Cogl;
const GdkPixbuf = imports.gi.GdkPixbuf;
const Gio = imports.gi.Gio;
const GLib = imports.gi.GLib;
const Meta = imports.gi.Meta;
imports.gi.versions.Rsvg = '2.0';
const Rsvg = imports.gi.Rsvg;
const Main = imports.ui.main;
const Magnifier = imports.ui.magnifier;

const DEFAULTS = {
    magnification: 8.0,  // largest size, as a multiple of the normal cursor size
    step: 0.5,           // size added when a shake is detected
    growth: 3.0,         // size added per 1000 pixels you move while it is enlarged
    sensitivity: 4.0,    // how shaky the movement must be; lower = triggers more easily
    interval: 1.0,       // seconds of movement history that are looked at
    min_distance: 100,   // a shake must span at least this many pixels
    hold: 0.6,           // seconds the mouse must be still before the cursor shrinks
    grow_time: 0.15,     // how smoothly it follows growth (seconds)
    shrink_time: 0.35,   // seconds to shrink back
};
const CONFIG_PATH = GLib.build_filenamev([GLib.get_user_config_dir(), 'cursor-shake.conf']);
const SVG_DIR = GLib.build_filenamev([GLib.get_user_data_dir(), 'cursor-shake']);
const FRAME_MS = 8;           // animation step while enlarged
const MATCH_LIMIT = 6;        // average colour difference (0-255) still counted as the same cursor
const BUTTONS = Clutter.ModifierType.BUTTON1_MASK | Clutter.ModifierType.BUTTON2_MASK |
                Clutter.ModifierType.BUTTON3_MASK;
const XCURSOR_MAGIC = 0x72756358;   // "Xcur"
// When several theme cursors look alike to the extension (same size and hotspot), the one
// that apps use most is shown until a comparison says otherwise.
const COMMON = ['left_ptr', 'default', 'xterm', 'text', 'hand2', 'pointer', 'top_side', 'bottom_side',
                'left_side', 'right_side', 'top_left_corner', 'top_right_corner', 'bottom_left_corner',
                'bottom_right_corner', 'sb_h_double_arrow', 'sb_v_double_arrow', 'fleur', 'watch'];
const XCURSOR_IMAGE = 0xfffd0002;

var app = null;  // the running instance (var: reachable from Looking Glass for debugging)

function log(msg) {
    global.log(`cursor-shake: ${msg}`);
}

function now() {
    return GLib.get_monotonic_time() / 1e6;
}

function loadConfig() {
    const cfg = Object.assign({}, DEFAULTS);
    const keyFile = new GLib.KeyFile();
    try {
        keyFile.load_from_file(CONFIG_PATH, GLib.KeyFileFlags.NONE);
        for (const key of Object.keys(DEFAULTS)) {
            if (!keyFile.has_key('cursor-shake', key))
                continue;
            const value = parseFloat(keyFile.get_value('cursor-shake', key));
            if (Number.isFinite(value))
                cfg[key] = value;
            else
                log(`ignoring invalid value for ${key} in ${CONFIG_PATH}`);
        }
    } catch (e) {
        // no settings file (or no [cursor-shake] section): defaults
    }
    cfg.magnification = Math.max(1.0, cfg.magnification);
    cfg.step = Math.max(0.05, cfg.step);
    cfg.growth = Math.max(0.0, cfg.growth);
    return cfg;
}

// --------------------------------------------------------------------------
// Shake detection (same approach as KWin's ShakeDetector, same as the X11 version)
// --------------------------------------------------------------------------

function sameSign(a, b) {
    // Zero counts as either sign, so pausing on one axis is not a reversal.
    return (a >= 0 && b >= 0) || (a <= 0 && b <= 0);
}

class ShakeDetector {
    constructor(cfg) {
        this.interval = cfg.interval;
        this.sensitivity = cfg.sensitivity;
        this.minDistance = cfg.min_distance;
        this.history = [];  // [x, y, t]
    }

    reset() {
        this.history = [];
    }

    update(x, y, t) {
        const h = this.history;
        let cut = 0;
        while (cut < h.length && t - h[cut][2] >= this.interval)
            cut++;
        if (cut)
            h.splice(0, cut);

        // Still moving in the same direction: just extend the last segment.
        if (h.length >= 2) {
            const last = h[h.length - 1], prev = h[h.length - 2];
            if (sameSign(last[0] - prev[0], x - last[0]) && sameSign(last[1] - prev[1], y - last[1])) {
                last[0] = x; last[1] = y; last[2] = t;
                return false;
            }
        }
        h.push([x, y, t]);

        let distance = 0;
        let left = h[0][0], right = h[0][0], top = h[0][1], bottom = h[0][1];
        for (let i = 1; i < h.length; i++) {
            distance += Math.hypot(h[i][0] - h[i - 1][0], h[i][1] - h[i - 1][1]);
            left = Math.min(left, h[i][0]); right = Math.max(right, h[i][0]);
            top = Math.min(top, h[i][1]); bottom = Math.max(bottom, h[i][1]);
        }
        const diagonal = Math.hypot(right - left, bottom - top);
        if (diagonal < this.minDistance)
            return false;
        if (distance / diagonal > this.sensitivity) {
            this.history = [];
            return true;
        }
        return false;
    }
}

// --------------------------------------------------------------------------
// The cursor theme: which theme image is on screen, and sharp big copies of it
// --------------------------------------------------------------------------

function iconDirs() {
    return [GLib.build_filenamev([GLib.get_user_data_dir(), 'icons']),
            GLib.build_filenamev([GLib.get_home_dir(), '.icons']),
            ...GLib.get_system_data_dirs().map(d => GLib.build_filenamev([d, 'icons'])),
            '/usr/share/pixmaps'];
}

function themeInherits(indexPath) {
    const keyFile = new GLib.KeyFile();
    try {
        keyFile.load_from_file(indexPath, GLib.KeyFileFlags.NONE);
        return keyFile.get_string('Icon Theme', 'Inherits').split(',')
            .map(s => s.trim().replace(/^"|"$/g, '')).filter(s => s);
    } catch (e) {
        return [];
    }
}

// [theme, cursors folder] of a theme and every theme it inherits from
function themeCursorDirs(theme, seen = new Set()) {
    if (seen.has(theme) || seen.size > 10)
        return [];
    seen.add(theme);
    const dirs = [];
    let parents = null;
    for (const base of iconDirs()) {
        const tdir = GLib.build_filenamev([base, theme]);
        const cdir = GLib.build_filenamev([tdir, 'cursors']);
        if (GLib.file_test(cdir, GLib.FileTest.IS_DIR))
            dirs.push([theme, cdir]);
        const index = GLib.build_filenamev([tdir, 'index.theme']);
        if (parents === null && GLib.file_test(index, GLib.FileTest.IS_REGULAR))
            parents = themeInherits(index);
    }
    for (const parent of parents || [])
        dirs.push(...themeCursorDirs(parent, seen));
    return dirs;
}

function readAt(stream, pos, length) {
    stream.seek(pos, GLib.SeekType.SET, null);
    const data = stream.read_bytes(length, null).toArray();
    if (data.length < length)
        throw new Error('file too short');
    return data;
}

function view(data) {
    return new DataView(data.buffer, data.byteOffset, data.byteLength);
}

// Every image size of one Xcursor file: {nominal: [w, h, xhot, yhot, [frame offsets]]}
function xcursorImages(path) {
    const stream = Gio.File.new_for_path(path).read(null);
    try {
        const head = view(readAt(stream, 0, 16));
        if (head.getUint32(0, true) !== XCURSOR_MAGIC)
            return {};
        const ntoc = head.getUint32(12, true);
        if (ntoc > 20000)
            return {};
        const toc = view(readAt(stream, head.getUint32(4, true), ntoc * 12));
        const frames = new Map();
        for (let i = 0; i < ntoc; i++) {
            if (toc.getUint32(i * 12, true) !== XCURSOR_IMAGE)
                continue;
            const nominal = toc.getUint32(i * 12 + 4, true);
            if (!frames.has(nominal))
                frames.set(nominal, []);
            frames.get(nominal).push(toc.getUint32(i * 12 + 8, true));
        }
        const images = {};
        for (const [nominal, positions] of frames) {
            const chunk = view(readAt(stream, positions[0], 36));
            images[nominal] = [chunk.getUint32(16, true), chunk.getUint32(20, true),
                               chunk.getUint32(24, true), chunk.getUint32(28, true), positions];
        }
        return images;
    } finally {
        stream.close(null);
    }
}

// Premultiplied BGRA pixels of one Xcursor image
function xcursorPixels(path, pos, width, height) {
    const stream = Gio.File.new_for_path(path).read(null);
    try {
        return readAt(stream, pos + 36, width * height * 4);
    } finally {
        stream.close(null);
    }
}

// Knows, for every (width, height, hotspot), which theme cursors have an image like that.
// Built a file at a time in the background, so Cinnamon never stalls on it.
class ThemeIndex {
    constructor(theme) {
        this.theme = theme;
        this.byKey = new Map();   // "w,h,xhot,yhot" -> [{name, theme, path, nominal, positions}]
        this.byName = new Map();  // name -> {theme, path}
        this.ready = false;
        this._pixels = new Map();
        const files = [], names = new Set();
        for (const [owner, dir] of themeCursorDirs(theme)) {
            try {
                const children = Gio.File.new_for_path(dir).enumerate_children(
                    'standard::name,standard::is-symlink', Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, null);
                let info;
                while ((info = children.next_file(null)) !== null) {
                    const name = info.get_name();
                    // aliases are symlinks to the real files; the first theme to have a name wins
                    if (info.get_is_symlink() || names.has(name))
                        continue;
                    names.add(name);
                    files.push([owner, name, GLib.build_filenamev([dir, name])]);
                }
                children.close(null);
            } catch (e) {
                log(`cannot read ${dir}: ${e.message}`);
            }
        }
        this._source = GLib.idle_add(GLib.PRIORITY_LOW, () => {
            const next = files.shift();
            if (next === undefined) {
                this.ready = true;
                this._source = 0;
                return GLib.SOURCE_REMOVE;
            }
            const [owner, name, path] = next;
            try {
                const images = xcursorImages(path);
                for (const nominal of Object.keys(images)) {
                    const [w, h, xhot, yhot, positions] = images[nominal];
                    const key = `${w},${h},${xhot},${yhot}`;
                    if (!this.byKey.has(key))
                        this.byKey.set(key, []);
                    this.byKey.get(key).push({name, theme: owner, path, nominal: +nominal, w, h, positions});
                }
                this.byName.set(name, {theme: owner, path, images});
            } catch (e) {
                // not an Xcursor file
            }
            return GLib.SOURCE_CONTINUE;
        });
    }

    destroy() {
        if (this._source)
            GLib.source_remove(this._source);
        this._source = 0;
    }

    candidates(w, h, xhot, yhot) {
        return this.byKey.get(`${w},${h},${xhot},${yhot}`) || [];
    }

    pixels(entry, pos) {
        const key = `${entry.path}:${pos}`;
        if (!this._pixels.has(key))
            this._pixels.set(key, xcursorPixels(entry.path, pos, entry.w, entry.h));
        return this._pixels.get(key);
    }
}

function rgb(pixbuf) {
    return {data: pixbuf.read_pixel_bytes().toArray(), n: pixbuf.get_n_channels(), stride: pixbuf.get_rowstride()};
}

// How far a theme image composited over `under` is from `over` (0 = identical, 255 = opposite).
// `over` and `under` are the screen around the pointer with and without the cursor drawn.
function matchError(cursor, w, h, over, under) {
    const a = over.data, na = over.n, ra = over.stride;
    const b = under.data, nb = under.n, rb = under.stride;
    let err = 0;
    for (let y = 0; y < h; y++) {
        for (let x = 0; x < w; x++) {
            const i = (y * w + x) * 4, ia = y * ra + x * na, ib = y * rb + x * nb;
            const keep = (255 - cursor[i + 3]) / 255;  // premultiplied BGRA
            err += Math.abs(cursor[i + 2] + b[ib] * keep - a[ia]) +
                   Math.abs(cursor[i + 1] + b[ib + 1] * keep - a[ia + 1]) +
                   Math.abs(cursor[i] + b[ib + 2] * keep - a[ia + 2]);
        }
    }
    return err / (w * h * 3);
}

const svgHotspots = new Map();

function svgInfo(folder) {
    if (!svgHotspots.has(folder)) {
        let info = {};
        try {
            const [, data] = GLib.file_get_contents(GLib.build_filenamev([folder, 'hotspots.json']));
            info = JSON.parse(new TextDecoder().decode(data));
        } catch (e) {
            // no vector drawings for this theme
        }
        svgHotspots.set(folder, info);
    }
    return svgHotspots.get(folder);
}

// A cursor drawing from ~/.local/share/cursor-shake/<theme>/<name>.svg for a cursor of
// `size` pixels (plus room for a shadow, if the drawing has one). Null if there is none.
function svgImage(theme, name, size, shown) {
    const folder = GLib.build_filenamev([SVG_DIR, theme]);
    const path = GLib.build_filenamev([folder, `${name}.svg`]);
    const info = svgInfo(folder);
    const hot = info.hotspots && info.hotspots[name];
    if (!hot || !GLib.file_test(path, GLib.FileTest.IS_REGULAR))
        return null;
    const canvasUnits = Number(info.canvas || 256);   // drawing units of the cursor itself
    const pad = Number(info.pad || 0);                // extra units around it (shadow)
    const k = size / canvasUnits;
    const padPx = Math.ceil(pad * k);
    const n = size + 2 * padPx;
    let handle;
    try {
        handle = Rsvg.Handle.new_from_file(path);
    } catch (e) {
        log(`cannot draw ${path}: ${e.message}`);
        return null;
    }
    const canvas = new Clutter.Canvas();
    canvas.set_size(n, n);
    canvas.connect('draw', (_canvas, cr, _w, _h) => {
        cr.save();
        cr.setOperator(imports.cairo.Operator.CLEAR);
        cr.paint();
        cr.restore();
        const viewport = new Rsvg.Rectangle({
            x: padPx - pad * k, y: padPx - pad * k,
            width: (canvasUnits + 2 * pad) * k, height: (canvasUnits + 2 * pad) * k,
        });
        try {
            handle.render_document(cr, viewport);
        } catch (e) {
            log(`cannot draw ${path}: ${e.message}`);
        }
        cr.$dispose();
        return true;
    });
    canvas.invalidate();
    return {
        content: canvas, width: n, height: n,
        xhot: Math.min(n - 1, padPx + Math.floor(hot[0] * k)),
        yhot: Math.min(n - 1, padPx + Math.floor(hot[1] * k)),
        unit: shown / size,  // on-screen pixels per image pixel at normal size
        name,
    };
}

// The theme's own bitmap, the smallest size of at least `want` pixels (or its largest)
function bitmapImage(index, name, want, shown) {
    const entry = index.byName.get(name);
    if (!entry)
        return null;
    const sizes = Object.keys(entry.images).map(Number).sort((a, b) => a - b);
    if (!sizes.length)
        return null;
    const nominal = sizes.find(s => s >= want) || sizes[sizes.length - 1];
    const [w, h, xhot, yhot, positions] = entry.images[nominal];
    try {
        const image = new Clutter.Image();
        image.set_data(xcursorPixels(entry.path, positions[0], w, h), Cogl.PixelFormat.BGRA_8888_PRE, w, h, w * 4);
        return {content: image, width: w, height: h, xhot, yhot, unit: shown / nominal, name};
    } catch (e) {
        return null;
    }
}

// --------------------------------------------------------------------------
// The big cursor
// --------------------------------------------------------------------------

class ShakeCursor {
    constructor() {
        this.cfg = loadConfig();
        this.detector = new ShakeDetector(this.cfg);
        this.tracker = Meta.CursorTracker.get_for_display(global.display);
        this.seat = Clutter.get_default_backend().get_default_seat();
        this.settings = new Gio.Settings({schema_id: 'org.cinnamon.desktop.interface'});
        this.index = null;
        this.images = new Map();      // cached big images: "theme/name/size"
        this.known = null;            // [sprite, image] of the last cursor looked up
        this.lastSeen = new Map();    // "w,h,xhot,yhot" -> theme cursor it last turned out to be
        this.comparing = 0;           // comparisons running (they need the real cursor shown)
        this.painted = false;         // our cursor has been drawn since it appeared
        this.destroyed = false;
        this.image = null;
        this.active = false;
        this.hidden = false;          // we hid the real cursor
        this.scale = 1.0;             // size shown now
        this.target = 1.0;            // size it is growing towards
        this.shrinking = null;        // [start size, start time] while shrinking back
        this.clicked = false;         // a button was pressed while enlarged
        this.lastFrame = 0;
        this.lastShake = 0;           // last time it was told to stay big
        this.lastPos = null;
        this.serial = 0;
        this.frameSource = 0;
        this.shapeSource = 0;

        this.actor = new Clutter.Actor({reactive: false, visible: false, name: 'cursor-shake'});
        this.actor.set_content_scaling_filters(Clutter.ScalingFilter.TRILINEAR, Clutter.ScalingFilter.LINEAR);
        global.stage.add_child(this.actor);

        this.signals = [
            [this.tracker, this.tracker.connect('cursor-moved', (_t, x, y) => this.onMove(x, y))],
            [this.tracker, this.tracker.connect('pointer-button', (_t, _button, pressed) => this.onButton(pressed))],
            [this.tracker, this.tracker.connect('cursor-changed', () => this.onCursorChanged())],
            [this.settings, this.settings.connect('changed', (_s, key) => {
                if (key === 'cursor-theme' || key === 'cursor-size')
                    this.resetTheme();
            })],
        ];
        this.monitor = Gio.File.new_for_path(CONFIG_PATH).monitor_file(Gio.FileMonitorFlags.NONE, null);
        this.monitor.connect('changed', () => {
            this.cfg = loadConfig();
            this.detector = new ShakeDetector(this.cfg);
            this.images.clear();
            this.lastSeen.clear();
            this.known = null;
        });
        // GameMode (gamemoderun) says how many games are running; its count is kept up to
        // date by D-Bus itself, so checking it costs nothing. Not started just for this.
        this.gameMode = null;
        this.gameModeCancel = new Gio.Cancellable();
        Gio.DBusProxy.new_for_bus(Gio.BusType.SESSION, Gio.DBusProxyFlags.DO_NOT_AUTO_START, null,
            'com.feralinteractive.GameMode', '/com/feralinteractive/GameMode', 'com.feralinteractive.GameMode',
            this.gameModeCancel, (_obj, res) => {
                try {
                    this.gameMode = Gio.DBusProxy.new_for_bus_finish(res);
                } catch (e) {
                    // no GameMode (or shutting down): only the window checks are used
                }
            });
        this.resetTheme();
    }

    destroy() {
        this.destroyed = true;
        this.deactivate();
        this.gameModeCancel.cancel();
        for (const [object, id] of this.signals)
            object.disconnect(id);
        this.monitor.cancel();
        if (this.shapeSource)
            GLib.source_remove(this.shapeSource);
        if (this.index)
            this.index.destroy();
        this.actor.destroy();
    }

    resetTheme() {
        if (this.index)
            this.index.destroy();
        this.index = new ThemeIndex(this.settings.get_string('cursor-theme'));
        this.images.clear();
        this.lastSeen.clear();
        this.known = null;
    }

    // -- which cursor is on screen ----------------------------------------------

    // The cursor image as it is (used until, or if, it is recognised)
    spriteImage(sprite) {
        const content = new Magnifier.MouseSpriteContent();
        content.texture = sprite;
        const [xhot, yhot] = this.tracker.get_hot();
        return {content, width: sprite.get_width(), height: sprite.get_height(), xhot, yhot, unit: 1, name: null};
    }

    // A sharp big copy of theme cursor `name` that is `shown` pixels on screen
    bigImage(entryTheme, name, shown) {
        const want = Math.ceil(shown * this.cfg.magnification);
        const key = `${entryTheme}/${name}/${shown}/${want}`;
        if (!this.images.has(key)) {
            const theme = this.index.theme;
            this.images.set(key, svgImage(theme, name, want, shown) ||
                                 (entryTheme !== theme && svgImage(entryTheme, name, want, shown)) ||
                                 bitmapImage(this.index, name, want, shown));
        }
        return this.images.get(key);
    }

    // The best image for the cursor on screen now. Calls `done(image)` at once when that is
    // clear. Otherwise, with `interim`, first with the best guess (or the plain sprite); the
    // theme image is put on screen once it is recognised. Null means there is no cursor
    // (an app hid it).
    findImage(done, interim = true) {
        const sprite = this.tracker.get_sprite();
        if (!sprite)
            return done(null);
        if (this.known && this.known[0] === sprite)
            return done(this.known[1]);
        const [xhot, yhot] = this.tracker.get_hot();
        const w = sprite.get_width(), h = sprite.get_height();
        const plain = this.spriteImage(sprite);
        const found = image => {
            image = image || plain;
            this.known = [sprite, image];
            return image;
        };
        const candidates = this.index.ready ? this.index.candidates(w, h, xhot, yhot) : [];
        const names = [...new Set(candidates.map(c => c.name))];
        if (names.length === 0)
            return done(found(null));
        if (names.length === 1)
            return done(found(this.bigImage(candidates[0].theme, names[0], candidates[0].nominal)));
        // Several theme cursors share this size and hotspot (the arrow and "copy", the window's
        // top-edge resize arrow and "top_tee", ...): compare the screen with and without the
        // cursor drawn. Apps send a new image every time the shape changes, several times a
        // second when you shake across a title bar, so a guess is shown at once: what this
        // shape turned out to be last time, else the most common cursor of the ones that fit.
        const key = `${w},${h},${xhot},${yhot}`;
        const rank = c => (i => i < 0 ? COMMON.length : i)(COMMON.indexOf(c.name));
        const pick = this.lastSeen.get(key) || candidates.reduce((a, b) => rank(b) < rank(a) ? b : a);
        const guess = this.bigImage(pick.theme, pick.name, pick.nominal) || plain;
        // While ours is big the real cursor is hidden, and a comparison needs it on screen:
        // keep the guess (the next shake checks it, while the real cursor is still visible).
        if (this.hidden)
            return done(guess);
        if (interim)
            done(guess);
        this.compare(sprite, w, h, xhot, yhot, best => {
            if (best)
                this.lastSeen.set(key, best);
            // no match (at a screen edge the screenshots come out too small): keep the guess
            const image = found((best && this.bigImage(best.theme, best.name, best.nominal)) || guess);
            if (this.active && this.tracker.get_sprite() === sprite && image !== this.image)
                this.setImage(image);
        }, candidates);
    }

    compare(sprite, w, h, xhot, yhot, done, candidates) {
        // The screenshot "with cursor" is empty while the real cursor is hidden: keep it shown
        // until both screenshots are taken (ours appears in the same frame a shake starts).
        this.comparing++;
        this.syncPointer();
        const [px, py] = global.get_pointer();
        const base = GLib.build_filenamev([GLib.get_user_runtime_dir(), `cursor-shake-${this.serial++}`]);
        const paths = [`${base}-with.png`, `${base}-without.png`];
        let left = 2, ok = true;
        const finished = (_obj, success) => {
            ok = ok && success;
            if (--left)
                return;
            let best = null;
            try {
                const shots = ok ? paths.map(p => GdkPixbuf.Pixbuf.new_from_file(p)) : [];
                if (shots.length && shots.every(s => s.get_width() === w && s.get_height() === h)) {
                    const [over, under] = shots.map(rgb);
                    let bestError = MATCH_LIMIT;
                    for (const c of candidates) {
                        for (const pos of c.positions.slice(0, 64)) {  // animated cursors: every frame
                            const error = matchError(this.index.pixels(c, pos), w, h, over, under);
                            if (error < bestError) {
                                bestError = error;
                                best = c;
                            }
                        }
                    }
                }
            } catch (e) {
                log(`cannot recognise the cursor: ${e.message}`);
            }
            for (const p of paths)
                GLib.unlink(p);
            this.comparing--;
            if (this.destroyed)
                return;
            this.syncPointer();
            done(best);
        };
        // Both from the same frame; at a screen edge they come out smaller and are not used
        new Cinnamon.Screenshot().screenshot_area(true, Math.round(px) - xhot, Math.round(py) - yhot, w, h,
                                                  paths[0], false, finished);
        new Cinnamon.Screenshot().screenshot_area(false, Math.round(px) - xhot, Math.round(py) - yhot, w, h,
                                                  paths[1], false, finished);
    }

    // -- showing it ---------------------------------------------------------------

    setImage(image) {
        this.image = image;
        this.actor.set_content(image.content);
        this.actor.set_size(image.width, image.height);
        this.actor.set_pivot_point(image.xhot / image.width, image.yhot / image.height);
        this.place();
    }

    place(px, py) {
        if (px === undefined)
            [px, py] = global.get_pointer();
        const img = this.image, f = this.scale * img.unit;
        this.actor.set_position(Math.round(px) - img.xhot, Math.round(py) - img.yhot);
        this.actor.set_scale(f, f);
    }

    // -- size -----------------------------------------------------------------------

    grow(amount, t) {
        if (this.clicked)  // you clicked: it is shrinking away, don't regrow
            return;
        this.lastShake = t;
        if (this.shrinking !== null) {  // moving again while shrinking: grow from here
            this.shrinking = null;
            this.target = this.scale;
        }
        this.target = Math.min(this.cfg.magnification, Math.max(this.target, this.scale) + amount);
    }

    shrink(t) {
        if (this.shrinking === null)
            this.shrinking = [this.scale, t];
    }

    // Never enlarge in a game: aiming or flicking the mouse looks just like a shake there.
    // (Games that hide the cursor, and holding a button, are already covered elsewhere.)
    inGame() {
        const count = this.gameMode && this.gameMode.get_cached_property('ClientCount');
        if (count && count.unpack() > 0)
            return true;  // something runs with gamemoderun
        const w = global.display.focus_window;
        if (!w)
            return false;
        if (w.is_fullscreen())
            return true;
        const cls = (w.get_wm_class() || '').toLowerCase();
        if (cls.startsWith('steam_app_') || cls === 'gamescope')
            return true;  // a Steam game, even in a window
        // borderless "windowed fullscreen": the window covers its whole monitor
        const r = w.get_frame_rect(), m = global.display.get_monitor_geometry(w.get_monitor());
        return r.x <= m.x && r.y <= m.y && r.x + r.width >= m.x + m.width && r.y + r.height >= m.y + m.height;
    }

    onShake(t) {
        if (!this.active && this.inGame())
            return;
        if (!this.active) {
            let image = null;
            this.findImage(found => { image = image || found; });
            if (image === null)
                return;
            this.activate(image, t);
        }
        this.grow(this.cfg.step, t);
    }

    activate(image, t) {
        this.active = true;
        this.scale = this.target = 1.0;
        this.shrinking = null;
        this.clicked = false;
        this.lastFrame = t;
        this.setImage(image);
        global.stage.set_child_above_sibling(this.actor, null);
        this.actor.show();
        // hide the real cursor once ours is on screen
        this.painted = false;
        const id = global.stage.connect('after-paint', () => {
            global.stage.disconnect(id);
            this.painted = true;
            this.syncPointer();
        });
        this.frameSource = GLib.timeout_add(GLib.PRIORITY_HIGH, FRAME_MS, () => this.frame());
    }

    deactivate() {
        if (this.frameSource)
            GLib.source_remove(this.frameSource);
        this.frameSource = 0;
        this.actor.hide();
        this.active = false;
        this.painted = false;
        this.syncPointer();
        this.scale = this.target = 1.0;
        this.shrinking = null;
        this.clicked = false;
        this.detector.reset();
    }

    // The real cursor is hidden while ours is on screen, except while a comparison needs it.
    syncPointer() {
        const hide = this.active && this.painted && this.comparing === 0;
        if (hide === this.hidden)
            return;
        if (hide) {
            // Muffin takes the pointer away from the app under it while the cursor is
            // hidden, so scrolling and clicks would get lost. Keep it there (as Cinnamon's
            // own magnifier does).
            this.seat.inhibit_unfocus();
            this.tracker.set_pointer_visible(false);
        } else {
            this.tracker.set_pointer_visible(true);
            this.seat.uninhibit_unfocus();
        }
        this.hidden = hide;
    }

    frame() {
        const t = now();
        const [px, py, mods] = global.get_pointer();
        if (mods & BUTTONS) {  // you clicked: found it, shrink back
            this.clicked = true;
            this.shrink(t);
        }
        const dt = t - this.lastFrame;
        this.lastFrame = t;
        if (this.shrinking === null && t - this.lastShake > this.cfg.hold)
            this.shrink(t);  // mouse held still: shrink back
        if (this.shrinking !== null) {
            const [start, t0] = this.shrinking;
            const d = this.cfg.shrink_time;
            const p = d <= 0 ? 1.0 : Math.min(1.0, (t - t0) / d);
            this.scale = start + (1.0 - start) * p * p * (3 - 2 * p);
            if (p >= 1.0) {
                this.frameSource = 0;  // this source ends by returning REMOVE below
                this.deactivate();
                return GLib.SOURCE_REMOVE;
            }
        } else {  // follow the target size smoothly
            const tau = Math.max(0.01, this.cfg.grow_time / 3);
            this.scale += (this.target - this.scale) * (1 - Math.exp(-dt / tau));
        }
        this.place(px, py);
        return GLib.SOURCE_CONTINUE;
    }

    // -- input --------------------------------------------------------------------

    onMove(x, y) {
        const t = now();
        // Sample only the idle shake detector. Keep active tracking at full rate.
        if (!this.active && t - (this.lastShakeSample ?? -Infinity) < 0.008)
            return;
        this.lastShakeSample = t;
        const moved = this.lastPos ? Math.hypot(x - this.lastPos[0], y - this.lastPos[1]) : 0;
        this.lastPos = [x, y];
        const [, , mods] = global.get_pointer();
        if (mods & BUTTONS)  // dragging, drawing, gaming: never enlarge
            this.detector.reset();
        else if (this.detector.update(x, y, t))
            this.onShake(t);
        else if (this.active)  // the more you move, the bigger it gets
            this.grow(Math.min(moved, 300) / 1000 * this.cfg.growth, t);
        if (this.active)
            this.place(x, y);
    }

    onButton(pressed) {
        if (pressed) {
            this.detector.reset();
            this.lastShakeSample = -Infinity;
        }
        if (this.active && pressed) {
            this.clicked = true;
            this.shrink(now());
        }
    }

    onCursorChanged() {
        // follow shape changes (arrow -> text beam ...), at most every 50 ms
        if (!this.active || this.shapeSource)
            return;
        this.shapeSource = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 50, () => {
            this.shapeSource = 0;
            if (this.active) {
                this.findImage(image => {
                    if (!this.active)
                        return;
                    if (image === null)
                        this.deactivate();  // the app hid the cursor (game, video)
                    else if (image !== this.image)
                        this.setImage(image);
                }, false);
            }
            return GLib.SOURCE_REMOVE;
        });
    }
}

// --------------------------------------------------------------------------
// Extension entry points
// --------------------------------------------------------------------------

function init(_metadata) {
}

function enable() {
    if (!Meta.is_wayland_compositor()) {
        log('X11 session: the cursor-shake program handles this here');
        return;
    }
    try {
        app = new ShakeCursor();
    } catch (e) {
        global.logError(`cursor-shake: ${e.message}`);
        app = null;
    }
}

function disable() {
    if (app)
        app.destroy();
    app = null;
}
