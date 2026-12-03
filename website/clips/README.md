# Website clips (HyperFrames)

Every feature on the landing page has a short looping clip of the real app, made with
[HyperFrames](https://hyperframes.heygen.com) (HTML rendered to MP4). The frames come from Notchy's demo mode (sample
data, nothing personal), rendered at 3x on a transparent background; each clip adds the wallpaper, a cursor and a
camera that zooms in on what's being used.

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

Needs Node 22.19+, FFmpeg and cwebp (`brew install ffmpeg webp`). Telemetry is turned off by the script
(`HYPERFRAMES_NO_TELEMETRY=1`). After rendering, check each clip frame by frame: every click must land on the real
control and no text may be cut off. See `../WEBSITE.md` for when to add or change a clip.
