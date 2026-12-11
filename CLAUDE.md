# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with the code in this repository.

## Project overview

LogCam7Plus is an unsigned iOS 15 camera application for manual cinema-style capture. It uses native AVFoundation for camera/audio capture and AVAssetWriter for HEVC QuickTime recording, with a programmatic landscape HUD. The target is generated from `project.yml`; the Xcode project is not source-controlled.

The current implementation includes the native engine, preview, wide/tele lens switching, manual exposure/focus/white balance configuration, ISO warning telemetry, configurable recording bitrate, AAC audio, Photos export, Cineon GPU luma processing, a separate monitoring analyzer, live histogram/grid/zebra/focus overlays, and Codable factory presets. The full preset editing/reordering UI and GPU RGB monitoring LUT remain follow-up work.

## Common commands

These commands require macOS with Xcode and Homebrew dependencies available:

```sh
# Generate the Xcode project from project.yml
brew install xcodegen   # first setup only
xcodegen generate

# Build the unsigned app, matching CI
xcodebuild -project LogCam7Plus.xcodeproj \
  -scheme LogCam7Plus \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY=""

# Package the CI-style unsigned IPA after a successful build
rm -rf Payload LogCam7Plus.ipa
mkdir -p Payload
cp -r build/Build/Products/Release-iphoneos/LogCam7Plus.app Payload/
zip -r LogCam7Plus.ipa Payload
```

There are currently no test targets or lint configuration. GitHub Actions performs XcodeGen, an unsigned Release build, and IPA packaging on pushes to `main` and manual dispatch; see `.github/workflows/build-ipa.yml`. Linux cannot compile this iOS target, so use the macOS CI workflow for build validation.

## Architecture and data flow

- `Sources/AppDelegate.swift` creates the application window and installs `CameraViewController` as the root controller. The app requests landscape-right presentation and disables idle sleep while the camera screen is active.
- `Sources/CameraEngine.swift` owns an `AVCaptureSession` and all session/device mutations on a serial session queue. It selects the requested rear wide or telephoto device, configures 1080p capture, full-range bi-planar 8-bit buffers, fixed frame duration, manual exposure, white balance, focus, HDR-off, and video stabilization-off. Video and audio sample buffers are delivered on separate queues through `CameraEngineDelegate`.
- `Sources/VideoRecorder.swift` owns an `AVAssetWriter` on its own serial queue. It creates a HEVC `.mov` with configurable 35/50/80 Mbps-style bitrate values, P3/Rec.709 color metadata, and AAC audio, then exports completed files through Photos authorization and `PHAssetChangeRequest`.
- `Sources/CameraViewController.swift` is the UI coordinator. It hosts `AVCaptureVideoPreviewLayer`, places `MonitoringOverlayView` above the live preview, displays telemetry, changes lens/profile/ISO settings, forwards settings to `CameraEngine`, and forwards sample buffers to both monitoring analysis and `VideoRecorder` while recording.
- `Sources/MonitoringOverlayView.swift` is a separate monitoring branch. It analyzes a small luma sample on a background queue and renders histogram, rule-of-thirds grid, 95% zebra cells, and edge-based focus-peaking overlays without changing the sample buffer sent to the recorder.
- `Sources/MetalPipeline.swift` and `Sources/CinemaShaders.metal` perform the recording-side Cineon luma transform through `CVMetalTextureCache`; the monitoring overlay must not reuse the transformed recording buffer as its display source.
- `Sources/CameraSettings.swift` is the shared typed configuration model. `LensType` maps to AVFoundation device types; `LogProfileType` exposes Cineon True, Cineon 8-Bit, and bypass modes with their Metal mode/code-range metadata; computed CMTime values are derived from FPS and shutter settings.
- `Sources/CameraPreset.swift` contains the Codable preset model and `PresetManager`, which persists presets in `UserDefaults` and creates the three factory presets on first launch.
- `Resources/Info.plist` declares camera, microphone, and Photos-add permissions and landscape-right support.

## Project changes

The target intentionally has no third-party package dependencies. Native frameworks used by the source are UIKit, AVFoundation, and Photos. After changing `project.yml`, regenerate the Xcode project before building; do not hand-edit a generated `.xcodeproj` as a substitute for changing the YAML source.

## Knowledge graph

Generated graph data lives under `graphify-out/`. After modifying source or project files, refresh it with:

```sh
graphify update .
```

Use `graphify query`, `graphify path`, `graphify explain`, and `graphify god-nodes` to navigate the graph before broad source searches. The graph is generated output, not the source of truth; Swift, Metal, plist, workflow, and `project.yml` files remain authoritative.
