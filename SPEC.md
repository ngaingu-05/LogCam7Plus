# LogCam7Plus Technical Specification

## Cineon log pipeline

The recording pipeline uses Kodak Cineon Log rather than generic soft-log curves. `LogProfileType` exposes two selectable Cineon profiles plus a bypass mode. Presets persist the selected profile through `CameraSettings` and `CameraPreset` Codable serialization; the telemetry bar displays the profile name.

### Cineon True

- Black code value: `95 / 1023`
- White code value: `685 / 1023`
- Standard Kodak Cineon mapping compatible with DaVinci Resolve Kodak 2383 LUT workflows
- Metal mode: `0`

### Cineon 8-Bit

- Black code value: `95 / 1023`
- White code value: `950 / 1023`
- Expands the usable code range for an 8-bit sensor pipeline to reduce quantization banding
- Metal mode: `1`

### Shader functions

`Sources/CinemaShaders.metal` defines:

- `linearToCineon(float3 linearRGB, int mode)` for recording conversion
- `cineonToRec709Preview(float3 cineonRGB, int mode)` for monitoring conversion
- `applyLogLuma` as the capture-stage compute kernel

The capture bridge uses `CVMetalTextureCache` to process the full-range luma plane in place before the sample buffer reaches `AVAssetWriter`. The current implementation preserves the camera's chroma planes and applies the Cineon mapping to luma; a future RGB conversion pass can apply the same Cineon functions independently to all color channels.

Recording remains Cineon log. `cineonToRec709Preview` is reserved for a separate monitoring branch and must not be applied to buffers sent to `AVAssetWriter`.

## Monitoring branch and overlays

`MonitoringOverlayView` receives the original camera sample buffer before the recording-side Metal transform. It performs bounded, downsampled luma analysis on a background queue and renders on the main thread:

- A live 32-bin luma histogram
- Rule-of-thirds framing grid
- Zebra cells for luma at or above 95%
- Green edge points as a lightweight focus-peaking indicator

The ASSIST button enables or disables zebras and focus peaking while retaining the histogram and framing grid. Monitoring analysis is intentionally separate from the encoded buffer so Rec.709 preview conversion cannot contaminate the Cineon recording. The current preview still uses `AVCaptureVideoPreviewLayer`; wiring `cineonToRec709Preview` into a GPU-rendered preview requires replacing that layer with an `MTKView` branch.

## Build and validation

Generate and build on macOS:

```sh
xcodegen generate
xcodebuild -project LogCam7Plus.xcodeproj \
  -scheme LogCam7Plus -configuration Release -sdk iphoneos \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
```
