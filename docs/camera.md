# A face and a virtual camera

Stand draws a small animated robot face with a public name, role and accent colour. The same renderer
is used by the face preview and the native macOS camera extension. It runs locally and makes no
additional model calls.

Choose **Show face** in the panel to open the public window. It can be shared in a meeting even when
Stand is attending a discussion without presentation pages. The private operator panel, brief,
transcripts and notes are never used as a camera image.

## Use Stand Camera

In an appropriately signed app installed in Applications, choose **Camera → Enable Stand Camera**.
Complete the camera-extension approval macOS requests, then select **Stand Camera** as the camera in
the meeting app. Screen sharing remains separate, so the face can stay in the video tile while
documents are shared. Voice still uses Stand's existing audio path; the virtual camera supplies video.

The camera belongs to the meeting connection that selects it. An employee on its own computer can
join with its own account and use its face in its own participant tile. This feature does not create
accounts, join calls automatically, change microphones or install an audio device.

Choose **Camera → Remove Stand Camera** to request removal through macOS. Quitting Stand makes the
camera show an offline face after its short heartbeat expires; it never leaves a talking mouth
running indefinitely. It produces frames only while an application is consuming the camera stream.

## Employee identity

Standalone mode shows Stand. In Synthetics-connected mode, the employee's Floor `ready` response
supplies its name, role and optional `appearance`:

```json
{"v": 1, "style": "robot", "accent": "#8B5CF6"}
```

The employee home owns that configuration; use Synthetics' `appearance` CLI to inspect or change it.
Existing Floor versions without appearance metadata still connect with the default face. Unsupported
or malformed visual metadata falls back to that face without changing the employee's voice persona.
The connection can show a placeholder until the employee supplies its identity.

Only this bounded public visual state crosses to the camera process: name, role, appearance, activity
and mouth level. It receives no employee-home paths, arbitrary image URLs, source documents,
transcripts, private self notes or memories. Mouth motion follows the envelope of speech permitted
for playback, queued at playback speed, and clears on hush, interruption and session end.

## Build and verification

The app and extension build with SwiftPM. Local `build.sh` builds include an ad-hoc inspection
extension when camera signing is unavailable; the face preview works but camera activation is
refused. Distribution `package.sh` builds omit that unprovisioned extension, preserving ordinary
Stand signing and notarization. To require an activatable camera, set `STAND_CAMERA_REQUIRED=1`;
packaging then fails unless both camera profiles and a suitable signing identity are configured.
With both profiles configured, packaging signs the extension and host with the same Apple Team ID.
See `mac/scripts/camera-bundle.sh` for the signing inputs and entitlement checks.
Set `STAND_CAMERA_BUILD` to an increasing numeric bundle version when distributing camera updates
(the initial default is `1`); it is separate from the app's historical date stamp.

```sh
swift build --package-path mac
mac/.build/debug/AvatarChecks
mac/.build/debug/StandCamera --check
mac/.build/debug/Stand --probe synthetics --fixture-python /absolute/path/to/python3
python3 mac/scripts/check-synthetics.py --synthetics-source /path/to/synthetics
python3 mac/scripts/test-camera-bundle.py
```

The checks cover validation, audio timing, rendered pixels, protocol compatibility and the actual
camera frame-production path without installation, microphone access or provider calls. Actual
camera discovery and frames in a meeting app must be checked after a properly signed extension has
been activated. Successful compilation or frame generation alone does not prove that installation
or meeting delivery occurred.

After activation, run `Stand.app/Contents/MacOS/Stand --probe camera-output` from the signed app to
check discovery and receipt of three correctly formatted, increasing-timestamp camera frames.
This asks only for the normal camera permission if needed; it does not install the extension.
