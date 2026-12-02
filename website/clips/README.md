# Website clips (HyperFrames)

Short looping videos of the real app for the website, made with [HyperFrames](https://hyperframes.heygen.com)
(HTML rendered to MP4). Each clip animates between real Notchy frames rendered by the app's demo mode, with a
cursor on top, over the same wallpaper as the screenshots. No personal data: demo mode uses sample data.

| Clip | Shows |
| --- | --- |
| `open.html` | Hovering the notch: the music live activity grows into the Home tab |
| `ai.html` | The AI working in the notch, the "answer ready" pop-up, and the answer |
| `agents.html` | An agent asking for approval, approved from the notch |

Make them all (builds the app, renders frames, renders MP4s and posters into `website/public/clips/`):

```bash
./website/scripts/make-clips.sh
```

Needs Node 22.19+ and FFmpeg (`brew install ffmpeg`). Preview a clip while editing:
`cd website/clips && npx hyperframes@0.10.10 preview`. Telemetry is turned off by the script
(`HYPERFRAMES_NO_TELEMETRY=1`).
