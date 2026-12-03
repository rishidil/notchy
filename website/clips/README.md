# Website clips (HyperFrames)

Every feature on the landing page has a short looping clip of the real app, made with
[HyperFrames](https://hyperframes.heygen.com) (HTML rendered to MP4). The frames come from Notchy's demo mode (sample
data, nothing personal), rendered at 7x on a transparent background and kept lossless; each clip adds the wallpaper, a cursor
and a camera that zooms in on what's being used.

Each clip is rendered at 2560 × 1152 to a near-lossless master, then encoded three ways into `website/public/clips/`:
`<id>-hd.av1.mp4` (AV1) and `<id>-hd.mp4` (H.264) for Retina screens, and `<id>.mp4` (1280 px H.264) for phones and
standard screens, plus a poster at each size (`<id>-hd.webp`, `<id>.webp`). The page lets the browser pick one.

- `stories.mjs`: what each clip shows (frames, cursor path, clicks, zoom). **Edit this.**
- `build.mjs`: turns each story into a composition (`<id>.html`, generated and not committed).
- `shared.css`: wallpaper, menu bar, cursor and keycap styles.
- `frames/`: demo frames (generated and not committed).

Make them all, or just some (builds the app, renders frames, writes compositions, renders MP4s and posters into
`website/public/clips/`):

```bash
./website/scripts/make-clips.sh            # every clip
./website/scripts/make-clips.sh home drop  # just these
```

Needs Node 22.19+, FFmpeg with libsvtav1 and cwebp (`brew install ffmpeg webp`). About 2 minutes per clip. Telemetry is turned off by the script
(`HYPERFRAMES_NO_TELEMETRY=1`). After rendering, check each clip frame by frame: every click must land on the real
control and no text may be cut off. See `../WEBSITE.md` for when to add or change a clip.
