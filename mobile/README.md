# MediaHAHA for iPad and iPhone

Native SwiftUI app with **on-device torrent playback**. iPad is the primary target for this milestone. Movie, TV and anime sources can now pass torrent hashes to an embedded engine instead of requiring a PC or paid debrid service. Individual releases still depend on peers, supported codecs and free storage.

The Windows implementation remains separate and unchanged by mobile work. Music remains absent.

## Prepare and run

Requires an Apple Silicon Mac, Xcode with iOS support, command-line tools and Python 3. The project uses the installed SDK (currently iOS 27.1); minimum deployment target remains 17.0.

```sh
# From the repository root; downloads/builds pinned native dependencies.
python3 mobile/scripts/prepare-native.py
```

Then open `mobile/MediaHAHA.xcodeproj`, choose the shared **MediaHAHA** scheme and an iPad simulator, and Run. Native dependencies are generated under ignored `mobile/Vendor/`; they are intentionally not committed. The preparation script verifies archive SHA-256 hashes against `mobile/dependencies.json`. Allow several GB of build space; the official player archive is about 923 MB and includes device and simulator slices.

- **Movies / TV Shows / Anime → title → tap an episode to play**, or press Play for a movie/the selected episode. Browsing and episode selection do not start playback. On iPad the sidebar stays beside the content; iPhone uses the back/sidebar button.
- Anime’s source and Sub/Dub menu is at the top right. Watchlisted anime retains its source/audio lane. Availability checks the first episode of up to eight titles, not every episode.
- **Torrent Lab → Play torrent** plays Blender’s public Big Buck Bunny torrent through the same embedded engine and decoder used for provider torrent releases. It is labelled test content and never substituted for a catalog title.
- **Playback Lab** retains the Apple HLS/AVPlayer test path.
- **Downloads** accepts direct HTTPS MP4/M4V/MOV URLs. Completed movies open details before Play and use local files.
- **About → Open source licenses** contains the bundled runtime/library notices.

No signing account is needed for Simulator. The app was installed with free Personal Team signing and opened successfully on a physical iPad Pro 11-inch (M4), iPadOS 26.6.2, on 23 October 2026. In Xcode, select the blue project → MediaHAHA target → Signing & Capabilities → Automatically manage signing → your Personal Team, then choose the connected iPad and Run. Sign in under Xcode Settings → Apple Accounts. Trust the developer under iPad Settings → General → VPN & Device Management if requested. Free development profiles need periodic renewal through Xcode. No team ID, account credentials or signing assets are committed. No paid membership, App Store publication or TestFlight upload has been performed.

## How the main playback limitation is fixed

Previously Torrentio/Pipe returned `infoHash` entries while AVPlayer accepted video URLs only. Skipping those entries left most catalog titles unplayable. There were also common MKV/codec incompatibilities.

The new path is:

```text
Explicit Play → provider sources → selected torrent/file
  → anacrolix/torrent inside the iPad app
  → hash-verified, seekable video ranges on 127.0.0.1
  → VLCKit 4 sample-buffer decoder and embedded video surface
```

Both torrent engine and local range server run **inside the iOS process**. There is no external helper executable, Windows runtime, Mac server, home server or debrid subscription during use. The local HTTP endpoint binds only to loopback and requires a fresh 256-bit random capability in its URL. It exposes only the selected video, supports GET/HEAD/ranges, and serves hash-verified pieces. The local server is an implementation detail, not a companion the user needs to run.

Native Go framework source is in `TorrentEngine/`, compiled with `gomobile` for arm64 device and arm64 Simulator. It uses anacrolix/torrent v1.61.0, already used by the desktop project, as a library rather than porting the Windows executable. Map-based piece completion avoids a SQLite database; TCP peers, DHT, trackers, PEX and library-supported web seeds are available. uTP and WebRTC/WebTorrent peer transport are disabled for this milestone.

## Playback behavior

- Provider `fileIdx` selects the exact video. A filename hint is matched when available; a single-video torrent is selected automatically. Ambiguous season packs show a video chooser rather than guessing the largest file. Invalid file indexes fail over.
- HTTPS sources are preferred; 1080p/720p releases are ranked ahead of 4K. Duplicate candidates are removed. Up to eight candidates are tried once; the final failure has an explicit retry action.
- Torrent metadata has a 60-second timeout. A playing source that stops advancing for 35 seconds fails over. A deliberate pause and a deliberate file-selection wait do **not** trigger fallback.
- Reader demand and an 8 MiB read-ahead window prioritize the current position. HTTP range seeks request the corresponding pieces, including container indexes near the end of a file. This is not a transcode pipeline.
- Playback fills the screen immediately. Tap the video to reveal/hide glass controls; controls auto-hide after five seconds while playing. Controls include pause/resume, scrubbing, ten-second seeks, audio/subtitle menus, a top-left Minimise button and a separate Close (×) button. Minimise returns to browsing with a floating in-app video; tap it to restore, pause/resume it, or close it. The same session, decoder, torrent connection and buffered pieces remain alive until explicit Close or starting another video. Opening title details alone does not stop the current video. Time uses m:ss or h:mm:ss. Native Liquid Glass is used on iPadOS/iOS 26+ with a material fallback on older systems. Title details now include larger poster artwork. Selection menus reflect tracks actually exposed by the file.
- TV/anime auto-next resolves fresh sources for the actual next episode after a ten-second countdown, with Play now and Cancel autoplay. It does not reuse the previous episode’s URLs or file index.
- Watchlists and per-video progress are stored locally. Closing playback stops the engine/server and removes its dedicated temporary cache. Abandoned session caches are removed on the next launch. The persistent Downloads library is separate.
- **Picture in Picture:** the player uses VLCKit 4’s sample-buffer drawable and native system PiP controller. Press the PiP button, or leave the app while a video is playing for automatic PiP (requires the iPad’s Start PiP Automatically setting). Audio/PiP background mode is enabled; the torrent engine and verified loopback reader remain alive during PiP. System pause/resume/seek callbacks control the same player. Closing PiP in the background pauses playback. Pausing does not trigger source fallback. Force-quitting the app ends playback. This is not an unrestricted background download service.
- **Save Offline** in a torrent player requests the complete selected file. Progress is shown in the controls. Keep the app open. Only a fully hash-verified video is copied into persistent Downloads; incomplete/sparse buffers are never listed as playable offline videos. Downloads reopen with VLC, including MKV. Long-press a saved title to delete it. Saving requires room for both the buffer and persistent copy. Closing playback before completion cancels the save.
- The player controls show connected peers, actual peer data bytes and verified bytes. A zero instantaneous peer count alone does not mean playback has failed: buffered data or torrent web seeds can still supply video. These counters are real engine statistics, not simulated connectivity.
- Files larger than available storage minus a 256 MiB reserve are skipped. Torrent streaming retains received data until the session closes; it can need space approaching the selected file’s size.

## Validation

Tested on **iPad Pro 11-inch (M5), iOS 27.0**, built with Xcode 27.1 (27A9275) and its current SDK. The installed iOS 27.1 runtime advertises only iPhone Duo support and rejects creating an iPad device. Therefore this milestone does not claim an iPad 27.1 runtime test. Physical-device install/launch and user-reported real catalog playback succeeded on iPad Pro M4 / iPadOS 26.6.2; the revised controls and offline workflow still need hands-on device confirmation.

Follow-up validation on 23 October: **15 simulator tests passed, zero failures**, including formatted time labels and a peer-fetched video saved to Downloads with byte-for-byte comparison. The Go peer-transfer/export test also passes and confirms the persistent copy survives engine/cache cleanup. The final storage checks and browse presentation are rebuilt and checked separately. The subsequent VLCKit 4 migration reported 16 simulator tests: 15 passed, one physical-only test skipped, zero failures. The public-torrent physical iPad PiP test passed, including 15 seconds of background playback and resumed foreground progression, with user-assisted Home/return actions. The user also confirmed automatic PiP by leaving the normal installed app without pressing the PiP button, waiting 20 seconds and returning successfully. Simulator PiP does not substitute for those physical checks.

Evidence from 22–23 October 2026:

**Final complete iPad run: 14 tests passed, zero failures; `xcodebuild test` exited successfully (about 184 seconds).**

- Actual public Big Buck Bunny torrent decoded video on iPad with **105 verified pieces and 27,705,344 TCP peer data bytes** in the initial run. No PC-based seeder or server was involved in that test. Peer counts and timing will vary.
- An on-device TCP peer fixture verifies metadata exchange, hash checking, real video decoding, pause, seeking and cleanup. The deliberate pause lasts **38 seconds**, exceeding the native stall timeout, and does not fail over. The fixture peer and consumer both run inside the iPad test process.
- An MKV fixture from FFmpeg’s official regression samples decodes through the torrent path and exposes multiple embedded audio/subtitle tracks. Programmatic switching and subtitle disable were tested. This verifies one MKV sample, not every codec/profile or subtitle font.
- Public **magnet-only** playback also passed in about six seconds, using only the Big Buck Bunny info hash and a tracker: metadata and video came from peers, without a downloaded torrent file or web-seed metadata shortcut.
- A deliberately failing HTTPS source followed by the public torrent exercises native source fallback. Each playback session owns its VLC 4 decoder and a stable drawable. Minimise/restore reparents that same view without replacing media. Stop, output attachment and media start are serialized per decoder; each candidate has an independent command queue and decoder ownership is retired off the UI thread. An old destructor cannot block a later video’s commands. This supersedes the old process-wide decoder workaround, which could reuse a cached output bound to a closed view and produce audio with black video after reopening.
- Natural video completion starts a wall-clock ten-second countdown and resolves the actual next episode. Cancellation and Play now are tested separately.
- Routing checks cover explicit file indexes and ambiguous season packs. Catalog/anime live adapter checks and the original AVPlayer/direct-download tests remain in the suite.
- The Go engine test verifies first/middle/tail byte ranges, real peer bytes, completed pieces, invalid-secret rejection and cache deletion.

Run the simulator suite from the repository root (network access required):

```sh
xcodebuild -project mobile/MediaHAHA.xcodeproj -scheme MediaHAHA \
  -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M5)' \
  -derivedDataPath /tmp/MediaHAHA-torrent-build CODE_SIGNING_ALLOWED=NO \
  -parallel-testing-enabled NO -collect-test-diagnostics never test
```

Use `xcrun simctl list devices available` to select an installed destination. Run only one test session per simulator at a time. `-collect-test-diagnostics never` avoids long automatic diagnostic collection on this Xcode installation. Xcode emits an SDK build-number parsing warning, which has not prevented successful builds/tests.

For the standalone engine test:

```sh
PATH="$PWD/tools/go/bin:$PATH" GOPATH="$PWD/tools/gopath" \
  GOCACHE="$PWD/tools/go-cache" tools/go/bin/go -C mobile/TorrentEngine \
  test -tags nosqlite,noboltdb -v ./...
```

The old 3.7.3 renderer emitted OpenGLES diagnostics. VLCKit 4 uses the native sample-buffer/PiP renderer. MP4 retains hardware decoding on physical iPad. MKV/AVI/WebM currently force libavcodec software decoding because the MPEG-4-in-MKV fixture reproduced a VideoToolbox decoder/pacer failure and teardown hang on both simulator and iPad. Simulator decoding is software-only. This is a reliability choice, with CPU/battery and high-resolution performance still needing longer device tests. Physical-device PiP has now been tested; wider codec coverage remains to be evaluated. Touch interaction, rotation/fullscreen transitions, VoiceOver, subtitle typography, physical-device thermal/memory behavior and long sessions still need hands-on testing. Runtime tests use public/open test media and regression fixtures; no exhaustive movie/TV/anime release compatibility is claimed. No media or generated test profiles are committed.

The final simulator regression run reported **18 tests: 17 passed, one physical-only PiP test skipped, zero failures** (about 205 seconds). Additional minimise/reopen checks on the physical M4 iPad passed: persistent minimise/restore with real peer bytes, three consecutive close/reopen cycles requiring an attached ready video layer, and MKV audio/subtitle switching. A further strengthened MKV check also required an actual ready video layer and passed. These distinguish rendered video from audio-only advancement.

## Dependencies and licenses

Pinned versions, URLs and archive hashes are in `dependencies.json`; Go modules/checksums are in `TorrentEngine/go.mod` and `go.sum`. Rebuild the torrent framework with `mobile/scripts/build-torrent.sh` after editing its Go source.

- **anacrolix/torrent v1.61.0 — MPL-2.0**, unmodified upstream: [source](https://github.com/anacrolix/torrent/tree/v1.61.0). MediaHAHA’s bridge source is tracked in this repository. Dependency notices and the Go runtime BSD license are under `Licenses/` and bundled in the app.
- **VLCKit 4 development archive 20260929-1631 — LGPL-2.1 or later**, downloaded unmodified from [VideoLAN](https://download.videolan.org/cocoapods/unstable/VLCKit-4.0-20260929-1631.zip). Its SHA-256 is pinned from VideoLAN’s [Package.swift](https://github.com/videolan/vlckit/blob/master/Package.swift): `f37c8dbdd4427d1a3f5d75dc4b8bd1ae863cef4426f9a405a2fd1c5c9012f1fb`. [VLCKit source](https://code.videolan.org/videolan/VLCKit), [VLC source](https://code.videolan.org/videolan/vlc). This is an upstream prerelease; the migration is regression-tested but broad codec/HDR compatibility remains bounded by actual tests. The binary is dynamically linked, unmodified, and its archive license is bundled. Distribution beyond personal testing still needs matching source/relinking compliance. The old 3.7.3 framework is no longer linked.
- Apple AVFoundation/AVKit remain the HLS/sample/direct-file path under the installed SDK terms. [AVPlayer documentation](https://developer.apple.com/documentation/avfoundation/avplayer).

The pure-Swift torrent alternative was inspected but not adopted; its streaming/shutdown path would need additional work. The player is now upgraded to the larger VLCKit 4 archive because it provides the native PiP renderer.

## Remaining limitations

| Area | Current limit |
| --- | --- |
| Individual releases | A torrent may have no reachable peers, incomplete metadata, an invalid file mapping or an unsupported codec. Fallback improves availability; it cannot guarantee every title. Trackers and peers can be blocked by a network. No paid service is assumed. |
| Catalog/anime | No pagination; anime availability checks the first episode of eight titles. Unknown-language anime releases remain excluded from Sub/Dub results. Dual-audio releases may require choosing the desired audio track in the player; the browse lane does not guarantee the file’s default track language. Provider-hosted header-dependent/DRM streams are unsupported. |
| Broad codecs | MKV with multiple tracks is tested; 4K/HDR/Dolby Vision, unusual codecs, ASS/CJK font rendering and device hardware acceleration are not comprehensively validated. No on-device video transcoding. |
| Offline torrents | Explicit foreground Save Offline is implemented. Incomplete saves are cancelled when playback closes; no resumable/background torrent download queue. Uses a verified copy, temporarily requiring double storage. |
| Direct downloads | Foreground HTTPS MP4/M4V/MOV only; no byte progress, restart resume, background session, HLS/DASH persistence or authenticated/header-dependent download support. Keep the app open until completion. |
| YouTube | Desktop yt-dlp/Node processes remain unported. An official [IFrame player](https://developers.google.com/youtube/iframe_api_reference) approach still needs independent validation. No working YouTube tab is claimed. |
| Sound boost | No desktop-style 300% booster. A separate limited DSP path and device tests would be needed. |
| Library | Local only; no Windows migration, cloud sync or Continue Watching shelf. App removal deletes local data. |
| Device/OS | arm64 builds only. iPad Simulator 27.0 tested; installed 27.1 Simulator cannot host an iPad. Free Personal Team installation/launch and user-reported video playback succeeded on physical iPad M4 / iPadOS 26.6.2. Automatic PiP entry and return were confirmed by the user on the physical iPad. Episode transitions in PiP and long-session thermal/memory validation remain pending. |

The repository remains private. `tools/gh` is an ignored local GitHub CLI installation using browser-authorized authentication; do not commit credentials, cookies, signing assets, downloaded media, native framework binaries or build products.

## App icon

The app includes a 1024-pixel opaque lime-glass MediaHAHA mark. Asset: `MediaHAHA/Assets.xcassets/AppIcon.appiconset/AppIcon.png`. The built-in image generation tool created the original; the final prompt and production notes are in [Design/AppIcon.md](Design/AppIcon.md). iOS supplies the rounded mask.
