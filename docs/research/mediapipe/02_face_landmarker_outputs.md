# MediaPipe Face Landmarker outputs: head pose, eye state, and presence

Research date: 2026-12-19. Applies to the MediaPipe Tasks Face Landmarker (`face_landmarker.task`: BlazeFace short-range, FaceMesh V2, Blendshape V2). We use it through `mediapipe_vision` 0.7.0, which wraps the MediaPipe **C API**.

Code reviewed: `lib/features/focus/camera/face_engine.dart` (`MediaPipeFaceEngine`, `sampleFromMediaPipe`).

> **TL;DR**
> 1. Our matrix indexing and Euler formulas are mathematically correct. Negative pitch means head down, and that sign is right. The pitch they produce, though, is measured **against the camera's axes**. It is not measured against gravity or against the line from the face to the camera. On a desk-propped tablet, the camera's tilt and the face's position in the frame add an offset of 10–30°. That offset explains the inconsistent numbers (+2.6° vs −25…−37° for the same "writing" behaviour).
> 2. MediaPipe assumes a 63° vertical FOV applied to the image's **long-or-vertical side** (whatever the frame height is). Wide front cameras, such as the iPad 12 MP ultra-wide with Center Stage, break this. When the face is off-centre, the error is 5–20° of pitch. Measuring head angles **relative to the face→camera line of sight** (using the translation column) cancels most of this error. Adding **device gravity** gives the true head flexion.
> 3. `eyeBlink*` is predicted **only from 2D landmark geometry** (146 points, x/y only). When the child looks down, the upper lid drops, and the model cannot tell that apart from a partial blink. So `eyeBlink` rising to 0.3–0.6 while writing is expected behaviour, not a bug. Do not use `1 − eyeBlink` alone as "eye open". Combine it with `eyeLookDown`, a landmark aperture normalised by iris size, per-child calibration, and duration (PERCLOS / closure longer than ~1 s).
> 4. In VIDEO mode, once a face is tracked (with `numFaces=1`), the face detector is **not run again**. Only the landmark model's presence score keeps the face alive, and that score is not exposed. Raise `minFacePresenceConfidence` to about 0.6–0.7. Add app-side sanity checks too: minimum inter-ocular pixels, the box inside the frame, and plausible pose.

---

## 1. The facial transformation matrix

### 1.1 What it is

- It is a 4×4 rigid transform **from the canonical face model to the runtime face** in a "metric 3D space". Units are centimetres, set by the canonical model's scale. Docs: "the face pose transformation matrix is – in fact – a linear map from the canonical face model into the runtime face landmark set" ([legacy face_mesh.md, Face Transform Module](https://github.com/google-ai-edge/mediapipe/blob/v0.10.14/docs/solutions/face_mesh.md)). Tasks guide: [Face landmarker guide](https://ai.google.dev/edge/mediapipe/solutions/vision/face_landmarker) (now redirects to developers.google.com/edge/mediapipe/...).
- It is estimated by a **weighted orthogonal Procrustes** fit. The fit compares the canonical landmarks with the runtime landmarks after those have been "unprojected" through a virtual perspective camera ([geometry_pipeline.cc](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_geometry/libs/geometry_pipeline.cc)). The matrix may contain a scale close to 1. Ratio-based Euler formulas (`atan2(a,b)`) are scale-invariant, so this does not matter for them.

### 1.2 Memory layout: column-major (our indexing is right)

- `MatrixDataProtoFromMatrix` copies Eigen storage, which is column-major. `MatrixData.layout` defaults to `COLUMN_MAJOR` ([matrix_data.proto](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/framework/formats/matrix_data.proto), [matrix.cc](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/framework/formats/matrix.cc)).
- The C API used by `mediapipe_vision` documents `MpMatrix.data` as "stored in a column-first layout" and `memcpy`s Eigen's data ([c/components/containers/matrix.h](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/c/components/containers/matrix.h), [matrix_converter.cc](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/c/components/containers/matrix_converter.cc)). The Java API says "flat column-major float array" ([FaceLandmarkerResult.java](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/java/com/google/mediapipe/tasks/vision/facelandmarker/FaceLandmarkerResult.java)).
- So `R(row, col) = m[col*4 + row]` and translation is `t = (m[12], m[13], m[14])`.
- **Cheap runtime self-check:** `m[14]` should be clearly negative (about −25 to −120 cm), while `m[3], m[7], m[11]` should be about 0 and `m[15]` = 1. If that is reversed, the data is row-major.

### 1.3 Coordinate systems

**Metric (camera) space.** It is "a right-handed orthonormal metric 3D coordinate space … a virtual perspective camera located at the space origin and pointed in the negative direction of the Z-axis" ([face_mesh.md](https://github.com/google-ai-edge/mediapipe/blob/v0.10.14/docs/solutions/face_mesh.md)). Concretely:

| axis | direction |
|---|---|
| +X | image right (in the frame we feed in, which is **not mirrored**) |
| +Y | image up (the pipeline flips y because the default origin is `TOP_LEFT_CORNER`; see [geometry_pipeline.cc `ProjectXY`](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_geometry/libs/geometry_pipeline.cc)) |
| +Z | from the scene toward the camera; faces are at **negative z** |

**Canonical face model** ([canonical_face_model.obj](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/modules/face_geometry/data/canonical_face_model.obj)), checked from vertices:
- +Y = up the face (forehead #10 at y = +8.26, chin #152 at y = −9.40).
- +Z = out of the face, toward the viewer (nose tip #1 has z = +7.48, the largest value).
- +X = the **subject's left** (#33, the subject's right outer eye corner, has x = −4.45; #263 has x = +4.45). In an unmirrored image that is image-right.
- Origin ≈ the centre of the head, about 7.5 cm behind the nose tip. Units are cm, scaled to an **adult** face.

A frontal face looking straight down the camera axis gives R ≈ I.

**Default virtual camera** ([face_geometry_from_landmarks_graph.cc](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_geometry/face_geometry_from_landmarks_graph.cc), lines ~69–75):
```
origin_point_location = TOP_LEFT_CORNER
vertical_fov_degrees   = 63.0
near_plane             = 1.0    // 1 cm
far_plane              = 10000  // 100 m
```
The horizontal extent comes from the **input image aspect ratio**: `width_at_near = frame_width * height_at_near / frame_height` ([geometry_pipeline.cc `PerspectiveCameraFrustum`](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_geometry/libs/geometry_pipeline.cc)). The 63° always applies to whatever is the image **height**. We rotate to upright portrait before inference, so on a portrait phone the 63° is applied to the long side. The Tasks API (C/Java/Swift/JS/Flutter) does **not** expose the `Environment` side packet. Only the C++ graph accepts it, so the FOV can't be changed from Flutter.

### 1.4 Euler extraction and signs

With `R = Rz(roll)·Ry(yaw)·Rx(pitch)` (ZYX):
```
R20 = -sin(yaw)              -> m[2]
R21 =  cos(yaw) sin(pitch)   -> m[6]
R22 =  cos(yaw) cos(pitch)   -> m[10]
R10 =  sin(roll) cos(yaw)    -> m[1]
R00 =  cos(roll) cos(yaw)    -> m[0]
pitch = atan2(R21, R22)     yaw = atan2(-R20, hypot(R21,R22))     roll = atan2(R10, R00)
```
Sign check: head nodding down is a positive rotation about +X, so the nose (+Z) goes to (0, −sinθ, cosθ) and `atan2(R21,R22) = +θ`. Our code negates it, so **our pitch < 0 = head down (nose pointing below the camera's optical axis)**. That is correct.
- `yaw > 0` means the nose points toward **image right** (unmirrored frame), which is the **subject turning to their own left**. If a frame were ever mirrored, yaw and roll would flip sign. Pitch would not.
- `roll > 0` is a rotation about +Z (toward the camera) taking +X toward +Y. In the image, the face rotates counter-clockwise.
- **Our formulas are correct.** An equivalent form that needs no decomposition, which I recommend (see §5), uses the face's forward vector `f = R·(0,0,1) = (m[8], m[9], m[10])`:
  `pitchCam = atan2(f.y, f.z)` (negative = nose below the optical axis) and `yawCam = atan2(f.x, f.z)`.
  At the angles we care about (under 45°) it agrees with the ZYX numbers to within a few degrees.

### 1.5 Why the numbers looked inconsistent

The matrix rotation is relative to the **camera's axes**. Three things shift it.

1. **Camera tilt (gravity).** A tablet on a stand leans back, so the front camera looks *up* by α (typically 10–30°). A child with a perfectly level head then reads `pitch ≈ +α` (head "up"), because a low camera sees under the chin. A child bowing 45° toward the paper reads about `−45° + α`. The iPad session (−25…−37° while writing) fits a bow of about 45–55° with α ≈ 20°.
2. **Face position in the frame (camera below the face).** The rotation is relative to the optical axis, not to the face→camera ray. A face high in the frame that looks straight *at* the camera reads as pitched down by the ray's elevation angle (≈17° at half-way to the top edge with a 63° FOV).
3. **FOV mismatch.** The pipeline unprojects with 63°. If the real camera is wider, the off-axis angle of a non-centred face is underestimated. The bias in camera-axis pitch/yaw is about `atan(v·tan(FOVtrue/2)) − atan(v·tan(31.5°))`, where `v` is the offset from the image centre (−1…1):

   | true vertical FOV | v=0.25 | v=0.5 | v=0.8 |
   |---|---|---|---|
   | 50° | −2° | −4° | −6° |
   | 63° (assumed) | 0 | 0 | 0 |
   | 75° | +2° | +4° | +5° |
   | 90° | +5° | +10° | +13° |
   | 105° (ultra-wide-ish) | +9° | +16° | +20° |

   Recent iPads (10th gen, Air/Pro M-series) have a 12 MP **ultra-wide** front camera, marketed at about 122° diagonal for Center Stage. The stream the `camera` plugin gets may be cropped, but the FOV is usually well above 63°. Phones are typically about 65–80° on the long side. Rotating the image (portrait vs landscape) changes which side gets 63°. So the same scene can give different pitch on a phone and on an iPad.
4. **Eyes vs head.** People first lower their **eyes** (up to about 25–30°) and only then their head. The single photo (pitch +2.6°, lookDown 0.56) is consistent with "writing using eye depression plus a camera at or below face height". It is not evidence of a wrong formula.
5. **Child faces.** The canonical model is an adult (eye-to-chin proportions, size). Expect a few degrees of constant pitch offset and a distance (`−m[14]`) that is overestimated for small faces. This is another reason for **per-session calibration**.

**Is the matrix reliable for pitch from a low camera?** It is *precise* (smooth, monotonic, low jitter), but *not accurate in absolute terms* for our setup. Use it **relative**: either relative to the line of sight (which cancels items 2 and 3 to first order, because R and t come from the same mis-specified camera), or relative to a per-child calibrated baseline, or after gravity compensation (item 1). Accuracy also degrades as the head turns beyond about 45° from the camera ray. BlazeFace (re)detection is specified only for pitch and roll up to 45° and yaw up to 90°. FaceMesh is "not suitable … looking away from the camera (more than 80°)" ([BlazeFace short-range card](https://huggingface.co/litert-community/MediaPipe-FaceLandmarker/blob/main/MediaPipe%20BlazeFace%20Model%20Card%20%28Short%20Range%29.pdf), [Face Mesh V2 card](https://huggingface.co/litert-community/MediaPipe-FaceLandmarker/blob/main/Model%20Card%20MediaPipe%20Face%20Mesh%20V2.pdf)). Pitch is also inherently less well-constrained than yaw from a monocular frontal view. It relies on the network's relative z and on vertical foreshortening.

---

## 2. Head-pose alternatives

| Method | Pros | Cons | Verdict for us |
|---|---|---|---|
| **Matrix + line-of-sight (LOS) correction** (§5.1) | Already computed. LOS-relative angles cancel most FOV/position error. No extra dependencies. | Still camera-relative unless gravity is added. Adult canonical model. | **Primary** |
| Matrix + device gravity (sensors_plus) | Gives true head flexion relative to the desk/world, which is what "bowed over paper" means. | Needs accelerometer axis mapping and a stable device. | **Add** for "looking down at paper" vs "looking at screen" robustness |
| solvePnP (OpenCV) with 6 landmarks (1 nose tip, 152 chin, 33/263 eye corners, 61/291 mouth corners) plus a 3D model and `f ≈ image width` ([example gist](https://gist.github.com/khalidmeister/ea292150905d748457d8f6c19ec095c3), [Medium walk-through](https://medium.com/@susanne.thierfelder/head-pose-estimation-with-mediapipe-and-opencv-in-javascript-c87980df3acb)) | You can pass the **true focal length** (from `AVCaptureDevice.activeFormat.videoFieldOfView` / Android `LENS_INFO_FOCAL_LENGTHS` + `SENSOR_INFO_PHYSICAL_SIZE`). | Basically the same algorithm as MediaPipe's weighted Procrustes but with fewer points (noisier). Needs OpenCV in Flutter (heavy) and platform channels for intrinsics. Ad hoc 3D models. | Not worth it. The LOS correction captures most of the benefit. |
| 2D landmark ratios (e.g. `(y_nose − y_eyeMid)/(y_chin − y_eyeMid)` in **pixel** coordinates; yaw from nose-x between the eye corners) | FOV-free, trivial, cheap. Good sanity check and fallback. | Depends on identity and expression (mouth open changes the chin). Needs calibration. Nonlinear. | **Secondary**: cross-check / ML Kit-parity fallback |

Note: landmarks are normalised by width and height separately. Convert to pixels (`x*W, y*H`) before any distance or ratio.

---

## 3. Blendshapes (eyes)

### 3.1 How they are produced

- The Blendshape V2 model ("MLP-Mixer") takes **146 2D landmarks (x, y only)** taken from the 478 mesh points. That includes the 10 iris points 468–477. It **does not see the image** ([face_blendshapes_graph.cc `kLandmarksSubsetIdxs`](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_landmarker/face_blendshapes_graph.cc); [Blendshape V2 model card](https://huggingface.co/litert-community/MediaPipe-FaceLandmarker/blob/main/Model%20Card%20Blendshape%20V2.pdf)). The card says it "encapsulates all necessary scale, rotation and translation normalizations". It was trained on synthetic GHUM renders with artist-designed blendshapes and has a reported MAD of about 0.2. It is intended for AR avatars and is "not intended for human life-critical decisions".
- Outputs: 52 scores in **[0, 1]**, plus `_neutral` at index 0. `*Left`/`*Right` refer to the **subject's** left and right, so mirroring the input swaps them ([guide](https://ai.google.dev/edge/mediapipe/solutions/vision/face_landmarker)).
- Semantics follow ARKit ([Apple ARFaceAnchor.BlendShapeLocation](https://developer.apple.com/documentation/arkit/arfaceanchor/blendshapelocation)):
  - `eyeBlinkL/R`: closure of the eyelids over the eye (0 open → 1 closed).
  - `eyeLookDownL/R`: "movement of the eyelids consistent with a downward gaze". Note that it describes **eyelids**, not the pupil.
  - `eyeLookUp`, `eyeLookIn` (toward the nose), `eyeLookOut`: likewise for the other directions.
  - `eyeSquintL/R`: contraction of the face around the eye (lower lid raised, cheek).
  - `eyeWideL/R`: widening of the eyelid opening (surprise).
- The scores are not calibrated probabilities. A neutral open-eyed face rarely gives exactly 0. `eyeBlink` around 0.05–0.25 is common at rest and varies by person and by head angle. Head turns are known to cause spurious activations ([old issue #2526](https://github.com/google/mediapipe/issues/2526)).

### 3.2 Why `eyeBlink` rises when looking down

When the eyes look down, the upper eyelid follows the eyeball down. This is the lid-gaze synergy, which is why ARKit has a separate "eyeLookDown = eyelid movement" shape. In 2D landmark space, points 159/145 come closer together exactly as in a partial blink. Our camera is also low, so a bowed head adds vertical foreshortening (the eye aperture scales with about cos of the off-axis angle). The 146-point input can't separate these causes. So `eyeBlink` of 0.3–0.6 together with `eyeLookDown` of 0.4–0.7 while writing is **expected**. Other trackers show the same coupling ([Character Creator report](https://reallusion.com/FeedBackTracker/Issue/Eyes-don-t-close-completely-when-looking-up)). I found no MediaPipe issue that documents a fix. Treat it as an inherent property.

### 3.3 Telling "eyes closed" from "looking down"

Signals, roughly from most to least useful:

1. **Lid aperture normalised by iris diameter (pixels).** The iris diameter is about 11.7 mm in everyone (children reach near-adult size early). It is horizontal, so it is not foreshortened by pitch.
   `aperture = |p159 − p145| / irisDiam_R` (subject's right eye) and `|p386 − p374| / irisDiam_L`. Use iris points 468 (centre) + 469–472 and 473 (centre) + 474–477. Take the diameter as the max distance between opposite iris points, or `2·mean(|centre − ring|)`. Indicative values (calibrate!): open, looking at screen ≈ 0.7–1.0; looking down at paper ≈ 0.35–0.6; closed < ~0.15–0.2. Iris points are always output even when the eye is closed. Their *positions* are still used for scale, which is fine.
2. **Classic 6-point EAR** (Soukupová & Čech): `EAR = (|p2−p6| + |p3−p5|) / (2|p1−p4|)`, with subject-right eye `[33,160,158,133,153,144]` and subject-left eye `[362,385,387,263,373,380]`. Typical MediaPipe values: open ≈ 0.25–0.35, closed threshold ≈ 0.18–0.22, **calibrated per user** ([DrowSafe/hackster](https://www.hackster.io/MohamedAliBedair/drowsafe-real-time-driver-drowsiness-detection-system-aeee70), [arXiv 2511.13618](https://arxiv.org/abs/2511.13618), [Blinking Beyond EAR, arXiv 2511.19519](https://arxiv.org/html/2511.19519v1), which argues fixed EAR thresholds fail across people and head poses). The 2-point version (159/145 over 33/133) is noisier. EAR also falls with downward gaze and with pitch, so it has the same confound as `eyeBlink`, only more transparent.
3. **Blendshape combination.** A "closed beyond what gaze explains" score:
   `closedExcess = eyeBlink − k·eyeLookDown` (k ≈ 0.6–0.9, fit from calibration), or better, a per-child 2D lookup: record `(eyeLookDown, eyeBlink)` during known-open writing and flag samples far above that curve.
4. **Temporal structure.** A normal blink lasts 100–400 ms. A microsleep or drowsy closure is > 500 ms–1 s. Writing produces frequent small lid and iris movements (saccades along a line) and head/hand motion. Real closure is **static**. PERCLOS (P80) is the fraction of time with closure ≥ 80% over a 60 s window; the commonly used alert threshold is > 15–20% (same sources).
5. **Head pose context.** Heavy closure while the head is upright or facing the screen is much more diagnostic than closure while the head is bowed. For the bowed-head case, require stronger and longer evidence.

---

## 4. Presence, confidence, stale/false faces, small faces

### 4.1 How VIDEO (stream) mode actually works

Source: [face_landmarker_graph.cc](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_landmarker/face_landmarker_graph.cc), [face_landmarker.cc](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_landmarker/face_landmarker.cc), [face_landmarks_detector_graph.cc](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_landmarker/face_landmarks_detector_graph.cc).

- `minFaceDetectionConfidence` sets the BlazeFace detector score threshold.
- `minFacePresenceConfidence` is passed to the landmark subgraph as its `min_detection_confidence`. It thresholds the FaceMesh **presence flag**. If the flag is below the threshold, the face is dropped.
- `minTrackingConfidence` is **only** the `min_similarity_threshold` (IoU-like) of `AssociationNormRectCalculator`. That calculator merges new detector rects with the previous frame's rects. It is not a landmark-quality score.
- The detector is **skipped** whenever the number of tracked faces from the previous frame is at least `numFaces` (`NormalizedRectVectorHasMinSizeCalculator`). With `numFaces=1` and a tracked face, **BlazeFace never runs again** until the presence check fails. The next ROI comes from the previous landmarks.
- Landmark smoothing (a one-euro filter, `min_cutoff 0.05`, `beta 80`) is applied only when `numFaces == 1` in stream mode.
- The presence **score** is not returned in `FaceLandmarkerResult` on any platform. You only see "face" or "no face".

Consequences:
- **Stale or false faces.** After acquisition, a hand, the top of the head when deeply bowed, or a face-like pattern can keep a mesh alive if FaceMesh's presence stays ≥ threshold. Nothing re-validates it with the detector. The mesh then follows texture, and the pose and blendshapes become garbage.
- **Reacquisition** needs BlazeFace, which needs a fairly frontal face (pitch/roll ≤ 45°), a face box at least about **20% of the image sides**, and a range up to about **2 m**. It takes 128×128 input ([BlazeFace short-range card](https://huggingface.co/litert-community/MediaPipe-FaceLandmarker/blob/main/MediaPipe%20BlazeFace%20Model%20Card%20%28Short%20Range%29.pdf)). A deeply bowed head that loses tracking may not be re-detected until the child looks up.
- FaceMesh V2 takes a 256×256 crop with a 25% margin. Its card warns against faces "too far away … can't be rescaled to model input … without quality degradation" ([Face Mesh V2 card](https://huggingface.co/litert-community/MediaPipe-FaceLandmarker/blob/main/Model%20Card%20MediaPipe%20Face%20Mesh%20V2.pdf); older text says 192×192, which was V1). Its tracking-mode accuracy is about 2–3% IOD MAE.
- Example: a child's face about 13 cm wide at 60 cm from an ultra-wide iPad camera (horizontal coverage about 1.4 m) is only about **9% of the frame width**. That is below BlazeFace's 20% design point, so first detection may be flaky. **Crop or zoom digitally** to the upper-centre region before inference, or use a narrower format. The FaceLandmarker task does not accept an ROI; `NORM_RECT` is rotation-only.

### 4.2 Recommended settings

- `numFaces: 1`. This keeps smoothing and saves CPU. `numFaces: 2` would make BlazeFace run on every frame (re-validation and siblings in frame) but costs CPU and disables smoothing. Consider it only if false tracks are a real problem.
- `minFaceDetectionConfidence: 0.5–0.6`
- `minFacePresenceConfidence: 0.6–0.7`. Higher drops ghost meshes sooner. Too high (> 0.8) drops genuine deeply-bowed faces. Tune on recordings.
- `minTrackingConfidence: 0.5` (the default; it has little effect with `numFaces=1`).
- App-side validity gates (frame upright, pixel units):
  - inter-ocular distance (`|p33 − p263|`) ≥ about 30 px, and face box height ≥ about 12–15% of frame height;
  - ≥ 70% of the landmark box inside the frame;
  - `|roll| < 35–45°`;
  - `m[14]` in a plausible range (−20…−150 cm);
  - mesh not frozen. Zero landmark variance over more than 5 s while blendshapes stay constant is suspicious; real children micro-move.
  Any failure means `face unreliable` (not "away"). Debounce state changes over 1–2 s.
- **Periodic re-validation** if ghosts persist: every N seconds, run a cheap BlazeFace or ML Kit detection on the same frame, and if it finds no face near the mesh box, mark the sample unreliable. Recreating the landmarker task also resets tracking.

---

## 5. Concrete recommendations

### 5.1 Pose: line-of-sight-relative, plus optional gravity

```dart
// m: column-major 4x4 from MediaPipe (validate: m[14] < 0, m[3]≈m[7]≈m[11]≈0).
final fx = m[8], fy = m[9], fz = m[10];          // face forward (nose) dir, camera axes
final fn = sqrt(fx*fx + fy*fy + fz*fz);
final f = (fx/fn, fy/fn, fz/fn);
final tx = m[12], ty = m[13], tz = m[14];        // head centre, cm (tz < 0)
final tn = sqrt(tx*tx + ty*ty + tz*tz);
final d = (-tx/tn, -ty/tn, -tz/tn);              // unit vector face -> camera

// Camera-axis angles (what we have today, decomposition-free):
pitchCam = deg(atan2(f.y, f.z));   // <0 = nose below optical axis
yawCam   = deg(atan2(f.x, f.z));   // >0 = nose to image-right = subject's left

// Line-of-sight-relative (robust to FOV mismatch & face position):
pitchLos = deg(asin(f.y) - asin(d.y));          // <0 = looking below the camera
yawLos   = deg(atan2(f.x, f.z) - atan2(d.x, d.z));
offAxis  = deg(acos(dot(f, d)));                 // 0 = facing camera

// Optional true head flexion (needs accelerometer, portrait-upright frame):
// device axes: x right, y up (screen), z out of screen toward user.
// metric axes = (-x_dev, +y_dev, -z_dev)  (front camera, unmirrored frame).
// upDev = unit "up" in device axes (iOS CoreMotion: upDev = -gravity;
//          Android accelerometer at rest: upDev = accel/|accel|).
upMetric = (-upDev.x, upDev.y, -upDev.z);
// sanity: upright device -> ≈(0,1,0); leaning back -> z<0.
headElevation = deg(asin(dot(f, upMetric)));    // <0 = nose below horizontal
// For landscape frames, rotate (upDev.x, upDev.y) by the same rotation used in uprightRgb.
```

Interpreting this for our scenario (calibrate per child; the starting numbers below are guesses):
- **Looking at the screen:** `|pitchLos| < ~12°`, `|yawLos| < ~20°`. The screen centre sits a few degrees below or beside the lens.
- **Down at the paper (on task):** `pitchLos` about −15…−50°, and/or `headElevation` < about −20°, and/or `eyeLookDown` > about 0.35 with a modest `pitchLos`. Eyes-only downgaze is common, so OR these together.
- **Turned away:** `|yawLos| > 35–40°` sustained for more than 2–3 s, or the face is lost.
- **Looking up / away above the device:** `pitchLos > +15–20°` (or `eyeLookUp` > 0.4) sustained.
- **Calibration (recommended, about 5 s each, can be gamified):** "look at the star on screen" and "write your name on paper". Store per-child medians of `pitchLos`, `yawLos`, `eyeLookDown`, `eyeBlink` and the aperture ratio for both states. Thresholds then become midpoints or z-scores between the two clusters. Without explicit calibration, keep a rolling median of the "on-task" cluster.
- Keep the current `maxRoll` 55° rotation guard (with this approach it could even be 40–45°). Smooth the angles with an EMA or one-euro filter (about 300–500 ms) and use hysteresis.

### 5.2 Eye state

```dart
aperture(eyeUpper, eyeLower, irisPts) = dist(eyeUpper, eyeLower) / irisDiameter(irisPts) // pixel coords
apR = aperture(p159, p145, p468..472); apL = aperture(p386, p374, p473..477);
ap  = min-robust avg (use mean; if |apR-apL| large and |yawLos|>25°, trust the nearer eye)

blink = (eyeBlinkL + eyeBlinkR)/2; down = (eyeLookDownL + eyeLookDownR)/2;
closedExcess = blink - k*down                // k from calibration, default 0.75

// Per-frame closure estimate, relative to calibrated baselines:
openRef = calib.apScreen (looking at screen), downRef = calib.apWriting
ref = (pitchLos < -10 || down > 0.35) ? downRef : openRef
closure = clamp(1 - ap/ref, 0, 1)           // 0 open … 1 closed relative to current gaze context

eyesClosedFrame = closure > 0.8 && closedExcess > calib.closedExcessWriting + 0.25
                  (fallback without calibration: ap < 0.18 && blink > 0.6 && closedExcess > 0.3)
```

Then decide on time, never on a single frame:
- **Blink:** closed for less than 400 ms. Ignore it.
- **Long closure / microsleep:** closed continuously for **≥ 1.0–1.5 s**. For kids, use the longer value. With the head bowed, require ≥ 2 s and no head or hand motion. Landmark velocity can serve as a proxy.
- **Drowsiness:** PERCLOS (fraction of frames with closure ≥ 0.8) over 60 s > 0.15–0.2. Combine with slow head nods (pitch drifting down, then snapping back) and yawns (`jawOpen` > 0.6 for > 1.5 s).
- Report "eyes probably closed" only when the face-validity gates (§4.2) pass.

### 5.3 Fixes to the current `face_engine.dart` logic (no code changed)

1. The Euler formulas and indexing are correct; keep them. Add the `m[14] < 0` layout assertion, and log `t = m[12..14]` in diagnostics.
2. Compute and log `pitchLos`, `yawLos`, `offAxis`, and optionally `headElevation` with accelerometer data. Drive the "looking down / away" logic from these instead of the camera-axis `pitch`/`yaw`.
3. Stop mapping `leftEyeOpen = 1 − eyeBlinkLeft` directly into drowsiness decisions. Add the aperture/iris ratio and `closedExcess`, and gate on duration.
4. In `sampleFromMediaPipe`, landmarks are normalised. Multiply by frame width and height before any distance (EAR, IOD, iris). This means passing `frame.width/height` into the function.
5. Raise `minFacePresenceConfidence` to about 0.6–0.7, add the validity gates, and consider cropping to about the central 60–70% when the front camera is ultra-wide (iPad), so faces are ≥ 20% of the frame for BlazeFace.
6. Note that the `*Left` blendshapes are the subject's left. Our frames are unmirrored, so they stay correct. If a mirrored path is ever added, swap them and negate yaw and roll.

---

## Sources

- Face Landmarker guide (options, models, mirroring): https://ai.google.dev/edge/mediapipe/solutions/vision/face_landmarker (now redirects to https://developers.google.com/edge/mediapipe/solutions/vision/face_landmarker)
- Model bundle and cards: https://huggingface.co/litert-community/MediaPipe-FaceLandmarker
  - Blendshape V2 card: https://huggingface.co/litert-community/MediaPipe-FaceLandmarker/blob/main/Model%20Card%20Blendshape%20V2.pdf
  - Face Mesh V2 card: https://huggingface.co/litert-community/MediaPipe-FaceLandmarker/blob/main/Model%20Card%20MediaPipe%20Face%20Mesh%20V2.pdf
  - BlazeFace short-range card: https://huggingface.co/litert-community/MediaPipe-FaceLandmarker/blob/main/MediaPipe%20BlazeFace%20Model%20Card%20%28Short%20Range%29.pdf
- Metric 3D space / canonical model docs: https://github.com/google-ai-edge/mediapipe/blob/v0.10.14/docs/solutions/face_mesh.md ; blog https://developers.googleblog.com/en/mediapipe-3d-face-transform/
- Default camera (63°, near 1, far 10000, TOP_LEFT): https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_geometry/face_geometry_from_landmarks_graph.cc
- Environment proto: https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_geometry/proto/environment.proto
- Geometry pipeline (frustum from aspect ratio, unprojection, Procrustes): https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_geometry/libs/geometry_pipeline.cc
- Canonical face model: https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/modules/face_geometry/data/canonical_face_model.obj
- Matrix layout: https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/framework/formats/matrix_data.proto , https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/c/components/containers/matrix.h , https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/c/components/containers/matrix_converter.cc
- Tracking/presence/smoothing graph: https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_landmarker/face_landmarker_graph.cc , https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_landmarker/face_landmarks_detector_graph.cc , option mapping https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_landmarker/face_landmarker.cc
- Blendshape graph (146-landmark x/y input, names): https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/tasks/cc/vision/face_landmarker/face_blendshapes_graph.cc
- ARKit blendshape semantics: https://developer.apple.com/documentation/arkit/arfaceanchor/blendshapelocation
- Euler/rotation-order pitfalls: https://arxiv.org/abs/2403.18104
- Head-pose solvePnP examples: https://gist.github.com/khalidmeister/ea292150905d748457d8f6c19ec095c3 , https://medium.com/@susanne.thierfelder/head-pose-estimation-with-mediapipe-and-opencv-in-javascript-c87980df3acb
- EAR / PERCLOS with MediaPipe: https://arxiv.org/abs/2511.13618 , https://arxiv.org/html/2511.19519v1 , https://www.hackster.io/MohamedAliBedair/drowsafe-real-time-driver-drowsiness-detection-system-aeee70
- Eyelid/gaze coupling in other rigs: https://reallusion.com/FeedBackTracker/Issue/Eyes-don-t-close-completely-when-looking-up ; head-turn spurious blendshapes: https://github.com/google/mediapipe/issues/2526
- Plugin internals checked locally: `~/.pub-cache/hosted/pub.dev/mediapipe_vision-0.7.0/lib/src/io/native_face_landmarker.dart` (copies `MpMatrix.data` as-is; option defaults 0.5/0.5/0.5).

### Caveats
- The indicative thresholds (aperture ratios, `k`, pitch bands) are starting points derived from geometry and typical reports. They are not measured on children with this setup, so validate them on recorded sessions.
- The yaw/roll sign descriptions assume unmirrored input frames, which is what `uprightRgb` produces.
