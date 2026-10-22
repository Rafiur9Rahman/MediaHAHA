# MediaHAHA for iPhone and iPad

Independent SwiftUI application, minimum iOS/iPadOS 17. No desktop app, PC, localhost service, subscription or server is required during use. The Windows app is preserved in the repository root.

## Run

1. Open `mobile/MediaHAHA.xcodeproj` in Xcode.
2. Choose the shared **MediaHAHA** scheme and an installed iPhone or iPad simulator.
3. Run. Movies opens the live Cinemeta catalog. Use the back/sidebar button on iPhone to select TV Shows, Anime, Watchlist, Downloads or Playback Lab.
4. For known working video: **Playback Lab → Playback Lab → select episode → Play**. This is explicitly labelled test content, never substituted for a catalog title.
5. Use the native player controls for scrubbing, fullscreen and available audio/subtitle tracks. The app also supplies pause/resume and ten-second seek buttons. **Back to browsing** stops the session and returns to details.

No signing account is needed for Simulator. Physical-device testing remains a later step: select the user's Apple Account/Personal Team in Xcode Signing & Capabilities when ready. No team ID, provisioning profile, certificate or account credential is tracked. No paid membership, TestFlight upload or App Store publication has been performed.

Verified local tools: Apple Silicon Mac, Xcode 27.1 (27A9275), selected command-line tools at `/Applications/Xcode.app/Contents/Developer`, installed iOS 27.0 simulator runtime. Node/npm and GitHub CLI were initially absent from PATH. GitHub CLI was downloaded from its official release, authenticated through browser sign-in, and retained at ignored `tools/gh` so Git authentication does not depend on a temporary path. Use `./tools/gh` from this checkout if `gh` is not on PATH. Desktop npm tests were not run on this machine.

## Implemented stages

- Dark/lime SwiftUI interface; adaptive iPhone navigation and iPad split sidebar/grid.
- Live Cinemeta movie/TV browse, search, details and season/episode lists. Clicking cards and episodes never starts playback. Play is explicit.
- On-device watchlist and per-video saved playback progress using UserDefaults. No profile or browsing history is sent to GitHub.
- AVPlayer with AVPlayerViewController: actual HTTPS HLS playback, loading/errors, pause/resume, seeking, fullscreen controls, return navigation and resume position.
- Bounded source traversal: failed/stalled sources advance once through the candidate list, then show an error. A deliberate pause resets the 25-second stall timer. Closing playback stops timers/player/observers.
- Playback Lab has a ten-second next-episode countdown, Play now and Cancel autoplay. Its two labelled test episodes intentionally share the same public HLS asset.
- Native Torrentio/Pipe stream discovery after Play; compatible HTTPS candidates go to AVPlayer. Torrent-only results produce an explicit unsupported message. No fake playback and no fallback to a PC.
- Anime catalog adapter with Kitsu ID mapping, selected-provider first-episode availability checks and separate Sub/Dub filtering. Source/audio menu is at the top right. Up to eight titles per request are checked; later episodes may differ. Watchlisted anime preserves its source/audio lane.
- Downloads accepts manually entered direct HTTPS MP4/M4V/MOV URLs, up to two foreground jobs with cancellation. Files and index stay in Application Support, excluded from backup. Completed movies open details before explicit Play and play from local file URLs.

## What has been validated

On 22 October 2026:

- Clean simulator build; app installed/launched on iPhone 18 Pro and iPad Pro 11-inch (M5), iOS 27.0. Both browsing layouts inspected from simulator screenshots.
- Native integration tests use real network/video, rather than a fake player. Five tests passed on iPhone: direct download/local playback and index reopening; failed-source fallback plus countdown cancel/auto-next; live catalog/search/TV episodes; provider/audio classification; real HLS pause/seek/stop/progress.
- Pause test holds for 27 seconds, exceeding the 25-second stall threshold, and confirms no error/fallback. Seek advances to 30 seconds; stop removes the current AVPlayerItem.
- The fallback test uses a deliberately missing Apple media URL followed by the accessible HLS sample. Countdown completion is triggered with the native end notification to avoid waiting for the entire long sample; media completion itself is not comprehensively tested.
- Download test transfers MDN's CC0 `flower.mp4`, then plays its saved file URL. This verifies local-file playback; an airplane-mode UI session on a physical device remains pending.
- Live provider audit for movie `tt0133093`: Torrentio returned 124 torrent hashes and zero direct URLs; Pipe returned 50 torrent hashes and zero direct URLs. The anime catalog returned 100 entries. These are time-specific observations, not availability guarantees.
- Final iPad run: **7 tests passed, `xcodebuild test` exited successfully**. Added live Torrentio/Sub anime browse with Kitsu mapping and real episode metadata, plus AVPlayerViewController `isReadyForDisplay` verification for decoded video.
- Xcode automatic diagnostic collection delayed earlier test command finalization; `-collect-test-diagnostics never` avoids this. Xcode also logs an SDK build-number parsing warning, but the final test command succeeds.
- Fullscreen touch controls, rotation, subtitle/audio switching, VoiceOver, physical-device behavior and background interruptions still need hands-on testing. Track controls only offer tracks present in the selected media.

Tests (network required):

```sh
xcodebuild -project mobile/MediaHAHA.xcodeproj -scheme MediaHAHA \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -derivedDataPath /tmp/MediaHAHA-build CODE_SIGNING_ALLOWED=NO \
  -parallel-testing-enabled NO -collect-test-diagnostics never test
```

For build-only verification replace `test` with `build`. Use `xcrun simctl list devices available` to choose an installed destination. Build products, downloaded media, logs, screenshots and result bundles must stay outside tracked source.

## Playback engine and licensing decision

The first engine is Apple's AVFoundation/AVKit, built into iOS and governed by the installed Apple SDK terms. No third-party binary or package is bundled. [AVPlayer](https://developer.apple.com/documentation/avfoundation/avplayer) supports local/remote file media and HLS; [AVPlayerViewController](https://developer.apple.com/documentation/avkit/avplayerviewcontroller) provides native controls. Actual format support depends on codecs, container, encryption and device.

[VLCKit upstream](https://github.com/videolan/vlckit) is a candidate for broader container/codec coverage and is LGPLv2.1. Upstream's current Swift package references an unstable 4.0 binary snapshot, so it was not added merely to claim MKV support. A separate evaluation must pin a verified release/checksum, test Apple Silicon simulator/device slices, inspect bundled codec licenses and meet LGPL distribution/relinking requirements. VLC app licensing is distinct from VLCKit licensing.

Apple documents [HLS persistence](https://developer.apple.com/documentation/avfoundation/using-avfoundation-to-play-and-persist-http-live-streams); it requires a separate AVAssetDownloadURLSession implementation. It is not implemented by the direct-file downloader.

## Remaining engineering work and limitations

| Area | Current limit / next work |
| --- | --- |
| Catalog playback | The tested free providers returned torrents. Most catalog titles cannot yet play. HTTPS candidates are accepted but actual provider-hosted HTTPS playback has not been validated. HTTP-only URLs and header-dependent streams are unsupported. |
| Episodes | Explicit season/episode selection works. Catalog auto-next needs a per-episode source resolver; currently only Playback Lab has autoplay. No reuse of a previous episode's URLs for the next episode. |
| Anime | No pagination yet; first eight availability checks only. Live Sub/Dub lanes depend on release metadata; unknown-language releases are excluded. Source filtering does not prove native playback compatibility. |
| MKV / broad codecs | Not supported as a general feature. Evaluate VLCKit separately; AVPlayer is not a universal MKV engine. |
| Torrents | No torrent engine, peer networking, torrent downloads or local torrent server exists on mobile. Windows EXEs/Go HWND embedding cannot be reused. A candidate to evaluate is [libtorrent](https://www.libtorrent.org/), whose upstream permits embedding with its license notice. It is a C++ library, not a drop-in iOS streaming player: an iOS build/Swift bridge, selective file streaming, dependency-license review, sandbox storage, battery/memory and personal-device behavior remain separate work. No paid debrid account assumed. |
| YouTube | Desktop yt-dlp/Node child processes are not ported. No YouTube tab or extractor is presented as working. The official [YouTube IFrame API](https://developers.google.com/youtube/iframe_api_reference) is the candidate for a WKWebView-based player with explicit Play; it is not an AVPlayer stream resolver. Embeddability, application identity/referrer handling and a separate search approach need validation before adding the tab. |
| Sound boost | No 300% boost. AVPlayer's ordinary volume range is used. A DSP path with a limiter and device-level testing would be needed; multiplying volume is not a safe equivalent. |
| Downloads | Manual direct-file URL input only; no automatic catalog-source download button yet. Foreground URLSession transfer, indeterminate activity indicator, no byte progress/resume/restart recovery, no background-session implementation. If iOS suspends/kills the app, completion is not guaranteed. No HLS/DASH, DRM, torrent or authenticated/header-dependent download support. Completed files currently have no in-app delete/storage management. |
| Progress/library | Local only; no cloud sync, migration from Windows, Continue Watching shelf or export yet. App removal deletes local data. |
| Validation | iOS 17 is the deployment target, but testing so far uses iOS 27.0 simulators. Physical-device signing and full touch-control/accessibility checks remain pending. |

Music remains deliberately absent. Keep the repository private. Never commit media, account data, cookies, signing assets or credentials.
