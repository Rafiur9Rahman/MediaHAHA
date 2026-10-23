# MediaHAHA — handover for continuing on the Mac

Updated: 22 October 2026.

## Start here

This is the handover from the Windows development chat. The user now has a MacBook Air M4 with the latest macOS and reports installing the development tools discussed (Xcode and Codex). Verify the installed tools and versions on the Mac before building.

Private repository: https://github.com/Rafiur9Rahman/MediaHAHA

The next objective is an **independent iPhone/iPad app**. It must work without the Windows PC running. The existing app is a working Windows desktop implementation, not an iOS project. No iOS source, Xcode project, signing configuration, simulator build or device build has been created yet.

Open a local clone of this repository as a project in Codex on the Mac. Ask Codex to read this file and README.md first. Continue in that checkout; do not assume access to the previous chat or Windows files.

Suggested first message:

> Read MAC_HANDOFF.md and README.md. Continue MediaHAHA as an independent iPhone/iPad app on this Mac. Inspect the existing implementation, then begin the iOS project, preserving the explicit-Play behavior, anime Sub/Dub distinction and design direction. Establish simulator playback first and identify which provider features need native replacements. Keep the Windows app working. Music was deliberately removed; do not add it back.

## What the user wants

- One app for movies, television, anime and a YouTube tab.
- Free sources; the user has no Real-Debrid, TorBox or similar subscription.
- Clicking a title opens details, not playback. Playback starts only after pressing Play.
- After Play, try the first recommended source; if it fails or keeps buffering, automatically move to the next source. Avoid endless retries.
- A polished dark cinema interface with lime accents, consistent browsing/details/episode/player styling, inspired by Infuse.
- Reliable embedded playback: fullscreen, click to pause, visible loading feedback, and a clear way back to browsing. Clicking outside the details popup dismisses it.
- Anime browsing scoped to a source selected at the top right, with distinct Sub/Dub choices; episode lists should be directly accessible.
- Next-episode countdown with Play now and Cancel autoplay.
- Sound boost up to 300% on desktop. Assess feasibility and clipping protection separately for iOS.
- Optional movie downloads and offline playback.
- **No music feature.** A local music player was briefly implemented, then fully removed at the user's request. Do not implement the later suggested music services or other unapproved feature ideas.

## Implemented Windows features

- Electron app with Cinemeta movie/TV browsing, details, recommendations, episode lists, watchlists and local viewing progress.
- Provider-based streams including Torrentio/Pipe; anime catalog lookup and source-specific release checks with Sub/Dub filtering. Availability is checked against an initial episode and may differ for later episodes.
- Embedded mpv playback using a Windows child-window host; local MKV and other media, direct URLs and BitPlay torrent playback.
- Custom Lua player controls, buffering/loading UI, fullscreen/F11 synchronization, play/pause, seeking, audio/subtitle selection and volume up to 300%.
- Source fallback after explicit Play: startup/stall timers, one pass over candidates, cancellation when leaving playback. User pause and torrent-file selection should not trigger fallback.
- Ten-second next-episode countdown with immediate play or cancellation.
- YouTube search/direct links resolved by yt-dlp and a bundled Node runtime, played by mpv. Video and audio can be separate streams. This does not remove creator sponsorships and is dependent on upstream extractor compatibility.
- Downloads next to sources; progress, cancellation, errors and completed-file reveal. Completed files enter Local library.
- Download support: direct HTTP video files and torrents identifying a specific video. Maximum two concurrent jobs, independent torrent engines, no overwriting existing files, cleanup of partial files after cancellation/failure.
- Download limitations: app must remain open; no resume across restarts; no HLS/DASH playlist downloads; multi-video torrents require a source identifying the file. A live external torrent download has not been comprehensively validated in the new download feature.
- Music UI, playback, handlers, styling and tests have been removed. A startup migration deletes old music-library metadata only, never original audio files.

## Code map

| Location | Purpose |
|---|---|
| `src/main.cjs` / `src/preload.cjs` | Electron lifecycle, IPC validation, app state, file access and playback coordination |
| `src/renderer.js` | Browsing, title details, episodes, source selection, playback/retry behavior |
| `src/discovery.js` | Anime/YouTube views and next-episode behavior |
| `src/index.html`, `src/styles.css`, `src/cinema.css` | Desktop layout and visual design |
| `src/core.cjs`, `src/providers.json` | Catalog/addon helpers and provider definitions |
| `src/anime.cjs` | Anime catalog and selected-provider Sub/Dub filtering |
| `src/youtube.cjs` | YouTube search and yt-dlp resolution |
| `src/native.cjs`, `src/video-host.cjs` | mpv/BitPlay lifecycle, native IPC and Windows embedding |
| `runtime/embedded-controls.lua` | Custom player overlay and mouse/keyboard actions |
| `src/library.js`, `src/library-main.cjs`, `src/downloads.cjs` | Downloads UI, jobs and streaming file transfer; no music remains |
| `runtime/bitplay-source/` | Modified Go BitPlay source and module files |
| `scripts/` | Windows helper builds, runtime download and packaging |
| `tests/` | Unit, Electron UI, native playback and live-service checks |

## Tests and evidence

Latest removal build passed six core/download tests and a packaged UI check confirming no Music tab/player, removal of old music metadata and working Downloads navigation.

Earlier desktop validation covered explicit Play, source retry, actual mouse pause/fullscreen/Back actions, sound boost presets, anime source/Dub routing, countdown cancellation and auto-next, and playback cancellation. Packaged YouTube playback was verified using Blender's Spring open movie, including separate video/audio tracks. These are historical checks, not a guarantee that external providers still work today.

Useful checks:

```sh
npm ci
npm test
node --test tests/discovery.test.cjs tests/downloads.test.cjs
```

Native/UI tests may require Windows and its optional binaries. Read each test's prerequisites. `npm run package` currently produces **Windows x64 only**; it does not build a Mac or iOS app.

## Mobile implementation direction

SwiftUI with a native player is the proposed direction, not an existing implementation or an irreversible technology choice. Evaluate AVPlayer for supported HTTP/HLS streams and a maintained iOS media engine such as VLCKit for broader container/codec support. Verify current compatibility, licensing and integration instructions before choosing dependencies.

Reuse domain behavior and provider knowledge, rather than expecting Electron or Windows executables to run on iOS. Specifically:

1. Create an iOS/iPadOS project with adaptive browsing, title/episode sheets and explicit Play.
2. Establish playback with a known accessible sample, loading/error states, pause/seek/fullscreen, return navigation and saved progress. Test on simulator and then the user's device.
3. Port catalog/provider adapters and anime source/Sub/Dub handling. Validate actual responses; never substitute fake working playback.
4. Assess broad-codec and torrent support as separate native work. The Go HWND host, mpv.exe and BitPlay.exe cannot be reused as executables on iOS. Do not silently turn the app into a PC-dependent client.
5. Replace the Windows yt-dlp/Node process approach with an iOS-compatible design; this remains unresolved. Do not promise feature parity before validating it.
6. Implement downloads within the iOS sandbox and document foreground/background limitations. Desktop download code is a behavioral reference, not an iOS background-download implementation.

The user's initial distribution route is personal device installation through Xcode. They discussed free signing (seven days) and paid membership (approximately £79/year), but **have not confirmed purchasing membership**. Direct Xcode installation does not need App Review. TestFlight sharing was discussed, not authorized for deployment; it needs paid membership and external beta review. Verify current Apple requirements if advising or configuring distribution.

## Repository and private data

- Repo is private and uses branch `main`.
- Windows implementation commits: `2b43423` initial upload, `b6b50a7` music/downloads, `8b65237` music removal. This handover follows those commits.
- Generated EXEs, DLLs, runtime binaries, downloads, screenshots, test profiles and `node_modules` are excluded. Follow README.md to rebuild Windows helpers if needed.
- User watchlists/history/configured addon URLs and local paths are stored locally in Electron user data, normally `%APPDATA%/mediahaha/library.json`, and were not uploaded.
- Preserve private-repository visibility. Do not commit credentials, cookies, account tokens or personal media.
- The Windows root launcher is `D:\Programs\MediaHAHA\MediaHAHA.exe`, pointing at the packaged release folder. Neither that path nor its generated files will exist on the Mac clone.
- Third-party components retain their own licenses; see runtime/THIRD-PARTY.md.

## Immediate next step on the Mac

Check Xcode/toolchain availability, inspect the repository, and establish the first iOS simulator build in a separate mobile directory while retaining the desktop code. The first milestone should demonstrate browsing/detail navigation and real sample playback, with unresolved provider/torrent/YouTube work explicitly tracked.

Desktop player fix after handover: disabled mpv window-dragging and input-builtin-dragging in embedded mode. Real mouse drags previously displaced/clipped the child video window. tests/embedded-drag.cjs (optionally --packaged) with tests/drag-check.ps1 verifies stable child bounds in windowed/fullscreen modes and returning to browsing. Passed against the rebuilt Windows package.

Further input recovery fix: the native host now restores mpv mouse input whenever its child window becomes disabled while the Electron parent remains enabled. Lua also handles mouse_move directly and rebuilds hidden hit targets before the first click. Packaged tests cover forced disabled-window recovery followed by real volume dragging; Lua checks cover hidden controls and first-click slider targeting.
## Mac continuation — 22 October 2026

The native app now exists at `mobile/MediaHAHA.xcodeproj`. Read `mobile/README.md` for current setup, tested simulator milestones and remaining platform limits. The original handover above records the earlier Windows state. The Mac continuation uses SwiftUI/AVPlayer without a PC dependency, with live catalog/anime adapters and a limited direct-file offline path. Torrent playback, broad codecs and YouTube remain unresolved; the tested free providers returned torrent-only movie sources. No physical-device signing or distribution has been performed.

On-video volume slider now uses a physical mouse bridge in the Windows video host, forwarding validated 0-300 volume values through Electron to mpv. The old Lua volume gesture path is disabled in embedded mode to avoid competing updates. Packaged regression checks confirm intermediate drag values and clicks to 75/225 percent after closing options and auto-hiding controls. This is Windows-specific; mobile should use native slider gestures.

### iPad native torrent milestone

The mobile app now compiles anacrolix/torrent as an iOS XCFramework and uses the official stable MobileVLCKit 3.7.3 dynamic framework for catalog/torrent playback. Provider hashes/file indexes are routed to a hash-verifying engine and authenticated loopback range server inside the iPad process. No PC, external server or paid debrid service is needed. Read `mobile/README.md` and run `python3 mobile/scripts/prepare-native.py` before building a fresh clone; native binaries remain ignored. Public magnet-only torrent playback, peer transfer, MKV tracks and playback lifecycle tests are part of the simulator suite. iPad testing uses iOS 27.0 because the installed 27.1 runtime supports only iPhone Duo. Device signing remains unconfigured.


## Physical iPad feedback follow-up — 23 October 2026

Free Personal Team installation and launch succeeded on the user's iPad Pro 11-inch M4, iPadOS 26.6.2. The user confirmed real video playback and requested native playback controls, readable timestamps, episode tap-to-play, PiP, offline storage and an Infuse-inspired glass design.

The follow-up replaces the boxed torrent player with a fullscreen video surface and auto-hiding Liquid Glass controls, m:ss/h:mm:ss timestamps and direct episode playback. Short app switches retain the torrent engine/cache instead of destroying the session. Save Offline requests the complete selected video, verifies completion before copying to persistent Downloads, and supports VLC offline replay including MKV. No uninterrupted background transfer or torrent PiP is claimed. Bundled VLC 3.7.3 has no exposed PiP drawable interface; upstream VLCKit 4 adds it with substantial API migration and needs independent validation. See mobile README. Personal signing team configuration stays local and must not be committed.


## Native PiP and icon — 23 October 2026

Upgraded the native player from MobileVLCKit 3.7.3 to VideoLAN’s unmodified VLCKit 4 development archive `20260929-1631`, SHA-256 pinned from official Package.swift. `mobile/dependencies.json` and preparation script now reconstruct it. The old framework remains only in ignored local Vendor storage and is no longer linked. This prerelease provides real sample-buffer PiP through VLCDrawable/VLCPictureInPictureDrawable; do not replace it with view snapshots. Background audio/PiP mode is enabled. The same session/Go torrent engine stays alive during PiP, with system play/pause/seek forwarded to the player.

VLC 4 stop is asynchronous: retain the previous drawable through stopped-state processing and drain its main-queue callbacks before releasing. Without this, upstream PiP prepare could dereference its weak drawable after short videos or source changes. Also ignore the previous clock during stopped/opening/stopping states, otherwise a failed new source appears to advance using the old video time. The complete revised suite reports 16 tests, 15 passed and one physical-only PiP test skipped, zero failures. MKV track changes, fallback, countdowns, offline saving and pause/seek remain covered.

On the user’s physical iPad M4/iPadOS 26.6.2, a public peer-fetched Big Buck Bunny stream entered system PiP, remained active and progressed during 15 seconds in the background, and continued advancing after the user returned. User-assisted Home/return test passed. The app closed when the test runner finished; logs explicitly showed BACKGROUND_VERIFIED and RETURN_VERIFIED, not a return-path crash. The user subsequently confirmed automatic entry in the normal installed app: leave a playing video without pressing PiP, wait 20 seconds, and return; the floating video and return both worked.

An opaque 1024px lime-glass M/play-mark app icon is included via Assets.xcassets. Built-in image_gen was used; prompt and asset notes are in mobile/Design/AppIcon.md. No generated frameworks, personal profiles, credentials, signing identities or media are to be committed. The Personal Team settings remain local.


## Minimise persistence and black-video reopen fix — 23 October 2026

The user clarified that top-left should minimise and keep playing while browsing, until another video starts or the user explicitly closes it. PlaybackCoordinator now retains the active request/session independently of fullscreen view lifetime. The top-left chevron minimises into a video overlay; the overlay restores, pauses or closes. Fullscreen also has a separate Close ×. Starting another playback request closes/replaces the previous session; browsing details does not. SwiftUI onDisappear no longer stops a minimised session.

**Supersedes the earlier process-lifetime decoder recommendation:** VLC 4 cached a video output associated with the previous drawable when one process-wide media player was reused across closed sessions. Reopen tests reproduced black video despite audio progress. Each session now owns its VLCMediaPlayer, which stays alive across minimise/restore. Its one PiPDrawable/UIView is reparented in wrapper containers; no media restart is needed. A closed session retires decoder ownership off the main thread. Stop waits through asynchronous stopping; serial output attachment happens after stop, immediately before media start. Old outputs are retained until main-thread callbacks drain. Surface attachment is awaited before playback starts.

Regression tests inspect the actual AVSampleBufferDisplayLayer readiness while its view is in a window, not just hasVideoOut or audio time. Three consecutive close/reopen cycles and minimise/restore include real peer bytes. The coordinator test must instantiate an isolated PlaybackCoordinator, not .shared, or the real BrowseView reacts and opens a competing player during the test. Player controls expose connected peers, peer bytes and verified bytes; zero connected peers can coexist with a buffer or web-seed transfer and is not alone a failure.

The hardware MKV regression was reproduced on physical M4 as well as Simulator: native VideoToolbox MPEG-4 decoding could stall and deallocation blocked inside libvlc_media_player_release → decoder pic_pacer. Final routing forces `codec=avcodec` plus `avcodec-hw=none` for MKV/AVI/WebM, and for all Simulator videos. MP4 remains hardware-decoded on physical iPad. `avcodec-hw=none` alone is insufficient because standalone VideoToolbox can still win decoder selection. Each owned backend has an independent command queue; do not put retired decoder destruction on a process-wide live-playback queue. Each fallback/retry creates a fresh backend while preserving the session’s drawable. Hardware/thermal/4K behavior outside validated cases remains limited.

Physical device verification of the final routing/lifecycle changes passed three tests: minimise/restore with peer traffic, MKV track switching and three rendered close/reopen cycles. A separate strengthened physical MKV test also passed with the actual sample-buffer layer ready. These tests do not count audio time alone as proof of video rendering.

Final complete simulator regression: 18 tests reported, 17 passed, one physical-only PiP test skipped, zero failures, about 205 seconds. The normal app build was installed on the physical iPad after the device tests.
