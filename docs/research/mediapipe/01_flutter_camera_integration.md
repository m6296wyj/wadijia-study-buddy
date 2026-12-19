# MediaPipe Face Landmarker + Flutter `camera`: how Google's own code does it, and what to fix in ours

Research date: 2026-12-19. Package: `mediapipe_vision` 0.7.0 / `mediapipe_core` 0.7.0 (Google MediaPipe 1.4.0 native libraries).
Our camera stack (from `pubspec.lock`): `camera` 0.12.0+2, `camera_avfoundation` 0.10.3+1 (iOS), `camera_android_camerax` 0.7.2 (Android).

Sources read:

| Source | Where |
| --- | --- |
| Package API docs | `~/.pub-cache/hosted/pub.dev/mediapipe_vision-0.7.0/lib/src/tasks/face_landmarker.dart`, `lib/src/types/vision_types.dart`, `lib/src/types/options.dart`, `lib/src/runner/live_stream.dart`, `lib/src/io/native_vision_task.dart`, `lib/src/io/native_vision_image.dart`, `lib/src/io/pixel_conversion.dart`, `lib/src/io/native_face_landmarker.dart`, `README.md`, `CHANGELOG.md` |
| Matrix layout | `~/.pub-cache/hosted/pub.dev/mediapipe_core-0.7.0/lib/src/value_types.dart` |
| Gallery (Google's reference app) | https://github.com/google/flutter-mediapipe/tree/main/gallery/lib/live — `camera_frame.dart`, `camera_geometry.dart`, `live_camera_controller_native.dart`, `live_tasks.dart`, `face_overlay.dart`, `task_settings.dart` |
| Guides | https://github.com/google/flutter-mediapipe/blob/main/doc/guides/vision/input.md, `video_and_live_stream.md`, `options_and_outputs.md`; support matrix `packages/mediapipe-task-vision/tool/VISION_TASKS_STATUS.md` |
| iOS camera plugin | `~/.pub-cache/hosted/pub.dev/camera_avfoundation-0.10.3+1/darwin/.../DefaultCamera.swift`, `CameraPlugin.swift`, `lib/src/utils.dart` |
| Android camera plugin | `~/.pub-cache/hosted/pub.dev/camera_android_camerax-0.7.2/lib/src/android_camera_camerax.dart` |
| Our code | `lib/features/focus/camera/face_engine.dart`, `lib/features/focus/camera/camera_face_sensor.dart` |

GitHub issue search (rotation / camera / iPad / mirror / face landmarker) on google/flutter-mediapipe returned only release PRs; there are no open user issues relevant to us.

---

## TL;DR

1. **On iOS our rotation is wrong almost all the time.** `camera_avfoundation` 0.10.x already rotates the image-stream buffers upright (it sets `AVCaptureConnection.videoOrientation` on the video data output from the device orientation) and mirrors them for the front camera, and it reports a hard-coded `sensorOrientation: 90`. We rotate every iOS frame by that 90°, so the face is lying on its side. MediaPipe still finds it, but the roll is about ±90°, our `maxRoll` filter drops it, and only the orientation probe finds rotation 0 after about 3 s. The probe then resets after 10 s with no face and cycles again. The gallery's rule gives rotation 0 on iOS unless the device is portrait and the frame arrives landscape-shaped.
2. **The orientation probe is especially bad in `RunningMode.video`.** It changes rotation, and so the frame size and orientation, inside a single tracking graph. Google's tracking and smoothing carry the previous frame's face region and landmarks across frames, so a probe step corrupts one or more following results.
3. **`ResolutionPreset.low` is 352×288 on iOS** (`cif352x288`). On iPads the front camera is ultra-wide, so a child's face can be only about 50 to 80 px wide. That is marginal for the landmark crop and for the blendshapes (blink and look-down). Google's gallery uses `ResolutionPreset.medium` (640×480 on iOS).
4. **`rotationDegrees` keeps results in the input frame.** "Google applies it, and coordinates stay in the input's frame." This applies to the landmarks, and by construction to the transformation matrix too. Pre-rotating pixels, which is what we do, is therefore a valid way to get an upright matrix. It is not the bug. The bug is the rotation value. If we switch to `rotationDegrees`, we must rotate the matrix (and the box) back ourselves.
5. **Use CPU.** The gallery defaults to CPU on purpose, and at our 3 Hz cadence the GPU goes cold between frames. MediaPipe inference already runs off the UI isolate. Only our Dart pixel loop (`uprightRgb`) runs on the UI isolate. On iOS that loop can be removed completely by passing BGRA straight through.
6. **Thresholds and geometry were tuned for ML Kit.** Our MediaPipe yaw/pitch, eye-open values and the landmark-derived `box` are different quantities, with a different baseline and scale. They need recalibration, ideally a per-session baseline.

---

## 1. What `rotationDegrees` means

### Definition (package source)

`lib/src/tasks/face_landmarker.dart`:

```dart
/// Locates face landmarks in a still image. [rotationDegrees] is clockwise
/// and a multiple of 90; Google applies it, and coordinates stay in the
/// input's frame.
Future<FaceLandmarkerResult> detect(VisionImage image, {int rotationDegrees = 0})
...
Future<FaceLandmarkerResult> detectForVideo(VisionImage image, {
  required int timestampMilliseconds, int rotationDegrees = 0})
...
void detectAsync(VisionImage image, {
  required int timestampMilliseconds, int rotationDegrees = 0})
```

It is passed straight into Google's C API `ImageProcessingOptions.rotation_degrees` (`lib/src/io/native_vision_task.dart`):

```dart
final options = arena<mp.MpImageProcessingOptions>();
options.ref.rotation_degrees = rotation;
```

- **Direction:** clockwise, in multiples of 90. It is the turn that *stands the delivered frame upright*, the same convention as ML Kit's `InputImageRotation` and as our `rotationDegrees` argument.
- **Output frame:** the landmarks are normalized to the **input (unrotated) image**. The result's `imageWidth`/`imageHeight` are the input's (`native_face_landmarker.dart`: `imageWidth: mp.MpImageGetWidth(request.image)`). The gallery confirms this (`camera_geometry.dart`):

  > MediaPipe reports coordinates relative to the image it was given, which is the frame as the camera delivered it, before any rotation.

  The gallery therefore rotates every landmark back for drawing (`PreviewTransform.map`: `1 => (1 - y, x)`, `2 => (1 - x, 1 - y)`, `3 => (y, 1 - x)`).
- **Transformation matrix:** Google's face geometry graph computes the matrix from those same input-frame landmarks and the input image size. The pose is therefore expressed in the **input frame's camera space**, not the upright one (inferred from the graph design and the doc line above; verify with the unit test in §5). With `rotationDegrees = 90`, a head *nod* appears as a rotation about the input frame's x/y axes swapped: yaw and pitch exchange roles and roll shifts by 90°.

### Is passing `rotationDegrees` better than pre-rotating?

| | Pass `rotationDegrees` (gallery) | Pre-rotate pixels (ours) |
| --- | --- | --- |
| Model accuracy | Same. MediaPipe rotates while cropping/resampling into the tensor, so there is no quality difference | Same |
| CPU cost | None extra. BGRA is handed over as-is and converted to RGBA on the worker isolate | A full per-pixel remap in Dart on the UI isolate |
| Landmarks / box | In sensor frame. Must be mapped like `PreviewTransform.map` | Already upright |
| Matrix → yaw/pitch/roll | Must be de-rotated (§5, fix F) | Already upright |
| Risk | More math to get right | A wrong rotation value is "silently" wrong (our iOS bug) |

Conclusion: either is fine. Pre-rotation is the simplest way to get an upright matrix. On iOS, once rotation is computed correctly, it will almost always be 0, so we can skip conversion entirely and pass BGRA with `bytesPerRow`. On Android, keep pre-rotation, moved off the UI isolate, or pass `rotationDegrees` and de-rotate the matrix.

### How the gallery computes rotation (`gallery/lib/live/camera_geometry.dart`)

```dart
/// - **iOS**: the plugin pre-rotates the preview but not the image stream, so a
///   frame arrives in sensor layout. Rotate only when the device is portrait
///   and the frame came in landscape-shaped.
/// - **Android**: the combined `(sensor +/- deviceRotation) % 360` formula; the
///   sign depends on which way the lens faces.
int uprightRotationDegrees({required int width, required int height,
    required int sensorOrientation, required bool isFrontCamera,
    required DeviceOrientation deviceOrientation}) {
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    final portrait = deviceOrientation == DeviceOrientation.portraitUp ||
        deviceOrientation == DeviceOrientation.portraitDown;
    if (!portrait || height >= width) return 0;
    return sensorOrientation == 90 || sensorOrientation == 270 ? sensorOrientation : 0;
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    final deviceRotation = switch (deviceOrientation) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
    };
    final total = isFrontCamera
        ? (sensorOrientation + deviceRotation) % 360
        : (sensorOrientation - deviceRotation + 360) % 360;
    return total == 90 || total == 180 || total == 270 ? total : 0;
  }
  return 0;
}
```

It is called per frame with `_camera?.value.deviceOrientation` and `_camera?.description.sensorOrientation` (`live_camera_controller_native.dart` `_onFrame`), and passed as `task.submit(frame, timestamp, rotationDegrees: rotation)`.

**What the iOS plugin actually does** (`camera_avfoundation` 0.10.3+1, the version we ship):

- `lib/src/utils.dart`: `sensorOrientation: 90,` is **hard-coded** for every camera, including the front camera.
- `DefaultCamera.swift`: `updateOrientation(orientation, forCaptureOutput: captureVideoOutput)` sets `connection.videoOrientation` from `UIDevice` orientation, or from `lockedCaptureOrientation` if one was locked. The image stream comes from that same `AVCaptureVideoDataOutput`, so **stream buffers are already upright**: portrait-shaped in portrait, landscape-shaped in landscape. This is also why `CameraPreview` does not rotate on iOS (`camera_preview.dart`: `_wrapInRotatedBox` returns the child unchanged unless Android).
- `CameraPlugin.swift`: `.faceUp`/`.faceDown` orientation events are ignored. The initial orientation comes from `UIDevice.current.orientation`, and `.unknown`/`.faceUp` map to `.portrait` in `videoOrientation(forDeviceOrientation:)` (`default: return .portrait`). A tablet that starts flat or nearly flat on the desk can therefore stream portrait-oriented frames while it physically sits in landscape, until the first real orientation event. `controller.lockCaptureOrientation(...)` removes that dependency.

So on our plugin version the gallery's iOS rule nearly always returns **0**. Our code returns **90** (`if (Platform.isIOS) return camera.sensorOrientation;`).

**Android** (`camera_android_camerax` 0.7.2): NV21 is delivered as **one plane**, `bytesPerRow = width`, in sensor orientation, **not rotated and not mirrored**. The `(sensor ± device) % 360` formula is correct there, and our `_defaultRotation` matches the gallery for Android.

## 2. Frame of the outputs; mirroring

- Landmarks and matrix are in the frame of the image MediaPipe was given (see §1). With our pre-rotation, that frame is our upright RGB buffer, which is what we want, *provided the rotation is right*.
- **Mirroring:** MediaPipe does not mirror anything. What you feed is what you get.
  - iOS front camera: buffers are **mirrored** by the plugin (`if captureDevice.position == .front { connection.isVideoMirrored = true }`, `DefaultCamera.swift`). The gallery: "iOS and macOS mirror the preview and the buffers together".
  - Android front camera: buffers are **not mirrored**. Only the preview is (`previewIsMirrored` returns true for Android front).
  - Consequences for us: the **sign of yaw and roll is opposite on iOS vs Android**, and `eyeBlinkLeft`/`Right` swap. `classifyFace` uses `yaw.abs()`, so that is harmless today, but any left/right logic or logged yaw sign is platform-dependent. Pitch is unaffected. The face models work equally well on mirrored input.

## 3. Running mode, timestamps, threads, delegate

### Running mode

- README: "for a camera, create it with `RunningMode.liveStream` and call its live stream method". "Video mode processes every frame, in order … Use it for frames that do not run away from you, such as a decoded video file."
- `liveStream` here is Google's LIVE_STREAM emulated on the VIDEO graph, with a flow limiter in front (`runner/live_stream.dart`): "one frame in flight and one queued … a newer frame replaces the queued one". "Tracking and smoothing are the same as in video mode, and a frame that runs gets the result video mode would give it."
- The gallery creates every live task with `RunningMode.liveStream`, submits **every** camera frame, and wraps the conversion in `VisionImage.deferred` so dropped frames are never converted:

```dart
final frame = VisionImage.deferred(() {
  final converted = visionImageFromCamera(image);
  ...
  return converted;
});
task.submit(frame, timestamp, rotationDegrees: rotation);
```

- Our `video` mode with our own `_busy` + 333 ms throttle is functionally equivalent to liveStream at 3 Hz. **The mode is not the problem.** What matters for VIDEO/LIVE_STREAM:
  - Tracking: after a detection, the next frame's face region comes from the previous frame's landmarks, and the face detector reruns only when the landmark model's presence score drops below `minFacePresenceConfidence`. Smoothing applies only at `numFaces == 1` (`options.dart`: "Google's video smoothing applies only at 1").
  - At 3 Hz the head can move a lot in 333 ms, so the tracked region is stale more often. That typically costs a frame (presence drops, then detection reruns), and can produce a low-quality frame first.
  - **Changing rotation or frame size inside one VIDEO graph (our probe) breaks the tracking assumption.** The carried region and the smoothing filter refer to the other orientation.
  - Option: if we stay at about 3 Hz and keep any orientation search, `RunningMode.image` (independent detection every frame, no smoothing or tracking state) is more predictable. Option: a higher submit rate (10 to 15 fps) in liveStream with `deferred` gives tracking what it was designed for, at some battery cost.

### Timestamps

- They must be strictly increasing milliseconds, and are reserved even if the frame fails or is dropped (`checks.dart`, `face_landmarker.dart` docs). The gallery and README sample:

```dart
final timestamp = math.max(_timestampOffset + _clock.elapsedMilliseconds, _lastTimestamp + 1);
```

  Our `Stopwatch` + `_lastStamp + 1` does exactly that. ✔

### Threads / isolates

- `FaceLandmarker` doc: "Google's native runtime serves it on a worker isolate on Android, iOS…". `create` "opens Google's task off the calling isolate". BGRA→RGBA packing (`packVisionPixels` / `copyBgraToRgba`, a word-at-a-time swizzle) runs inside the worker request.
- What runs on *our* calling (UI) isolate:
  - our `uprightRgb` per-pixel loop, which has a `switch` per pixel plus YUV math on Android;
  - `VisionImage.fromPixels`, which copies the buffer once (`Uint8List.fromList(pixels)`).
  - At 352×288 this is a few ms in release. It is much slower in debug/JIT builds, and it scales linearly if we raise resolution (640×480 = 3× the pixels).
- The gallery notes: "Android's YUV conversion takes about as long as inference on a slow phone, so only the frames the task runs pay for it." It also converts on the calling isolate, but only for frames that actually run.

### Delegate

- The gallery defaults to CPU, deliberately (`live_camera_controller_native.dart`):

  > CPU by default, deliberately. Metal wins on back-to-back frames but loses at camera cadence, because it goes cold in the ~30 ms between them. … at 33 ms spacing 9.03 CPU vs 10.80 GPU.

  At our 333 ms spacing this effect is larger.
- iOS GPU (Metal) for Face Landmarker was tested only on an iPhone 15 Pro. README: "iPads were not tested."
- Android: Face Landmarker is listed with a GPU path (`VISION_TASKS_STATUS.md`), but there is GPU variability across vendors. Emulators and 32-bit devices are CPU only.
- 0.6.1 CHANGELOG: with `cpuNumThreads` null, Google's mobile default is "half the cores, from 1 to 4".
- **Recommendation:** CPU, default threads.

## 4. Known issues and limitations relevant to us

- **Model:** `VisionModels.faceLandmarker` is Google's `face_landmarker.task`: the short-range BlazeFace detector (128×128 input, intended for faces within about 2 m of a selfie camera) plus the 478-landmark mesh and the blendshape model. Small faces in a large, wide-angle frame are its weak spot. The whole frame is downscaled to 128 px for detection.
- **Resolution:** `ResolutionPreset.low` = `cif352x288` on iOS (`DefaultCamera.swift` `case .low: … .cif352x288`) and roughly 320×240 on Android.
  - iPad front cameras are ultra-wide, so a child about 50 to 70 cm away has a face only around 15 to 25% of frame width. That is about 50 to 80 px, upsampled into the landmark crop.
  - Landmarks, the matrix and especially blendshapes (eye blink, look-down) get noisy. ML Kit "fast" with `minFaceSize: 0.15` was more forgiving for *presence* and coarse Euler angles.
  - Gallery: `ResolutionPreset.medium`.
- **Tracking semantics** (`FaceLandmarkerOptions`, defaults 0.5 / 0.5 / 0.5):
  - `minFaceDetectionConfidence`: the threshold of the BlazeFace detector, which runs on the first frame and whenever tracking is lost (every frame in IMAGE mode).
  - `minFacePresenceConfidence`: the landmark model's own "is there a face in this crop" score. In VIDEO/LIVE_STREAM, if it falls below this value, the face is dropped and the detector reruns next frame. A partial face (child bent over the page, only forehead or hair visible) can keep a presence score above 0.5 for a while, so VIDEO mode can **carry a stale or low-quality face** that IMAGE mode would not have re-detected.
  - `minTrackingConfidence`: the threshold for accepting the previous frame's region as the tracked face (Google: "minimum confidence score for the face tracking to be considered successful"; below it, detection reruns).
  - Raising presence/tracking confidence (for example to 0.6 to 0.7) makes stale faces drop sooner. Lowering detection confidence (for example to 0.4) helps small faces. These need on-device testing.
- **`numFaces: 1`:** the first or most confident detection is then tracked, which may be a parent in the background. ML Kit's path chose the largest face. With `numFaces > 1` smoothing is disabled.
- **GPU:** iPad untested. Metal goes cold at camera cadence (above).
- **Holistic only:** needs a fixed frame size per VIDEO graph (gallery `FixedFrameSizeLiveTask`). This is a reminder that VIDEO graphs assume a stable stream, and our probe violates that.
- **CHANGELOG 0.1.0 – 0.7.0:** nothing specific about iPad, small faces or Face Landmarker tracking. There are no open GitHub issues on these topics.

## 5. Bugs and risky choices in our code, with fixes

### A. iOS rotation is wrong (critical) — `camera_face_sensor.dart` `_defaultRotation`

```dart
if (Platform.isIOS) return camera.sensorOrientation;   // always 90 (hard-coded by camera_avfoundation)
```

iOS stream frames are already upright for the device orientation (and mirrored). We rotate them 90° → face sideways → roll ≈ ±90° → `maxRoll` rejects → ~2 s miss streak → probe cycles until it hits offset 270 (= net 0). After 30 misses (10 s, e.g. child leaves or bends down) the offset is dropped and the cycle restarts. ML Kit hid much of this: it had no roll filter, and the probe let it lock on.

Fix: use the gallery's rule, and lock capture orientation so iOS frames are deterministic even when the tablet sits nearly flat:

```dart
// after controller.initialize():
if (Platform.isIOS) {
  // Make AVFoundation rotate stream buffers to the UI orientation, not to UIDevice
  // (which reports faceUp/unknown when the tablet is propped nearly flat).
  await controller.lockCaptureOrientation(currentUiDeviceOrientation(context));
}

int uprightRotation(CameraImage image, CameraController c, CameraDescription cam) {
  final o = c.value.lockedCaptureOrientation ?? c.value.deviceOrientation;
  if (Platform.isIOS) {
    final portrait = o == DeviceOrientation.portraitUp || o == DeviceOrientation.portraitDown;
    // Buffers are already upright; only an old/unrotated landscape buffer in portrait needs a turn.
    return (portrait && image.width > image.height) ? 90 : 0; // verify 90 vs 270 once with a snapshot
  }
  final device = const {DeviceOrientation.portraitUp: 0, DeviceOrientation.landscapeLeft: 90,
      DeviceOrientation.portraitDown: 180, DeviceOrientation.landscapeRight: 270}[o]!;
  return cam.lensDirection == CameraLensDirection.front
      ? (cam.sensorOrientation + device) % 360
      : (cam.sensorOrientation - device + 360) % 360;
}
```

Quick check: test mode's `thumbnailJpeg(image, _lastRotation)` uses the same rotation. On iOS today those thumbnails should come out sideways or rotated, and after the fix they must be upright.

### B. The orientation probe pollutes the VIDEO graph (high)

`_pickRotation` changes rotation and frame shape between consecutive `detectForVideo` calls on the same task. The tracked region and landmark smoothing from the previous orientation are applied to the new one.

Fix options (pick one):

- Once A is fixed, **remove the probe** on iOS. On Android, keep it only as a last resort.
- Run the probe with a *separate* `RunningMode.image` task (no tracking state), and only switch the VIDEO task's rotation when the probe wins.
- Or `dispose()` and recreate the VIDEO task whenever the rotation changes:

```dart
if (rotation != _taskRotation) {
  await _task.dispose();
  _task = await FaceLandmarker.create(_options);   // fresh tracking state
  _taskRotation = rotation;
}
```

### C. `maxRoll` rejection doubles as an orientation detector (medium)

`if (roll.abs() > maxRoll) return const FaceSample.none();` discards real faces with a big head tilt. Kids often rest a cheek on a hand or arm while writing. It also feeds the probe's miss streak.

Fix: once rotation is computed deterministically, don't drop the face. Report it with roll, and let the classifier treat a large roll as "not looking" or "lying down" if needed. Keep the 90° check only as a diagnostic: log it when `|roll - 90k| < 20` persists, which indicates a rotation bug.

### D. Resolution too low for iPad ultra-wide front cameras (high)

Fix: `ResolutionPreset.medium` (640×480 iOS), as in the gallery. Consider `high` on iPad only if faces remain under about 120 px wide. Log `box.w * frameWidth` (face width in pixels) in test-mode records so this can be checked on real devices. Use together with fix E so the extra pixels don't land on the UI isolate.

### E. Pixel conversion on the UI isolate, with redundant copies (medium)

`uprightRgb` remaps every pixel in Dart on the UI isolate. Then `VisionImage.fromPixels` copies it again.

Fix:

- iOS: no conversion at all. With rotation 0 (fix A):

```dart
final p = image.planes.single;
final vi = VisionImage.fromPixels(
  pixels: p.bytes, width: image.width, height: image.height,
  bytesPerRow: p.bytesPerRow, format: VisionPixelFormat.bgra); // swizzled on the worker isolate
await task.detectForVideo(vi, timestampMilliseconds: ts);       // rotationDegrees: 0
```

  If a non-zero rotation is ever needed on iOS, pass `rotationDegrees: r` and apply fix F, rather than remapping in Dart.
- Android: run `uprightRgb` (NV21 → RGB + rotate) in a long-lived helper isolate (`Isolate.run` per frame is acceptable at 3 Hz; the NV21 plane is a single `Uint8List`, so sending it is one copy). Or convert without rotation, using the gallery's `yuv420ToRgba` / a straight NV21 → RGB conversion, and pass `rotationDegrees` + fix F. If moving to liveStream, wrap the conversion in `VisionImage.deferred`.

### F. If we pass `rotationDegrees`, de-rotate the matrix and box (required when used)

Landmarks and matrix stay in the input (sensor) frame. MediaPipe's metric space is x right, y up, camera looking down −z. Rotating the image θ clockwise maps metric (X, Y) → Rz(−θ)·(X, Y). So:

```dart
/// m: column-major 4x4 from MediaPipe; theta: the rotationDegrees we passed (clockwise).
List<double> uprightMatrix(List<double> m, int theta) {
  final t = -theta * math.pi / 180, c = math.cos(t), s = math.sin(t);
  final out = List<double>.of(m);
  for (var col = 0; col < 4; col++) {          // R_up = Rz(-theta) * M  (rows 0 and 1 change)
    final r0 = m[col * 4 + 0], r1 = m[col * 4 + 1];
    out[col * 4 + 0] = c * r0 - s * r1;
    out[col * 4 + 1] = s * r0 + c * r1;
  }
  return out;
}
// Landmarks (normalized, input frame) -> upright, same as gallery PreviewTransform.map:
// 90: (1 - y, x)   180: (1 - x, 1 - y)   270: (y, 1 - x)
```

**Write a unit or device test:** feed an upright face image with rotation 0, then the same image pre-rotated 90° counter-clockwise with `rotationDegrees: 90`. Yaw, pitch and roll from `uprightMatrix` must match within a few degrees. If roll differs by 180°, flip the sign of `t`.

### G. Euler extraction: correct, but check the conventions (low)

- `Matrix.data` is column-major (`value_types.dart`: "A matrix in column-major order, as Google's C API lays it out"; guide: "`data` holds the values column by column"). So `m[2]=R20, m[6]=R21, m[10]=R22, m[1]=R10, m[0]=R00`. Our ZYX extraction `pitch = -atan2(R21,R22)`, `yaw = atan2(-R20, hypot(R21,R22))`, `roll = atan2(R10,R00)` is the standard decomposition. ✔
- The matrix may carry a uniform scale, which cancels in the atan2/hypot ratios. ✔
- **Caveats:**
  - The yaw and roll sign flips between iOS (mirrored) and Android (not mirrored).
  - The angles are the head pose relative to the *camera axes*. A tablet propped below eye level gives a large baseline pitch even when the child looks right at the screen.
  - MediaPipe's pitch and yaw are not on the same scale as ML Kit's `headEulerAngleX/Y`, so `maxYaw = 35`, `maxPitch = 30` were tuned for a different sensor.
  - **Fix:** collect a per-session baseline (median pitch and yaw over the first N seconds of "looking at the tablet" during placement), threshold on the deltas, and re-tune with test-mode logs.

### H. Blendshape and box semantics differ from ML Kit (medium)

- `leftEyeOpen = 1 - eyeBlinkLeft` is not a probability like ML Kit's. Blink scores rise when the eyelids drop while looking down at paper, and become noisy on small faces (D). Keep using `lookDown` to disambiguate, and recalibrate `closedBelow`.
- `box` now comes from the landmark extents, not ML Kit's detector box. It is tighter (no forehead/hair margin), so "too far / too close / off-centre" thresholds need re-tuning.

### I. `numFaces: 1` may lock onto the wrong person (low/medium)

ML Kit's path picked the largest face. With MediaPipe and `numFaces: 1`, a parent behind the child can be the tracked face.

Fix: `numFaces: 2` and pick the largest landmark box, accepting no smoothing. Or keep 1 and reject faces with a box width under about 0.12 (similar to ML Kit's `minFaceSize: 0.15`) so the detector re-searches.

### J. Tracking thresholds left at defaults; stale faces (medium)

Fix (tune on device): `minFacePresenceConfidence: 0.6–0.7` so a half-visible head is dropped sooner, `minTrackingConfidence: 0.6`, and `minFaceDetectionConfidence: 0.4` for small or far faces. Alternatively use `RunningMode.image` at 3 Hz: no stale-track carry-over, at a small extra cost per frame (the detector runs every time).

### K. Silent failures (low)

`_onImage` swallows every exception (`catch (_) {}`). A `TaskException` from the native task, or the `ArgumentError`/`StateError` checks, would make every frame "no face" with no trace, and that would feed the probe.

Fix: log the first failure in each run (and count failures in diagnostics). If the task reports a failure, recreate it.

### L. Delegate (OK as is)

CPU and the default thread count match the gallery's deliberate choice. Don't switch to GPU for a 3 Hz cadence. iPad Metal is untested upstream.

---

## Recommended order of work

1. Fix A (iOS rotation + `lockCaptureOrientation`), and verify with test-mode thumbnails on iPad and iPhone in portrait and landscape.
2. Fix B (remove or isolate the probe) and C (stop dropping faces on roll).
3. Fix D + E (`ResolutionPreset.medium`, BGRA pass-through on iOS, Android conversion off the UI isolate).
4. Recalibrate thresholds with a per-session baseline (G, H), then tune J and I using test-mode logs from real devices.
