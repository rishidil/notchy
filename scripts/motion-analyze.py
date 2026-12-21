#!/usr/bin/env python3
"""Checks a screen recording of the island against where Notchy says the island is (scripts/motion-check.sh).

Reads the recording (any format ffmpeg reads) and the motion log Notchy writes with NOTCHY_MOTION_LOG, and flags:
  TOP    the island's top edge leaving the top of the screen (the AI tab "dropping" while the window grows)
  JUMP   the island's bottom edge jumping between two frames by more than its spring can move it
  BLANK  frames where the island should be on screen but isn't (blinks)
  RECT   a settled island that isn't where (or as big as) Notchy says it is

Standard library only (plus ffmpeg on PATH). `--self-test` builds synthetic recordings from a motion log, one clean and
one with a 30 pt drop injected, and checks that only the second fails.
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
    def __init__(self, t, x, y, w, h, visible, expanded, top):
        self.t, self.x, self.y, self.w, self.h = t, x, y, w, h
        self.visible, self.expanded, self.top = visible, expanded, top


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
                islands.append(Island(t, x, y, w, h, kv.get("visible") == "1", kv.get("expanded") == "1",
                                      float(kv.get("top", "0"))))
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


class Expected:
    """Where the island is, frame by frame, in capture coordinates (points, y down): every value Notchy logs runs on the
    island's spring and is retargeted mid-flight keeping its velocity, as SwiftUI does."""

    def __init__(self, islands, screen, origin):
        self.islands, self.screen, self.origin = islands, screen, origin
        # Per change: (time, targets, start displacements, start velocities) for left, top, width, height, drawn top.
        self.segments = []
        pos, vel = list(self.to_capture(islands[0])), [0.0] * 5
        last_t = islands[0].t
        targets = list(pos)
        for isl in islands:
            dt = isl.t - last_t
            for k in range(5):
                x, v = spring_step(pos[k] - targets[k], vel[k], dt) if self.segments else (0.0, 0.0)
                pos[k], vel[k] = targets[k] + x, v
            targets = list(self.to_capture(isl))
            self.segments.append((isl.t, targets, [p - t for p, t in zip(pos, targets)], list(vel)))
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
        start, targets, x0, v0 = self.segments[i]
        rect = tuple(tg + spring_step(x, v, t - start)[0] for tg, x, v in zip(targets, x0, v0))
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
                    flags.append(("JUMP", n, t, "bottom edge moved %d pt in one frame (spring allows %d)"
                                  % (abs(m_bottom - prev_bottom), allowed)))
            # RECT: settled, the island is where and as big as Notchy says.
            if settled and m_bottom is not None:
                want_bottom = top + ih
                if abs(m_bottom - want_bottom) > 4:
                    flags.append(("RECT", n, t, "bottom edge at %d pt, Notchy draws it at %d" % (m_bottom, want_bottom)))
                y = int(want_bottom) - 6
                if 0 <= y < rh:
                    run = row_run(buf, rw, y, cx)
                    if run and abs((run[1] - run[0]) - iw) > 8 and run[1] - run[0] < rw - 2:
                        flags.append(("RECT", n, t, "%d pt wide, Notchy draws %d" % (run[1] - run[0], iw)))
            prev_bottom = m_bottom
        else:
            prev_bottom = None

    return report(flags, rows, video, out, offset, states, t0, crop, (rw, rh), verbose)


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

def synthesize(log, region, path, jerk=False):
    """A recording of the island exactly as the log says it moves (gray backdrop, black island, Apple's pill),
    optionally with the AI-tab drop: 30 pt lower for 6 frames each time the open island grows."""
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
            drop = 30 if jerk and any(0 <= t - g < 6 / FPS for g in grows) else 0
            y0 = int(max(top + max(drawn, 0), 0)) + drop
            y1 = int(top + ih) + drop
            x0, x1 = int(left), int(left + iw)
            for y in range(max(0, y0), min(rh, y1)):
                frame[y * rw + max(0, x0):y * rw + min(rw, x1)] = b"\x00" * (min(rw, x1) - max(0, x0))
        cx = rw // 2  # Apple's pill, always there
        for y in range(9, 40):
            frame[y * rw + cx - 100:y * rw + cx + 100] = b"\x05" * 200
        proc.stdin.write(bytes(frame))
        n += 1
    proc.stdin.close()
    proc.wait()
    return t0


def self_test(log, region, out):
    os.makedirs(out, exist_ok=True)
    ok = True
    for jerk in (False, True):
        name = "synthetic-%s" % ("jerk" if jerk else "clean")
        d = os.path.join(out, name)
        os.makedirs(d, exist_ok=True)
        video = os.path.join(d, name + ".mp4")
        t0 = synthesize(log, region, video, jerk)
        with open(os.path.join(d, "capture-start"), "w") as f:
            f.write("%.4f" % t0)
        print("self-test, %s recording:" % ("with the AI-tab drop injected" if jerk else "clean"))
        verdict, groups = analyze(video, log, region, d, offset=0.0)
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
    ap.add_argument("--log", required=True)
    ap.add_argument("--region", required=True, help="x,y,w,h of the recording, global points from the main screen's top-left")
    ap.add_argument("--out", required=True)
    ap.add_argument("--video")
    ap.add_argument("--crop", help="ffmpeg crop to apply first (a full-screen recording: w:h:x:y in pixels)")
    ap.add_argument("--self-test", action="store_true")
    a = ap.parse_args()
    region = tuple(int(float(v)) for v in a.region.split(","))
    if a.self_test:
        sys.exit(0 if self_test(a.log, region, a.out) else 1)
    verdict, _ = analyze(a.video, a.log, region, a.out, crop=a.crop)
    sys.exit(0 if verdict == "PASS" else 1)


if __name__ == "__main__":
    main()
