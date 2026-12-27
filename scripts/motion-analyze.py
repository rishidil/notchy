#!/usr/bin/env python3
"""Checks a screen recording of the island against where Notchy says the island is (scripts/motion-check.sh).

Reads the recording (any format ffmpeg reads) and the motion log Notchy writes with NOTCHY_MOTION_LOG, and flags:
  TOP    the island's top edge leaving the top of the screen (the AI tab "dropping" while the window grows)
  JUMP   the island's bottom edge jumping between two frames by more than its spring can move it
  BLANK  frames where the island should be on screen but isn't (blinks)
  RECT   a settled island that isn't where (or as big as) Notchy says it is

Each island change moves on the island's spring, unless the log says `ease <seconds>` (switching tabs eases in and
out over 0.15 s). Logs that give the shape's corner radii (`rtop`, `rbottom`) get their width checked against the
shape's real outline (a notch-shaped island is narrower than its frame below the shoulders and at its bottom corners).

Standard library only (plus ffmpeg on PATH). `--self-test` builds synthetic recordings and checks the detector on them:
a notch-shaped island switching tabs as Notchy does must pass, the same island snapping 90 pt in one frame must fail,
and (given a real motion log with --log) a recording of that journey must pass and one with a 30 pt drop must fail.
"""
import argparse
import math
import os
import subprocess
import sys

DARK = 60  # gray level under which a pixel counts as the black island (the backdrop is mid gray)
FPS = 60
SPRING = (0.42, 0.8)  # NotchViewModel.spring: response, damping fraction


# ---------------------------------------------------------------- motion log

class Island:
    def __init__(self, t, x, y, w, h, visible, expanded, top, rtop=None, rbottom=None, ease=None):
        self.t, self.x, self.y, self.w, self.h = t, x, y, w, h
        self.visible, self.expanded, self.top = visible, expanded, top
        # The shape's corner radii (None in logs from before they were logged), and how long this change eases in
        # and out (None: it springs).
        self.rtop, self.rbottom, self.ease = rtop, rbottom, ease


def parse_log(path):
    screen, main, islands, states, windows = None, None, [], [], []
    with open(path) as f:
        for line in f:
            p = line.split()
            if len(p) < 2:
                continue
            t, kind = float(p[0]), p[1]
            if kind == "screen":
                screen = tuple(float(v) for v in p[2:6])
                main = tuple(float(v) for v in p[p.index("main") + 1:p.index("main") + 5]) if "main" in p else screen
            elif kind == "island":
                x, y, w, h = (float(v) for v in p[2:6])
                kv = dict(zip(p[6::2], p[7::2]))
                num = lambda k: float(kv[k]) if k in kv else None
                islands.append(Island(t, x, y, w, h, kv.get("visible") == "1", kv.get("expanded") == "1",
                                      float(kv.get("top", "0")), num("rtop"), num("rbottom"), num("ease")))
            elif kind == "state":
                states.append((t, p[2]))
            elif kind == "window":
                windows.append((t, tuple(float(v) for v in p[2:6])))
    if screen is None or not islands:
        sys.exit("motion log has no screen or island lines: was NOTCHY_MOTION_LOG set and --demo passed?")
    return screen, main, islands, states, windows


def spring_step(x0, v0, t):
    """Displacement from the target and velocity, t seconds into a spring that started at displacement x0, velocity v0
    (SwiftUI's spring: mass 1, stiffness (2π/response)², damping 4πζ/response)."""
    response, zeta = SPRING
    w0 = 2 * math.pi / response
    a, wd = zeta * w0, w0 * math.sqrt(1 - zeta * zeta)
    b = (v0 + a * x0) / wd
    e, c, s_ = math.exp(-a * t), math.cos(wd * t), math.sin(wd * t)
    return e * (x0 * c + b * s_), e * ((-a * x0 + b * wd) * c + (-a * b - x0 * wd) * s_)


def _bezier(a, b, u):
    return 3 * a * u * (1 - u) ** 2 + 3 * b * u * u * (1 - u) + u ** 3


def ease_in_out(f):
    """SwiftUI's easeInOut (a cubic Bézier through (0.42, 0) and (0.58, 1)): progress at fraction f of its duration."""
    if f <= 0:
        return 0.0
    if f >= 1:
        return 1.0
    lo, hi = 0.0, 1.0
    for _ in range(40):
        mid = (lo + hi) / 2
        if _bezier(0.42, 0.58, mid) < f:
            lo = mid
        else:
            hi = mid
    return _bezier(0.0, 1.0, (lo + hi) / 2)


def step(x0, v0, t, ease):
    """Displacement from the target and velocity, t seconds into a change: on the spring, or easing in and out over
    `ease` seconds from where it was (an eased change starts from rest, as near enough: tabs switch when settled)."""
    if ease is None:
        return spring_step(x0, v0, t)
    h = 1e-3
    x = x0 * (1 - ease_in_out(t / ease))
    return x, (x0 * (1 - ease_in_out((t + h) / ease)) - x) / h


class Expected:
    """Where the island is, frame by frame, in capture coordinates (points, y down): every value Notchy logs runs on the
    island's spring and is retargeted mid-flight keeping its velocity, as SwiftUI does."""

    def __init__(self, islands, screen, origin):
        self.islands, self.screen, self.origin = islands, screen, origin
        # Per change: (time, targets, start displacements, start velocities, ease) for left, top, width, height,
        # drawn top.
        self.segments = []
        pos, vel = list(self.to_capture(islands[0])), [0.0] * 5
        last_t = islands[0].t
        targets = list(pos)
        ease = None
        for isl in islands:
            dt = isl.t - last_t
            for k in range(5):
                x, v = step(pos[k] - targets[k], vel[k], dt, ease) if self.segments else (0.0, 0.0)
                pos[k], vel[k] = targets[k] + x, v
            targets = list(self.to_capture(isl))
            ease = isl.ease
            self.segments.append((isl.t, targets, [p - t for p, t in zip(pos, targets)], list(vel), ease))
            last_t = isl.t

    def to_capture(self, isl):
        sx, sy, sw, sh = self.screen
        ox, oy = self.origin  # capture region's top-left in the island screen's own coordinates (points, y down)
        left = isl.x - sx - ox
        top = (sy + sh) - (isl.y + isl.h) - oy
        return left, top, isl.w, isl.h, isl.top - oy

    def index(self, t):
        lo, hi = 0, len(self.islands) - 1
        if t < self.islands[0].t:
            return -1
        while lo < hi:
            mid = (lo + hi + 1) // 2
            if self.islands[mid].t <= t:
                lo = mid
            else:
                hi = mid - 1
        return lo

    def animated(self, t):
        """(rect on the spring, current target, previous target, seconds since the last change), or None."""
        i = self.index(t)
        if i < 0:
            return None
        start, targets, x0, v0, ease = self.segments[i]
        rect = tuple(tg + step(x, v, t - start, ease)[0] for tg, x, v in zip(targets, x0, v0))
        prev = self.islands[i - 1] if i > 0 else self.islands[i]
        return rect, self.islands[i], prev, t - start

    def bottom_motion(self, t, window=3):
        """The most the modeled bottom edge moves in one frame around t (sync between log and recording is approximate)."""
        best = 0.0
        for k in range(-window, window + 1):
            a, b = self.animated(t + k / FPS), self.animated(t + (k - 1) / FPS)
            if a and b:
                best = max(best, abs((a[0][1] + a[0][3]) - (b[0][1] + b[0][3])))
        return best


# ---------------------------------------------------------------- frames

def frames(video, w, h, crop=None):
    vf = []
    if crop:
        vf.append("crop=%s" % crop)
    vf += ["fps=%d" % FPS, "scale=%d:%d:flags=area" % (w, h), "format=gray"]
    proc = subprocess.Popen(["ffmpeg", "-v", "error", "-i", video, "-vf", ",".join(vf), "-f", "rawvideo", "-"],
                            stdout=subprocess.PIPE)
    size = w * h
    n = 0
    while True:
        buf = proc.stdout.read(size)
        if len(buf) < size:
            break
        yield n, buf
        n += 1
    proc.wait()


DARK_TABLE = bytes(1 if v < DARK else 0 for v in range(256))


def column_extent(buf, w, h, x):
    """First and last dark row in column x (None when there's none)."""
    if x < 0 or x >= w:
        return None
    col = buf[x::w].translate(DARK_TABLE)
    first = col.find(b"\x01")
    if first < 0:
        return None
    return first, col.rfind(b"\x01")


def row_run(buf, w, y, cx):
    """The dark run through (cx, y): its left and right edges, or None."""
    row = buf[y * w:(y + 1) * w].translate(DARK_TABLE)
    if cx < 0 or cx >= w or row[cx] != 1:
        return None
    left = row.rfind(b"\x00", 0, cx) + 1
    right = row.find(b"\x00", cx)
    return left, (w if right < 0 else right)


def dark_fraction(buf, w, h, rect, step=6):
    x0, y0, x1, y1 = (int(round(v)) for v in rect)
    x0, y0, x1, y1 = max(0, x0), max(0, y0), min(w, x1), min(h, y1)
    if x1 - x0 < 4 or y1 - y0 < 4:
        return None
    dark = total = 0
    for y in range(y0, y1, step):
        seg = buf[y * w + x0:y * w + x1].translate(DARK_TABLE)
        dark += seg.count(b"\x01")
        total += len(seg)
    return dark / total if total else None


# ---------------------------------------------------------------- the island's outline

def quad_inset(r, d):
    """How far in from its side a quadratic corner of radius r (NotchShape's) is, d pt from the edge it meets."""
    if r <= 0 or d >= r:
        return 0.0
    return r * (1 - math.sqrt(max(d, 0.0) / r)) ** 2


def circle_inset(r, d):
    if r <= 0 or d >= r:
        return 0.0
    return r - math.sqrt(max(0.0, r * r - (r - max(d, 0.0)) ** 2))


def row_inset(isl_w, isl_h, rtop, rbottom, y):
    """How far in from each side the island's outline is, y pt below its top (NotchShape: quadratic shoulders of
    rtop curving in to the body, then quadratic bottom corners of rbottom; rtop 0 is a continuous rounded rectangle,
    drawn here with circular corners)."""
    b = min(rbottom, isl_h / 2)
    d = isl_h - y
    if rtop <= 0:
        return circle_inset(b, d)
    if y < rtop:
        s = math.sqrt(max(y, 0.0) / rtop)
        return rtop * (2 * s - s * s)
    return rtop + quad_inset(b, d)


def expected_width(iw, ih, rtop, rbottom, d):
    """(fewest, most) points wide the island should measure d pt above its bottom, from the logged radii: exact for
    NotchShape's quadratic corners; a range for the continuous corners beside Apple's island, which curve in a little
    more than a circle near their ends."""
    body = iw - 2 * rtop
    b = min(rbottom, ih / 2)
    if rtop > 0:
        w = body - 2 * quad_inset(b, d)
        return w, w
    return body - 2 * 1.3 * circle_inset(b, d), body - 2 * quad_inset(b, d)


# ---------------------------------------------------------------- measuring and checking

def measure(buf, w, h, exp_rect, pill_half):
    """Top and bottom of the island at side columns (beside Apple's pill), and its width just above its bottom."""
    left, top, iw, ih, _ = exp_rect
    cx = int(round(left + iw / 2))
    half = iw / 2
    cols = []
    for frac in (0.55, 0.7, 0.85):
        d = int(half * frac)
        if d > pill_half + 12:
            cols += [cx - d, cx + d]
    tops, bottoms = [], []
    for x in cols:
        e = column_extent(buf, w, h, x)
        if e:
            tops.append(e[0])
            bottoms.append(e[1])
    def median(v):
        v = sorted(v)
        return v[len(v) // 2] if v else None
    return median(tops), median(bottoms), len(cols), cx


def analyze(video, log, region, out, crop=None, offset=None, verbose=True):
    screen, main, islands, states, _ = parse_log(log)
    rx, ry, rw, rh = region  # capture region, global points from the main screen's top-left
    sx, sy, sw, sh = screen
    # The island screen's top-left in global coordinates, so the region can be put in its coordinates.
    screen_left, screen_top = sx - main[0], (main[1] + main[3]) - (sy + sh)
    origin = (rx - screen_left, ry - screen_top)
    exp = Expected(islands, screen, origin)
    start_file = os.path.join(out, "capture-start")
    t0 = float(open(start_file).read()) if os.path.exists(start_file) else islands[0].t

    # Pass 1: measure every frame against the expected rect at its nominal time (sync refined below).
    pill_half = 112  # Apple's pill is about 200 pt wide at rest; side columns stay outside it
    rows = []
    for n, buf in frames(video, rw, rh, crop):
        rows.append((n, buf))
    if not rows:
        sys.exit("no frames decoded from %s" % video)

    def series(shift):
        out_ = []
        for n, buf in rows[::3]:
            got = exp.animated(t0 + n / FPS + shift)
            if not got or not got[1].visible:
                continue
            rect = got[0]
            if rect[3] < 60:
                continue
            _, bottom, _, _ = measure(buf, rw, rh, rect, pill_half)
            if bottom is not None:
                out_.append(abs(bottom - (rect[1] + rect[3])))
        return sum(out_) / len(out_) if out_ else float("inf")

    if offset is None:
        # Screen recording starts a moment after it's asked to: line the recording up with the log.
        candidates = [i / 30 for i in range(-45, 46)]
        offset = min(candidates, key=series)

    flags = []
    prev_bottom = None
    for n, buf in rows:
        t = t0 + n / FPS + offset
        got = exp.animated(t)
        if not got:
            prev_bottom = None
            continue
        rect, cur, prev, since = got
        left, top, iw, ih, drawn_top = rect
        if not cur.visible:
            prev_bottom = None
            continue
        m_top, m_bottom, ncols, cx = measure(buf, rw, rh, rect, pill_half)
        settled = since > 0.7
        # BLANK: the part of the island that's covered whichever way the spring is going (old ∩ new), minus a margin.
        a, b = exp.to_capture(cur), exp.to_capture(prev)
        inner = (max(a[0], b[0]) + 8, max(a[1], b[1]) + max(a[4], b[4], 0) + 6,
                 min(a[0] + a[2], b[0] + b[2]) - 8, min(a[1] + a[3], b[1] + b[3]) - 8)
        frac = dark_fraction(buf, rw, rh, inner) if prev.visible or since > 0.3 else None
        if frac is not None and frac < 0.3:
            flags.append(("BLANK", n, t, "island should cover %dx%d pt here but %.0f%% is dark"
                          % (inner[2] - inner[0], inner[3] - inner[1], 100 * frac)))
        if ncols:
            # TOP: the island's top edge must stay where Notchy draws it (pinned to the screen's top).
            expected_top = max(cur.top, prev.top) - origin[1]
            if m_top is None:
                if since > 0.25:
                    flags.append(("BLANK", n, t, "no island at its side columns"))
            elif m_top > expected_top + 4:
                flags.append(("TOP", n, t, "top edge %d pt below where it's drawn (%d pt down instead of %d)"
                              % (m_top - expected_top, m_top, expected_top)))
            # JUMP: never faster than the spring can move it (plus 4 pt for rounding and sync).
            if m_bottom is not None and prev_bottom is not None:
                allowed = exp.bottom_motion(t) * 1.6 + 4
                if abs(m_bottom - prev_bottom) > allowed:
                    flags.append(("JUMP", n, t, "bottom edge moved %d pt in one frame (its animation allows %d)"
                                  % (abs(m_bottom - prev_bottom), allowed)))
            # RECT: settled, the island is where and as big as Notchy says.
            if settled and m_bottom is not None:
                want_bottom = top + ih
                if abs(m_bottom - want_bottom) > 4:
                    flags.append(("RECT", n, t, "bottom edge at %d pt, Notchy draws it at %d" % (m_bottom, want_bottom)))
                y = int(want_bottom) - 6
                if 0 <= y < rh:
                    run = row_run(buf, rw, y, cx)
                    if run and run[1] - run[0] < rw - 2:
                        got_w = run[1] - run[0]
                        if cur.rtop is None or cur.rbottom is None:
                            # An older log: only the frame's width to go by.
                            if abs(got_w - iw) > 8:
                                flags.append(("RECT", n, t, "%d pt wide, Notchy draws %d" % (got_w, iw)))
                        else:
                            # The outline's width at the measured row (its pixel's middle), 6 pt either way for
                            # antialiasing and rounding.
                            lo, hi = expected_width(iw, ih, cur.rtop, cur.rbottom, want_bottom - (y + 0.5))
                            if got_w < lo - 6 or got_w > hi + 6:
                                flags.append(("RECT", n, t, "%d pt wide %d pt above its bottom, Notchy draws %d-%d there"
                                              % (got_w, want_bottom - y, lo, hi)))
            prev_bottom = m_bottom
        else:
            prev_bottom = None

    flags += [(kind, max(0, int(round((t - t0 - offset) * FPS))), t, detail) for kind, t, detail in under_apple(log)]
    flags.sort(key=lambda f: f[1])
    return report(flags, rows, video, out, offset, states, t0, crop, (rw, rh), verbose)


def under_apple(log, grace=0.3):
    """UNDER: Notchy drawn under Apple's island (`--events`, Macs with Apple's island). From the log alone: while the
    demo scripts Apple's island (`apple <width> <bottom>` lines), Notchy's visible island must leave Apple's pill room
    beside it (`gap` at least its width) or, floating below it, start below its bottom edge (`top`). Apple's own
    animation and Notchy's hand-over get `grace` seconds; anything longer is a finding, once per episode."""
    events = []
    with open(log) as f:
        for line in f:
            p = line.split()
            if len(p) < 2:
                continue
            if p[1] == "apple" and len(p) >= 3:
                # `apple <w> <bottom> script <n>` or `apple end script <n>`: a newer script replaces an older one's
                # reading, so the older one's later lines (logged ahead, on its own clock) no longer count.
                script = int(p[p.index("script") + 1]) if "script" in p else 0
                reading = None if p[2] == "end" else (float(p[2]), float(p[3]))
                events.append((float(p[0]), "apple", (script, reading)))
            elif p[1] == "island":
                kv = dict(zip(p[6::2], p[7::2]))
                if "gap" in kv:
                    events.append((float(p[0]), "island", (kv.get("visible") == "1", float(kv["gap"]),
                                                            kv.get("floating") == "1", float(kv.get("top", "0")),
                                                            float(kv.get("band", "0")), float(p[5]))))
    events.sort(key=lambda e: e[0])
    apple, island, since, found, current = None, None, None, [], -1

    def violation():
        if not apple or not island or not island[0]:
            return None
        width, bottom = apple
        visible, gap, floating, top, band, height = island
        if floating:
            return "Notchy floats %d pt down but Apple's island reaches %d pt" % (top, bottom) if top < bottom - 2 else None
        if width > gap + 4:
            return "Apple's island is %d pt wide but Notchy leaves it %d pt" % (width, gap)
        # Not floating, with something below its band (open, or a taller activity): Apple's island must end in the band.
        if band and height > band + 2 and bottom > band + 2:
            return "Apple's island reaches %d pt but Notchy's band ends at %d pt, over what's below it" % (bottom, band)
        return None

    # The log's last line ends any episode still open: only what was observed counts.
    last = events[-1][0] if events else 0.0
    for t, kind, value in events + [(last, "end", None)]:
        if since is not None:
            start, detail = since
            if t - start > grace:
                found.append(("UNDER", start, "%s for at least %.2f s" % (detail, t - start)))
                since = (float("inf"), detail)  # one finding per episode
        if kind == "apple":
            script, reading = value
            if script > current:
                current = script
            if script == current:
                apple = reading
        elif kind == "island":
            island = value
        v = violation()
        if v is None:
            since = None
        elif since is None:
            since = (t, v)
    return [f for f in found if f[1] != float("inf")]


def report(flags, rows, video, out, offset, states, t0, crop, size, verbose):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "flags.csv"), "w") as f:
        f.write("check,frame,time,detail\n")
        for kind, n, t, detail in flags:
            f.write('%s,%d,%.3f,"%s"\n' % (kind, n, t - t0, detail))
    # Group consecutive frames of the same check into one finding.
    groups = []
    for kind, n, t, detail in flags:
        if groups and groups[-1][0] == kind and n - groups[-1][2] <= 2:
            groups[-1][2] = n
        else:
            groups.append([kind, n, n, t, detail])
    def state_at(t):
        name = "start"
        for st, s in states:
            if st <= t:
                name = s
        return name
    sheet = os.path.join(out, "contact-sheet.png")
    picks = [g[1] + (g[2] - g[1]) // 2 for g in groups][:16]
    if not picks:
        picks = [int(i * (len(rows) - 1) / 15) for i in range(16)]
    vf = ([("crop=%s" % crop)] if crop else []) + [
        "fps=%d" % FPS, "select='%s'" % "+".join("eq(n\\,%d)" % p for p in picks),
        "scale=%d:-1" % min(420, size[0]), "tile=4x4:padding=4:color=white"]
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", video, "-vf", ",".join(vf), "-frames:v", "1", "-fps_mode", "vfr", sheet],
                   check=False)
    lines = ["frames: %d at %d fps, recording lined up %+.2f s with the log" % (len(rows), FPS, offset)]
    for kind, a, b, t, detail in groups:
        lines.append("  %-5s frames %d-%d (t=%.2f s, during %s): %s" % (kind, a, b, t - t0, state_at(t), detail))
    verdict = "FAIL" if groups else "PASS"
    lines.append("%s: %d finding(s). Contact sheet: %s" % (verdict, len(groups), sheet))
    text = "\n".join(lines)
    with open(os.path.join(out, "report.txt"), "w") as f:
        f.write(text + "\n")
    if verbose:
        print(text)
    return verdict, groups


# ---------------------------------------------------------------- self-test

def synthesize(log, region, path, jerk=False, snap=False, pill=True):
    """A recording of the island exactly as the log says it moves (gray backdrop, black island drawn with its logged
    outline, Apple's pill), optionally with the AI-tab drop (jerk: 30 pt lower for 6 frames each time the open island
    grows) or with eased changes snapping straight to their end in one frame (snap)."""
    screen, main, islands, _, _ = parse_log(log)
    rx, ry, rw, rh = region
    sx, sy, sw, sh = screen
    origin = (rx - (sx - main[0]), ry - ((main[1] + main[3]) - (sy + sh)))
    exp = Expected(islands, screen, origin)
    t0 = islands[0].t
    end = islands[-1].t + 1.5
    grows = [i.t for p, i in zip(islands, islands[1:]) if i.expanded and p.expanded and i.h > p.h + 10]
    proc = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "gray", "-s", "%dx%d" % (rw, rh),
                             "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "12", path],
                            stdin=subprocess.PIPE)
    n = 0
    while t0 + n / FPS < end:
        t = t0 + n / FPS
        frame = bytearray(b"\x80" * (rw * rh))
        got = exp.animated(t)
        if got and got[1].visible:
            (left, top, iw, ih, drawn), cur, _, _ = got
            if snap and cur.ease is not None:
                left, top, iw, ih, drawn = exp.to_capture(cur)
            drop = 30 if jerk and any(0 <= t - g < 6 / FPS for g in grows) else 0
            y0 = int(max(top + max(drawn, 0), 0))
            y1 = int(top + ih)
            for y in range(max(0, y0), min(rh, y1)):
                inset = 0.0
                if cur.rtop is not None and cur.rbottom is not None:
                    inset = row_inset(iw, ih, cur.rtop, cur.rbottom, y + 0.5 - top)
                x0, x1 = int(round(left + inset)), int(round(left + iw - inset))
                yy = y + drop
                if x1 > x0 and 0 <= yy < rh:
                    frame[yy * rw + max(0, x0):yy * rw + min(rw, x1)] = b"\x00" * (min(rw, x1) - max(0, x0))
        if pill:
            cx = rw // 2  # Apple's pill, always there
            for y in range(9, 40):
                frame[y * rw + cx - 100:y * rw + cx + 100] = b"\x05" * 200
        proc.stdin.write(bytes(frame))
        n += 1
    proc.stdin.close()
    proc.wait()
    return t0


def notch_journey_log(path):
    """A motion log like a Mac with a notch (no Dynamic Island) writes: the island opens on Home, switches to the AI
    tab (90 pt taller) and back, to Calendar (28 pt taller) and back, each switch easing over 0.15 s as a click does,
    then closes. Sizes and radii are Notchy's (668 x 202 open with 14 pt shoulders and 26 pt corners)."""
    sw, sh = 1512.0, 982.0
    def island(t, w, h, expanded, tab, rtop, rbottom, ease=None):
        line = "%.4f island %.1f %.1f %.1f %.1f visible 1 expanded %d top 0.0 tab %s look black rtop %g rbottom %g" % (
            t, sw / 2 - w / 2, sh - h, w, h, expanded, tab, rtop, rbottom)
        return line + (" ease %.3f" % ease if ease else "")
    t0 = 1000.0
    lines = ["%.4f screen 0.0 0.0 %.1f %.1f scale 2.0 main 0.0 0.0 %.1f %.1f" % (t0, sw, sh, sw, sh),
             "%.4f state idle" % t0,
             island(t0, 352, 32, 0, "home", 6, 10)]
    t = t0 + 1
    lines += ["%.4f state home" % t, island(t, 668, 202, 1, "home", 14, 26)]
    for tab, h in (("claude", 292), ("home", 202), ("claude", 292), ("home", 202), ("calendar", 230), ("home", 202)):
        t += 1.6
        lines += ["%.4f state tab-%s" % (t, tab), island(t, 668, h, 1, tab, 14, 26, ease=0.15)]
    t += 1.6
    lines += ["%.4f state idle" % t, island(t, 352, 32, 0, "home", 6, 10)]
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")
    return (1512 // 2 - 420, 0, 840, 560)


def run_case(out, name, label, log, region, **kw):
    d = os.path.join(out, name)
    os.makedirs(d, exist_ok=True)
    video = os.path.join(d, name + ".mp4")
    t0 = synthesize(log, region, video, **kw)
    with open(os.path.join(d, "capture-start"), "w") as f:
        f.write("%.4f" % t0)
    print("self-test, %s:" % label)
    return analyze(video, log, region, d, offset=0.0)


def self_test(log, region, out):
    os.makedirs(out, exist_ok=True)
    ok = True
    # Built in: a notch-shaped island switching tabs the way a click does passes; snapping 90 pt in one frame fails.
    notch_log = os.path.join(out, "synthetic-notch.log")
    notch_region = notch_journey_log(notch_log)
    verdict, _ = run_case(out, "synthetic-notch-tabs", "notch-shaped island switching tabs (eased 0.15 s)",
                          notch_log, notch_region, pill=False)
    ok &= verdict == "PASS"
    _, groups = run_case(out, "synthetic-notch-snap", "the same island snapping to each tab in one frame",
                         notch_log, notch_region, snap=True, pill=False)
    caught = any(g[0] == "JUMP" and int(g[4].split(" moved ")[1].split()[0]) >= 80 for g in groups)
    print("  -> the 90 pt snap was %s" % ("caught" if caught else "MISSED"))
    ok &= caught
    # UNDER (from the log alone): Notchy making room for Apple's charging pill within the grace passes; keeping its
    # old gap while the pill is wider fails, and so does floating above the bottom of Apple's volume HUD.
    def under_case(name, lines, want):
        path = os.path.join(out, "synthetic-%s.log" % name)
        with open(path, "w") as f:
            f.write("\n".join(lines) + "\n")
        got = bool(under_apple(path))
        print("  under-apple %-32s %s" % (name, "ok" if got == want else "WRONG (found=%s)" % got))
        return got == want
    isl = lambda t, gap, floating=0, top=0, visible=1, height=40, band=38: (
        "%.2f island 0 0 300 %d visible %d expanded 0 top %d tab home look black rtop 6 rbottom 14 gap %d floating %d band %d"
        % (t, height, visible, top, gap, floating, band))
    ok &= under_case("makes-room", [isl(0, 210), "0.10 apple 200 32", "1.00 apple 310 32", isl(1.2, 320),
                                    "3.00 apple 200 32", isl(3.1, 210)], False)
    ok &= under_case("keeps-old-gap", [isl(0, 210), "0.10 apple 200 32", "1.00 apple 310 32",
                                       "3.00 apple 200 32"], True)
    ok &= under_case("hidden-is-fine", [isl(0, 210, visible=0), "1.00 apple 310 32", "3.00 apple 200 32"], False)
    ok &= under_case("floats-too-high", [isl(0, 210), "1.00 apple 350 78", isl(1.1, 210, floating=1, top=40),
                                         "3.00 apple 200 32"], True)
    ok &= under_case("floats-below", [isl(0, 210), "1.00 apple 350 78", isl(1.1, 210, floating=1, top=84),
                                      "3.00 apple 200 32", isl(3.1, 210)], False)
    ok &= under_case("open-panel-not-floating", [isl(0, 400, height=300), "1.00 apple 350 78", "3.00 apple 200 32"], True)
    ok &= under_case("closed-band-grows", [isl(0, 400), "1.00 apple 350 78", isl(1.1, 400, height=80, band=80),
                                           "3.00 apple 200 32"], False)
    # A reading left over from the script (the shrink sampled halfway) is cleared by its end line.
    # Two charger scripts a second apart: the first one's shrink (logged ahead) mustn't hide the second one's overlap.
    first = ["%.3f apple %d 32 script 1" % (t / 60, w) for t, w in
             [(0, 200), (15, 310), (105, 310), (110, 290), (115, 260), (120, 230), (125, 210), (130, 200)]]
    ok &= under_case("superseded-script", [isl(0, 320)] + first + ["1.000 apple 310 32 script 2", isl(1.70, 210),
                                                                    isl(2.20, 320), "3.000 apple end script 1",
                                                                    "4.000 apple end script 2"], True)
    # An overlap that the log ends 0.1 s into isn't a finding (nothing longer than the grace was observed).
    ok &= under_case("short-at-the-end", [isl(0, 210), "1.00 apple 310 32 script 1", isl(1.1, 210)], False)
    ok &= under_case("ends-cleanly", [isl(0, 210), "0.10 apple 200 32", "1.00 apple 260 32", "1.05 apple end",
                                      isl(5, 210)], False)
    # With a real motion log: the journey as logged passes, and the AI-tab drop is caught.
    if log:
        for jerk in (False, True):
            name = "synthetic-%s" % ("jerk" if jerk else "clean")
            verdict, groups = run_case(out, name, "%s recording" % ("with the AI-tab drop injected" if jerk else "clean"),
                                       log, region, jerk=jerk)
            if jerk:
                caught = any(g[0] == "TOP" for g in groups)
                print("  -> the injected drop was %s" % ("caught" if caught else "MISSED"))
                ok &= caught
            else:
                ok &= verdict == "PASS"
    print("SELF-TEST %s" % ("PASS" if ok else "FAIL"))
    return ok


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--log", help="the motion log (required, except for --self-test, which then runs only its built-in cases)")
    ap.add_argument("--region", help="x,y,w,h of the recording, global points from the main screen's top-left")
    ap.add_argument("--out", required=True)
    ap.add_argument("--video")
    ap.add_argument("--crop", help="ffmpeg crop to apply first (a full-screen recording: w:h:x:y in pixels)")
    ap.add_argument("--self-test", action="store_true")
    a = ap.parse_args()
    if (a.log or not a.self_test) and not (a.log and a.region):
        ap.error("--log and --region are needed (only --self-test can run without them)")
    region = tuple(int(float(v)) for v in a.region.split(",")) if a.region else None
    if a.self_test:
        sys.exit(0 if self_test(a.log, region, a.out) else 1)
    verdict, _ = analyze(a.video, a.log, region, a.out, crop=a.crop)
    sys.exit(0 if verdict == "PASS" else 1)


if __name__ == "__main__":
    main()
