# video_player_ohos
[Supported video formats](https://developer.huawei.com/consumer/cn/doc/harmonyos-references-V5/js-apis-media-V5#avplayer9)

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

---

## Local changes in this copy

This package is vendored under `simple_live_app/third_party/` and referenced with a
`path:` dependency from `simple_live_app/pubspec.yaml`, so HarmonyOS playback could be
fixed without waiting on the upstream package. It is a plain copy, not a submodule, so
everything changed here is listed below. Please read this before rebasing onto a newer
upstream version.

The licence headers at the top of each file are untouched:
`lib/src/ohos_video_player.dart` carries the Flutter Authors BSD-style header, the
ArkTS files carry the Hunan OpenValley BSD-style header. Those headers point at a
`LICENSE` / `LICENSE_ODID` file which is not present in this directory — that is also
true of the package as vendored, and was not introduced by these changes.

### Recovering playback after returning from the background

`ohos/.../videoplayer/VideoPlayerApiImpl.ets` gained a recovery chain: when the app
comes back to the foreground it re-checks every live player and re-attaches whatever
the system released, retrying at 150 / 600 / 1500 / 3000 / 6000 ms rather than trying
once and giving up. The chain resets when no player is left or once the surface is
confirmed live again.

`ohos/.../videoplayer/VideoPlayerPlugin.ets` now passes the `FlutterEngine` to
`VideoPlayerApiImpl`, which the recovery chain needs in order to reach the engine's
output surface.

### Re-attaching the output surface

`ohos/.../videoplayer/VideoPlayer.ets` gained `isBoundToEngineOutput()` and
`reattachOutputSurface()`. `AVPlayer` accepts an updated `surfaceId` only in the
`prepared` / `playing` / `paused` / `completed` states, so the re-attach waits for one
of those states instead of assigning blindly. Both entry points check
`this.disposed || this.avPlayer !== boundPlayer` first, so a player that was replaced
while that check was in flight is never touched.

`ohos/.../videoplayer/OhosPipManager.ets` gained `isSurfaceOccupied()`, so the recovery
path can tell whether picture-in-picture still holds the surface.

### AVPlayer options gated on API level

`ohos/.../videoplayer/VideoPlayer.ets` and
`ohos/.../videoplayer/constants/CommonConstants.ets`: the low-latency profile now sets
`preferredBufferDurationForPlaying` to 1 s and the total buffer ceiling to 5 s (the
documented range is 5–20, so this is the tightest value still inside the contract) — a
higher start/restart waterline makes the player wait for more data than a live endpoint
hands over at once. That field only exists from API 18 and `showFirstFrameOnPrepare`
only from API 17, while this module compiles against API 12, so both are applied behind
an explicit `deviceInfo.sdkApiVersion` runtime gate instead of unconditionally.

### Telemetry forwarded to Dart

`ohos/.../videoplayer/constants/CommonConstants.ets` adds the `error`, `audioInterrupt`
and `endOfStream` event names.

`lib/src/ohos_video_player.dart` forwards those events, plus a `nativeState` event
carrying `state`, `prepared`, `firstFrameRendered` and `appGeneration`, on a telemetry
stream (`OhosPlaybackTelemetryEvent`, with a new optional `detail` field) instead of
dropping them. The Dart side uses this to tell "the system stopped the player" apart
from "the stream ended". Unrecognised events still return an unknown `VideoEvent`, as
before.

### Not changed

The platform interface, the message channel names used by code paths that were not
touched, and every licence header. A player that plays straight through without being
backgrounded behaves exactly as before.
