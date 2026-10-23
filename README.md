# MediaHAHA

A Windows desktop media app built with Electron, JavaScript, mpv and BitPlay. This repository contains the desktop source and an independent native iPhone/iPad app under [`mobile/`](mobile/README.md). The iPad-first mobile milestone supports on-device torrent playback, tested MKV playback and catalog/provider integration without a PC or paid debrid subscription. It does not yet have full desktop feature parity.

**Continuing on the Mac? Read [MAC_HANDOFF.md](MAC_HANDOFF.md)** for the project history, implemented features, user preferences, validation, known limitations and next steps for the independent iPhone/iPad app.

## Features

- Movies and TV discovery, watchlists and locally saved viewing progress.
- Provider-scoped anime browsing with Torrentio/Pipe selection and separate Sub/Dub release filtering. Availability checks use the first regular episode; later episodes may differ.
- YouTube search and direct video-link lookup, with video/audio played inside mpv through yt-dlp. Creator sponsorships inside videos are not removed.
- Embedded playback, fullscreen, audio/subtitle selection, seeking and volume boost up to 300%.
- MKV and other local media, direct streams and torrent playback.
- Explicit Play before playback, automatic source retry, and a ten-second next-episode countdown with Play now and Cancel autoplay.

## Development

Requires Node.js and npm. The native playback integration currently requires Windows.

```powershell
npm ci
npm start
```

The UI and browser fallback can run without the optional native runtime. Native playback requires these files, which are intentionally excluded from Git:

```text
runtime/
  mpv/mpv.exe
  bitplay.exe
  video-host.exe
  yt-dlp.exe
  node.exe
```

`runtime/embedded-controls.lua`, the third-party notices, provenance metadata, and the modified BitPlay source are tracked. `runtime/node.exe` is the Node.js runtime used by yt-dlp's YouTube extractor.

### Preparing the Windows runtime

1. Obtain mpv from the upstream Windows builds linked at https://mpv.io/installation/. Recorded build provenance is in `runtime/sources.json`. `node scripts/download-runtime.cjs` downloads mpv and Go archives into `tools/`; extract them before building. That script refreshes the provenance file.
2. Install Go, or extract the downloaded Go distribution into `tools/go`. Build the native surface with `node scripts/build-video-host.cjs`.
3. Build the included modified BitPlay source:

   ```powershell
   Push-Location runtime/bitplay-source
   $env:CGO_ENABLED = '0'
   go build -trimpath -ldflags '-s -w' -o ../bitplay.exe
   Pop-Location
   ```

4. Obtain the official Windows `yt-dlp.exe` from https://github.com/yt-dlp/yt-dlp/releases and verify it against the release checksums. Place it in `runtime/` and copy a compatible Node.js executable to `runtime/node.exe`. The tested versions and licenses are recorded in `runtime/THIRD-PARTY.md`.
5. Package with `npm run package`. The output is `release/MediaHAHA-win32-x64/MediaHAHA.exe`; keep the whole output folder together. `scripts/launcher.go` is the source for the optional root-folder launcher.

## Checks

```powershell
npm test
node --test tests/discovery.test.cjs
node tests/discovery.cjs
node tests/redesign.cjs
```

Desktop tests require Windows/Electron; native tests also need the runtime above. Existing playback tests use `artifacts/flower.mp4`; `tests/ui.cjs` obtains the sample. Generated profiles, media and screenshots stay under ignored `artifacts/`.

`tests/anime-live.cjs` and `tests/youtube-live.cjs` exercise external services and require network access. `tests/youtube-live.cjs --packaged` checks the built app. The YouTube test uses Blender's public Spring open movie. `tests/player-controls.lua` checks native overlay control hit targets using mpv with a stubbed player API.

## Data and security

Personal watchlists, history, local file paths and configured addon URLs are stored in Electron's user-data folder (normally `%APPDATA%/mediahaha/library.json`), not in this repository. Addon URLs may contain credentials; do not commit user profiles or cookies.

BitPlay listens on loopback with a new authentication secret per session. Torrent playback uses peers and temporary disk space; closing playback stops its session. Provider metadata and availability can be incorrect or change. YouTube extraction also needs maintenance as the service changes. Use sources you are entitled to access.

## iPhone / iPad direction

The intended mobile app must work independently of a PC. The desktop EXE, Electron integration, Go child-window host and Windows helper binaries cannot run on iOS. The separate SwiftUI app now embeds a native torrent engine and MobileVLCKit player. The Windows YouTube runtime still needs an independent replacement. The provider adapters, UI design and behavioral tests here are useful reference material. The initial SwiftUI/AVPlayer project now builds for Simulator; see [mobile setup, validation and limits](mobile/README.md). Personal-device signing remains unconfigured.

## Third-party components

See `runtime/THIRD-PARTY.md` and the bundled license files. Electron, hls.js, mpv, BitPlay, Node.js and yt-dlp retain their respective licenses. Catalogs and providers are independent services.

## Offline downloads


Choose source on a movie, then Download beside the desired source. Direct HTTP video files and torrents identifying one video are supported. Choose a new destination filename. Downloads shows byte progress, cancellation and errors; completed files are added to Local library. Downloads queue automatically, with two jobs running at once and independent torrent engines. Episode rows expose Download without autoplay; choose Download season or Download all episodes to resolve sources using the current anime provider/Sub-Dub selection, review unavailable episodes, then select one folder. Completed sources are highlighted using saved source identity; older records without that identity cannot be matched. Existing completed files and active duplicates are skipped. Keep the app open until completion. Interrupted downloads must be started again; resume across restarts and HLS/DASH playlist downloads are not implemented. Multi-video torrents need a source with a specific file index or filename. Temporary partial files are removed after cancellation/failure; files are never overwritten.

Checks: `node --test tests/downloads.test.cjs`.
