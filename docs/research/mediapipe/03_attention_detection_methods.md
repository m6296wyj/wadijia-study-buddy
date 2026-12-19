# 03 — Attention detection from one front camera (MediaPipe), for kids doing paper homework

Status: research notes, 2026-12. No app code was changed.
Scope: how published systems, open-source projects and industry protocols judge "on task" from a single camera, and what that means for `lib/features/study/study_watcher.dart` + `lib/features/focus/camera/face_engine.dart`.

---

## 0. TL;DR

* Almost every working system is the same recipe: **head pose (yaw/pitch) + eye closure + face presence**, thresholded **relative to a per-user baseline**, then **integrated over time** (sustained-duration + cumulative-in-window rules). Our state machine already has this shape; the gaps are in *what reference frame the numbers live in* and *which cues are allowed to vote*.
* Nobody has a validated solution for "looking down at paper". All e-learning/proctoring work assumes on-task = looking at the screen; driver monitoring treats looking down as distraction. Our use case inverts both, so **the baseline must be learned from the child actually writing** (guided calibration is the cheapest big win).
* Eye-closure cues are the weakest link when the head is down: the upper lid physiologically follows downward gaze, and EAR / blendshape `eyeBlink` are viewpoint-dependent. Treat "sleepy" as a low-confidence, multi-cue alert for kids.
* Realistic accuracy: ~80–85% agreement with human labels for coarse head-direction states in children; engagement *level* classification in the wild is ~55–65%. Design for gentle, neutral feedback and long windows, not per-frame truth.
* Hand Landmarker: cheap enough (~17 ms/frame CPU on Pixel 6) but **low expected value** with a propped tablet's front camera — the writing hand is often out of frame or foreshortened, and there is no validated "writing vs idle from 21 hand landmarks" method. Pose Landmarker (shoulders present?) and the device accelerometer (did the tablet move / point at the ceiling?) are better-value extra signals.

---

## 1. Signals and thresholds used by working systems

### 1.1 Head pose

| Source | Signal | Threshold / mapping | Notes |
|---|---|---|---|
| Vonage/MediaPipe attention demo (after IEEE Access "Attention Span Prediction Using Head-Pose Estimation With Deep Neural Networks") | pitch from landmarks 10↔152 (y,z), yaw from 33↔263 (x,z) via `atan2` | per-angle score: <10° → 2; 10–30° → linear ramp 2→1; ≥30° → 0; attention = yaw_score × pitch_score | Simple, screen-centric. https://developer.vonage.com/en/blog/attention-detection-with-vonage-video-api |
| CloudThat MediaPipe+YOLOv8 proctoring | Face Mesh pitch/yaw/roll + normalized iris displacement | flag if |yaw| or |pitch| > 40°, iris displacement > 0.4 | Tuned to cut false positives; no validation data. https://www.cloudthat.com/resources/blog/building-an-intelligent-proctoring-system-with-mediapipe-and-yolov8 |
| Affectiva/Smart Eye attention (2025) | gaze projected to screen; head yaw/pitch as fallback when gaze quality low; **both normalized by subtracting per-recording mean** | thresholds "tuned on gazing dataset" (not published) | Shows the per-user baseline idea is standard. https://arxiv.org/html/2504.06237v1 |
| Head-pose attention in children 2–7 (robot therapy, IJACSA 2025) | dlib + MediaPipe → solvePnP → 5 classes (forward/down/up/left/right/no face) | — | **82% head-direction accuracy** vs. annotation on children. https://thesai.org/Downloads/Volume16No10/Paper_68-Evaluating_Head_Pose_Estimation_for_Assessing_Visual_Attention_in_Children.pdf |
| FocusGuard (MediaPipe, open source) | 17 per-frame features (yaw, pitch, roll, gaze offset, EAR, MAR, PERCLOS, blink rate, yawn) → XGBoost/MLP | learned; 95.9% acc. on a 9-person random split (likely optimistic, frames from the same people) | Optional 9-dot calibration; centre dot = baseline gaze offset. https://huggingface.co/spaces/FocusGuard/final/blob/main/README.md |

Takeaways for us:
* Fixed screen-centred bands (10/30/40°) don't transfer; **baseline-relative deltas of ~10–20° in yaw and ~10–15° in pitch** are the common working range. Ours (15° yaw, 10° pitch-up) is in line.
* Known weakness: MediaPipe face landmarks degrade beyond ~45° rotation (community reports), which matches our observation that the face disappears at ~50–60° yaw.

### 1.2 Gaze from iris landmarks
* With 478 landmarks (iris refinement) the usual feature is the iris centre position between the eye corners (horizontal ratio) and between the lids (vertical ratio), or MediaPipe blendshapes `eyeLook{In,Out,Up,Down}{Left,Right}`.
* Practitioners report eye-only signals are noisy: a MediaPipeUnityPlugin issue reports iris-derived eye pitch/roll "too variable to be reliable with any calibration" (https://github.com/homuler/MediaPipeUnityPlugin/issues/1030). FocusGuard added a separate CNN gaze model (L2CS-Net) because landmark gaze missed eye-only shifts.
* **Vertical iris gaze is the least reliable component** and is exactly the one that matters for paper vs. screen. Use it only as a *supporting* vote (e.g. "eyes are lowered, so a low eye-openness is not a closure"), never as the primary on-task signal.

### 1.3 Eye closure: EAR / blendshapes / PERCLOS
* EAR thresholds in practice: 0.2–0.3 with ≥3 consecutive frames (dlib tutorial uses 0.3/3, many MediaPipe projects 0.25/3, PeerJ used 0.2). Adaptive per-user thresholds clearly beat fixed ones (MDPI Algorithms 2023). https://pyimagesearch.com/2017/04/24/eye-blink-detection-opencv-python-dlib/ , https://peerj.com/articles/cs-943 , https://mdpi.com/1999-4893/16/2/86/xml , https://huggingface.co/spaces/Guru-25/driver/blob/main/utils/ear_utils.py
* PERCLOS: proportion of time in **1 minute** with eyes ≥80% closed (P80); FHWA validated it against vigilance lapses. Individual differences are large; vision PERCLOS is sensitive to lighting, occlusion, camera placement; reviews say it is not sufficient alone. https://rosap.ntl.bts.gov/view/dot/113 , https://imotions.com/blog/learning/research-fundamentals/best-drowsiness-metrics/
* Affectiva: eye closure must last **>2 s** to count as drowsy, and closures during smiling/cheek raise are excluded (smile narrows the eyes). https://arxiv.org/html/2504.06237v1
* "Blinking Beyond EAR" (2025): EAR is viewpoint-dependent; a 3D eyelid-angle (ELA) from MediaPipe 3D lid landmarks varies less with head rotation; closed = ELA < 20°; errors still grow mostly with **vertical** rotation. https://arxiv.org/html/2511.19519v1

### 1.4 Blink rate
* Children's spontaneous blink rate drops sharply during focused visual tasks (≈7–9/min; one study 20.8→8.9/min within a minute of phone gaming in 6–15-year-olds; reading lower still). It is an engagement *correlate*, too noisy per child to drive alerts; at best a session-level statistic. https://pmc.ncbi.nlm.nih.gov/articles/PMC9169596 , https://cambridge.org/core/journals/canadian-journal-of-neurological-sciences/article/spontaneous-blink-rates-in-children-during-different-types-of-eye-movements/663093C41D970EABBDF0F7562C332038

### 1.5 Face presence
* Affectiva flags "unattended" after >1 s no face — and only **27%** of those flags were truly unattended; the rest were extreme off-screen angles (31.5%), cropped/dark faces (16.4%), hand/object occlusion (13.7%), motion (8.2%). Face loss is ambiguous evidence; our "what was the head doing just before loss" heuristic is the right idea.

### 1.6 Temporal integration (industry reference)
* Euro NCAP driver monitoring: **long distraction** = single glance away ≥3 s; **VATS** (visual attention time-sharing) = cumulative ~10 s away within 30 s. System must report when it cannot monitor (we already copy these ideas). https://cdn.euroncap.com/media/83736/euro-ncap-protocol-safe-driving-driver-engagement-v09.pdf , https://seeingmachines.com/wp-content/uploads/2026/01/Lite-Paper_European-NCAP-Driver-State-Monitoring-Protocols-Prevalence-of-Distraction-in-Naturalistic-Driving.pdf
* Single-frame decisions produce most false positives in proctoring; temporal pattern rules reduce them (AutoOEP and IntelliGaze preprints). https://arxiv.org/html/2509.10887v1
* Common smoothing stack: median/EMA on angles (0.5–2 s) → per-frame state with **hysteresis** (enter at T, exit at T−Δ) → sustained-duration and cumulative-in-window rules → refractory/quiet period after an alert. We have all but explicit hysteresis.

---

## 2. "Looking down at paper looks like eyes closed" and "camera below the face"

### 2.1 Why it happens
* Physiology: the upper lid follows vertical gaze; the palpebral fissure narrows in downgaze (healthy-subject study, −30°…+30°). https://pmc.ncbi.nlm.nih.gov/articles/PMC5513921 , https://www.medschool.lsuhsc.edu/Ophthalmology/docs/Eyelid%20Retraction.pdf
* Geometry: with the camera below/in front, a head pitched down toward the paper shows the camera the upper lids and lashes; EAR and `eyeBlink` both rise. Blend-shape regressors couple blink and look-down (same issue reported in avatar rigs). No paper quantifies or solves it for our setup.
* Industry answer: a patent (US 11144756, Seeing Machines-style) distinguishes "glance down" vs "eye closure" using **head pitch dynamics** around the candidate closure: a glance comes with a pitch change; a closure/microsleep does not (or comes with a slow nod). https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/11144756

### 2.2 What to do
1. **Never let eye closure vote "sleepy" while the head is in the learned writing band.** Writing band = calibrated writing pitch ± k·spread. (We do something similar, but partly via an absolute `lookingDownPitch = -15°`, see 2.3.)
2. **Normalize eye openness by the child's own writing-posture openness**: record `eyeBlink` (or EAR) distribution while they write during calibration; count "closed" only if `eyeBlink > max(0.8, p95_writing + 0.1)`. A head-down child whose lids are at 0.6 is then not "closed".
3. **Use the look-down vs blink ratio**: when `eyeLookDown` is high the lid drop is gaze-driven. We already gate on `eyeLookDown ≥ 0.35`; make it relative to calibration too.
4. **Sleepy needs a second cue** for kids: e.g. closure *and* (head pitch drifting below writing band with a slow nod / face roll > 30° = head on arm / face very low in frame), or closure outside the writing band. PERCLOS alone → only a soft, neutral status, not a spoken alert.
5. Prefer the 3D eyelid-angle idea (ELA, from MediaPipe 3D lid landmarks) over 2D EAR if we ever compute our own closure metric.

### 2.3 Camera-below-face geometry and engine differences
* Head pose is reported relative to the camera. A tablet propped behind the paper has its optical axis tilted up toward the face; "writing" pitch is therefore some unknown negative angle that depends on stand angle, distance and the child's height. **Any absolute pitch threshold (our `lookingDownPitch = -15`) encodes one particular setup.** Use only deltas from the learned baseline.
* Off-axis bias: when the face is not in the image centre (common: face in the top part of a portrait frame), the camera-to-face ray is itself tilted, and appearance-based angles (ML Kit Euler angles, solvePnP with a guessed camera matrix) absorb part of that tilt. The fix used in the literature is to subtract the ray angle (camera→face centre) from the estimated angles, or rectify the face. https://sites.duke.edu/dkusmiip/files/2022/11/TMM_202201_HeadPose.pdf , https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/7336296
  With MediaPipe's facial transformation matrix the translation column (m[12], m[13], m[14]) gives the face position in cm in camera space, so ray angles are `rayPitch = atan2(ty, -tz)`, `rayYaw = atan2(tx, -tz)` (signs to verify on device). MediaPipe's geometry pipeline assumes a fixed vertical FOV (~63°), so its matrix angles are partly ray-corrected but wrong if the real FOV differs.
* **Likely contributor to "worse after switching to MediaPipe"**: ML Kit Euler angles and MediaPipe matrix angles do not share a reference frame or scale, but several constants were measured with ML Kit (comment: "低頭寫字約 -7～-15 度", `lookingDownPitch`, `maxPitchUp` rationale, `maxYaw` 22–52° turning range). Re-measure them from MediaPipe logs, or make everything relative to calibration so the engine's frame doesn't matter.
* Camera moved / pointing at ceiling: use the **device accelerometer/gravity vector** (free, exact) — big tilt change ⇒ "tablet moved" ⇒ pause + re-calibrate; tilt implausible for a propped tablet ⇒ `cantSee`. Plus a face-box sanity check (face size and position vs calibration; >40% size change ⇒ re-learn).

---

## 3. Accuracy evidence and failure modes; what's realistic for ages 6–12

* Children: head-direction (5 classes) from MediaPipe+dlib+PnP agreed with annotators **82%** (ages 2–7, robot camera). No validated MediaPipe head-pose error figures on children exist; the MediaPipe forum question on validity for ages 4–12 is unanswered. https://groups.google.com/g/mediapipe/search?q=mesh
* Engagement level in the wild (DAiSEE, 4 levels): ~46–58% baselines, ~64–69% best reported. Coarse binary "attending" models reach ~80–88% balanced on real data (Affectiva mobile G-mean 0.876, F1 0.77). https://arxiv.org/abs/1609.01885 , https://arxiv.org/html/2504.06237v1
* Generic webcam engagement with head pose + landmarks + EAR: ~72% (see survey results in https://repository.londonmet.ac.uk/10102/1/EDUCON%202025%20EngageSense.pdf).
* Common failure modes (all relevant to us):
  1. Face loss from extreme pose, darkness, cropping, hand-on-face/occlusion (pencil at mouth, hand on cheek while thinking).
  2. Looking down / note-taking flagged as distraction or closure (proctoring literature; inverted for us).
  3. Smiles / squints read as eye closure (Affectiva excludes AU6/AU12).
  4. Mirrored input swaps left/right blendshapes (MediaPipe docs).
  5. Camera moved during session invalidates baseline.
  6. Thinking behaviour (looking up/away briefly) is normal on-task behaviour → false alerts; kids fidget far more than adults, and younger kids have shorter attention spans (IJACSA paper).
* Realistic target for 6–12-year-olds with one propped camera: **~80–85% minute-level agreement** for {writing, away/looking around, not present}; "sleepy" materially lower. Optimize for precision of spoken alerts (few false nags), accept missed short distractions.

---

## 4. Is Hand Landmarker worth it?

* Cost: Hand Landmarker (full) **17.1 ms CPU / 12.3 ms GPU per frame on Pixel 6** (official benchmark); in VIDEO mode it tracks and skips palm detection between frames. https://developers.google.com/edge/mediapipe/solutions/vision/hand_landmarker/index . At 2–3 Hz alongside Face Landmarker that's affordable even on mid-range devices. Pose (BlazePose Lite) ~20 ms on Pixel 3 GPU (old solution docs). https://github.com/google-ai-edge/mediapipe/blob/master/docs/solutions/pose.md
* Evidence for writing detection: the only camera-based "writing vs other hand activity" work (AOLME, UNM) uses hand-region **video 3D-CNNs**, not landmarks, and notes subtle hand motion makes writing vs unrelated hand movement hard; pen-up/down from top-view video tops out at F2≈0.48. https://arxiv.org/html/2403.01281v1 , https://estrella.unm.edu/Long-term_Human_Video_Activity_Quantification_of_Student_Participation.pdf , https://arxiv.org/html/2606.02342 . No validated "pen grip from 21 landmarks" classifier exists publicly.
* Practical problems in our geometry: a tablet front camera aimed at the face frequently doesn't see the paper/hand at the tablet's base; when visible, a pen-holding hand is foreshortened and partly occluded by the pen/paper, which hurts palm detection.
* Verdict: **not worth it as a primary signal now.** If added, use it only as a weak positive vote ("hand present in lower frame and moving small amounts ⇒ probably writing ⇒ extend grace for head-down/face-loss"). A cheaper equivalent is **frame-difference motion energy in the bottom band of the frame** (no model). Do a 1-day spike first: log how often a hand is even detected during real homework sessions before investing.
* Better-value extra signal: **Pose Landmarker lite at ~2 Hz** — shoulders/nose visible ⇒ child still seated even when the face is lost (head very low, turned away); nothing ⇒ really left. This directly fixes the most ambiguous transition in our state machine.

---

## 5. Recommended design for our app (ranked by benefit / effort)

### R1. Guided 15–20 s calibration at session start (high benefit, low effort)
"小幫手先認識你：請寫一下你的名字 (10 s)… 看一下平板 (3 s)."
* Writing phase → `basePitch`, `baseYaw` = median; spreads `sPitch`, `sYaw` = MAD×1.48 (floor 2°); `blinkWrite_p95`, `lookDownWrite_median`; face box size/centre; accelerometer gravity vector.
* Screen phase → `screenPitch`, `screenYaw` (lets us later tell "watching the tablet" from "writing", and sanity-checks the geometry: if |screenPitch − basePitch| < 6°, warn that the tablet is too close to the paper's line of sight and up/down judgements will be weak).
* Keep the current passive learning as a fallback and for slow drift (EMA with only "writing" frames, as now).

### R2. Everything baseline-relative, with hysteresis (high, low)
* `dYaw = |yaw − baseYaw|`, `dPitch = pitch − basePitch` on 1–1.5 s medians (keep).
* lookingAround: enter `dYaw > max(15°, 4·sYaw)`, exit `< 0.7×` that.
* headUp: enter `dPitch > max(10°, 4·sPitch)`, exit `< 0.7×`.
* writing band: `dPitch ≤ max(6°, 3·sPitch)` and `dYaw ≤ enter threshold`.
* Remove the absolute `lookingDownPitch = -15` (or use it only before calibration exists).
* Optional off-axis correction from the matrix translation (Section 2.3) so moving in the frame doesn't change angles.

### R3. Re-tune constants from MediaPipe logs (high, low)
Log per frame (already have test logs): yaw, pitch, eyeBlink L/R, eyeLookDown L/R, box, translation. Have 3–5 kids do scripted 1-min segments (write / look up thinking / turn to sibling / look at tablet / leave). Set thresholds from those distributions; then keep the current temporal limits (15 s look-around, 20 s head-up, 30 s left, cumulative 30 s in 60 s) which are already more lenient than Euro NCAP (3 s / 10-in-30) — appropriate for kids.

### R4. Sleepy = two-cue, conservative (medium, low)
* closed frame := `eyeBlink > max(0.8, blinkWrite_p95 + 0.1)` AND `eyeLookDown < lookDownWrite_median` AND not in writing band AND not smiling (`mouthSmile` < 0.5).
* Alert only if closed ≥ 10 s cumulative in 15 s, **or** PERCLOS(60 s) ≥ 0.3 **plus** a second cue (pitch sagging below band by > 10° / |roll| > 30° / face center dropping). Otherwise show neutral "累了嗎?" status only.

### R5. Presence & camera validity (high, low–medium)
* Accelerometer: gravity vector change > 10° from calibration ⇒ "tablet moved" ⇒ pause judgements, quick re-calibration prompt; pitch of device implausible (lying flat / facing ceiling) ⇒ `cantSee`, never "studying".
* Face sanity: box size outside 0.6–1.6× calibration or centre moved > 25% of frame for > 5 s without the head-pose explaining it ⇒ re-learn.
* Face-loss grace (headDown) only granted if, at loss, `dPitch` was in/below the writing band **and** (Pose: shoulders still visible, or bottom-band motion present). Otherwise count toward leftSeat.

### R6. Pose Landmarker lite at 2 Hz (medium, medium)
Seated = nose or both shoulders visible with visibility > 0.5. Use for leftSeat vs headDown vs turnedAway disambiguation when face is lost. Run only while face is missing to save CPU.

### R7. Performance hygiene (medium, low)
`uprightRgb` converts every pixel in Dart at full camera resolution before MediaPipe; downscale (e.g. take every 2nd/3rd pixel to ~320–480 px long side) in the same loop. Face Landmarker needs only ~192–256 px face crops. Run analysis at 3–5 Hz; that is plenty for 10–30 s rules and keeps the tablet cool over a 30–60 min homework session.

### R8. Hand Landmarker / motion energy (low–medium, medium)
Only after R1–R6, and only if logs show the hand is in frame in most real setups. Use as a positive vote extending writing grace, never as a negative signal (no hand ≠ not studying: reading, thinking).

### What not to do
* No per-frame alerts; no single-cue sleepy alerts; no screen-centric thresholds borrowed from proctoring (they'd flag every second of real writing).
* Don't train a classifier (FocusGuard-style) until we have labelled child data; random-split accuracies like 95% don't survive new users.

---

## Sources
* MediaPipe Face Landmarker guide — https://developers.google.com/edge/mediapipe/solutions/vision/face_landmarker
* MediaPipe Hand Landmarker guide (Pixel 6 latency) — https://developers.google.com/edge/mediapipe/solutions/vision/hand_landmarker/index
* MediaPipe Pose (legacy, latency) — https://github.com/google-ai-edge/mediapipe/blob/master/docs/solutions/pose.md
* Affectiva/Smart Eye, attention & engagement from face (2025) — https://arxiv.org/html/2504.06237v1
* Head pose for visual attention in children (IJACSA 2025) — https://thesai.org/Downloads/Volume16No10/Paper_68-Evaluating_Head_Pose_Estimation_for_Assessing_Visual_Attention_in_Children.pdf
* FocusGuard (MediaPipe focus detector) — https://huggingface.co/spaces/FocusGuard/final/blob/main/README.md
* Vonage attention detection with MediaPipe — https://developer.vonage.com/en/blog/attention-detection-with-vonage-video-api
* CloudThat MediaPipe proctoring — https://www.cloudthat.com/resources/blog/building-an-intelligent-proctoring-system-with-mediapipe-and-yolov8
* AutoOEP online proctoring — https://arxiv.org/html/2509.10887v1
* PERCLOS validation (FHWA) — https://rosap.ntl.bts.gov/view/dot/113 ; iMotions overview — https://imotions.com/blog/learning/research-fundamentals/best-drowsiness-metrics/
* EAR blink detection — https://pyimagesearch.com/2017/04/24/eye-blink-detection-opencv-python-dlib/ ; PeerJ adjusted EAR — https://peerj.com/articles/cs-943 ; adaptive EAR (MDPI Algorithms 2023) — https://mdpi.com/1999-4893/16/2/86/xml ; MediaPipe EAR example — https://huggingface.co/spaces/Guru-25/driver/blob/main/utils/ear_utils.py
* Blinking Beyond EAR / eyelid angle (2025) — https://arxiv.org/html/2511.19519v1
* Glance vs eye-closure patent — https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/11144756
* Lid–gaze coordination — https://pmc.ncbi.nlm.nih.gov/articles/PMC5513921 ; https://www.medschool.lsuhsc.edu/Ophthalmology/docs/Eyelid%20Retraction.pdf
* Euro NCAP driver engagement protocol — https://cdn.euroncap.com/media/83736/euro-ncap-protocol-safe-driving-driver-engagement-v09.pdf ; Seeing Machines summary — https://seeingmachines.com/wp-content/uploads/2026/01/Lite-Paper_European-NCAP-Driver-State-Monitoring-Protocols-Prevalence-of-Distraction-in-Naturalistic-Driving.pdf
* Perspective-corrected head pose (IEEE TMM 2022) — https://sites.duke.edu/dkusmiip/files/2022/11/TMM_202201_HeadPose.pdf ; position-independent pose patent — https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/7336296
* Children blink rates — https://pmc.ncbi.nlm.nih.gov/articles/PMC9169596 ; https://cambridge.org/core/journals/canadian-journal-of-neurological-sciences/article/spontaneous-blink-rates-in-children-during-different-types-of-eye-movements/663093C41D970EABBDF0F7562C332038
* DAiSEE — https://arxiv.org/abs/1609.01885 ; EngageSense — https://repository.londonmet.ac.uk/10102/1/EDUCON%202025%20EngageSense.pdf
* Writing/typing detection in classroom video (AOLME) — https://arxiv.org/html/2403.01281v1 ; https://estrella.unm.edu/Long-term_Human_Video_Activity_Quantification_of_Student_Participation.pdf ; pen-up detection from video — https://arxiv.org/html/2606.02342
* MediaPipeUnityPlugin iris variability issue — https://github.com/homuler/MediaPipeUnityPlugin/issues/1030
* MediaPipe forum (children validity question) — https://groups.google.com/g/mediapipe/search?q=mesh
