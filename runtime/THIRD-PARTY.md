# Bundled playback components

- **BitPlay**: https://github.com/aculix/bitplay — MIT. The matching modified source, go.mod, go.sum and license are included in bitplay-source. Upstream revision is recorded in sources.json. Local changes: loopback-only control server, BITPLAY_PORT, cancellation while loading metadata, and base64 torrent-file metadata input. The web UI is not used.
- **mpv**: https://github.com/mpv-player/mpv — GPL-2.0-or-later by default; see the bundled copyright and license files. Windows binary from https://github.com/shinchiro/mpv-winbuild-cmake/releases, linked by https://mpv.io/installation/. Build scripts and dependency source definitions are available at that repository; the release URL and digest are recorded in sources.json. mpv includes FFmpeg and libass functionality. This binary runs as a separate local process controlled through its JSON IPC interface.
- **Go** is a build dependency only, not shipped in the runnable package. Source: https://go.dev/.

The runtime binaries are not modified by MediaHAHA. BitPlay is compiled from the included modified source. Provider endpoints are independent services, and are not part of either playback engine.

- **yt-dlp 2026.10.21**: https://github.com/yt-dlp/yt-dlp — bundled official Windows executable verified against upstream SHA2-256SUMS (33121d192d706e62f684a06f80918e3f3a8ba52ac3a65213b6951c39c7d9f555). See yt-dlp-LICENSE. Resolves public YouTube video/audio streams; no videos are downloaded for library storage.
- **Node.js 22.20.0**: https://nodejs.org/ — bundled runtime for yt-dlp's YouTube extraction scripts. See node-LICENSE for its MIT license and dependency notices.
