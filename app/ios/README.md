# iPhone app · iPhone 端

SwiftUI, iOS 17+. The Xcode project is generated from `project.yml` by [XcodeGen](https://github.com/yonaskolb/XcodeGen); your personal settings live in `Config.xcconfig` (git-ignored).

```sh
./configure.sh               # Team ID, bundle ID, optional server address → Config.xcconfig; generates and opens the project
./configure.sh --no-health   # same, without HealthKit (if your Apple ID can't sign it)
```

Then pick your iPhone in Xcode and press ▶. Pair with the server by scanning the QR code from `server/yuyin_server.py pair` (the app registers the `yuyin://` link).

**Language:** follows the iPhone (English / 简体中文). **Demo:** long-press the title on the Today tab for 1 s, or launch with `-demo`.

## Tabs

- **Device** — 3D pendant, battery, today's pulse curve / 14-day focus windows, mark-this-moment, device center (pause, sync, watch, route).
- **Today** — narrative timeline with lenses (key / stress / sparks / all), X-Ray toggle for coverage and evidence, honest gaps you can fill in, transcript with "+ spark".
- **Summary** — up to 3 insights, sparks (48 h unless saved), Ask AI.
- **Settings** — pipeline monitor and rescue pool, AI & focus rules, data sources, voice, engine, server addresses, cellular upload, retention, pendant finish.

## Files

| File | Role |
|---|---|
| `Pendant.swift` | Bluetooth: scan, bond, subscribe to audio, battery, diagnostics |
| `ChunkStore.swift` | Opus frames → 10 s files on disk → upload queue (deleted only after the server says 200) |
| `Net.swift` | server address list (tries LAN / internet), pairing, Keychain token |
| `Context.swift` | location, motion, HealthKit, calendar, phone events → small upload queues |
| `ThemeV5.swift` | colors, card style, v5 API models |
| `HomeView`, `PulseStackCard` · `RecordView`, `TodayView` · `SummaryV5`, `AskAISheet` · `SettingsView`, `ObservabilitySheet` | the four tabs |
| `DemoV5.swift`, `Demo.swift`, `demo-day.json` | made-up demo day (all names and places are fictional) |
| `pendant.html`, `pendant3d.js` | the WebGL 3D pendant on the Device tab |

Background: the app keeps running via Bluetooth background mode while the pendant is connected; audio is buffered on the phone until the server is reachable.
