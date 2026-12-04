# A face and a virtual camera

Stand draws an illustrated human face with a public name, role and accent colour. The three fixed
portraits have blinking, subtle movement and speech-driven mouths. Choose a portrait or the original
robot in the **Face** menu before a standalone meeting; Stand remembers that choice locally. The same
renderer is used by the face preview and the native macOS camera extension. It runs locally and makes
no additional model calls or requests to an animation service.

Choose **Show face** in the panel to open the public window. It can be shared in a meeting even when
Stand is attending a discussion without presentation pages. The private operator panel, brief,
transcripts and notes are never used as a camera image.

## Use Stand Camera

The **Camera** menu and its status line appear only in a Stand build that includes the camera.
Ordinary builds still offer the face preview and portrait choices.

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

Stand redraws the face only while the face window is open or a meeting app is taking Stand Camera's
frames. Only a build signed with the camera profiles looks for the camera: every 2 seconds it checks
whether a meeting app is using it, and sends the face only while one is. Other builds never search
for a camera.

## Employee identity

Standalone mode shows Stand. In Synthetics-connected mode, the employee's Floor `ready` response
supplies its name, role and optional `appearance`:

```json
{"v": 1, "style": "robot", "accent": "#8B5CF6"}
```

Illustrated portraits use a versioned appearance record:

```json
{"v": 2, "style": "human", "preset": "portrait-02", "accent": "#8B5CF6"}
```

The only portrait presets are `portrait-01`, `portrait-02` and `portrait-03`. The employee home owns
that configuration; use Synthetics' `appearance` CLI to inspect or change it, then reconnect. Stand's
portrait menu is disabled for a connected employee. New Synthetics defaults choose a stable human
portrait from the permanent employee ID. Existing saved robot appearances stay as they are.
Existing Floor versions without appearance metadata still connect with the original robot.
Unsupported or malformed visual metadata also falls back to the robot without changing the
employee's voice persona. The connection can show a placeholder until the employee supplies its identity.

The outer camera-state format remains version 1. Stand reads the running camera extension's `stav`
capability property before sending a human appearance. New extensions advertise appearance versions
1 and 2; older or unreadable extensions receive a version 1 robot with the same name, role, accent,
activity and mouth level. The camera status explains when an extension update is needed for a human
portrait. Updating the host alone does not update the already running camera extension.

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
The camera uses the team-prefixed App Group `TEAM.app.stand.camera`. The Apple developer portal
registers only `group.`-prefixed App Groups, so profiles made there for this group list no App
Groups at all; packaging accepts such profiles. A profile that lists App Groups but not this one
is refused.
Set `STAND_CAMERA_BUILD` to an increasing numeric bundle version when distributing camera updates
(this version defaults to `2`); it is separate from the app's historical date stamp. The bundle
version does not substitute for querying the capabilities of the running extension.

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

## Not checked

- Stand Camera has never been activated, has never delivered frames through macOS, and has never
  been used in a real call. The checks above run without installing it.
- Sharing the App Group between the app and the camera extension is unproven until the first
  activation, including with profiles that list no App Groups.
- Whether macOS reports Stand Camera as in use while a meeting app takes its frames is unproven;
  if it can't be read, a found camera is treated as in use.
- Any process on the Mac can set the name and role the camera shows. They are bounded public fields
  (name, role, appearance, activity, mouth level), never private data.
