#!/bin/bash
# Called by build.sh/package.sh, after app assembly and before the outer app is signed.
# Camera signing is deliberately explicit: ordinary Stand builds keep working without
# camera certificates/profiles. Local builds include an inspection extension, while
# distribution builds omit an unprovisioned camera so ordinary notarization keeps working.
# Both retain the face preview and refuse camera activation without a signed extension.
#
# Usage: camera-bundle.sh APP CAMERA_BINARY SIGNING_IDENTITY [--distribution]
# For an activatable camera, set both STAND_CAMERA_HOST_PROFILE and
# STAND_CAMERA_EXTENSION_PROFILE to Apple-issued .provisionprofile files for
# app.stand.mac / app.stand.mac.camera. Both are signed with the TEAM.app.stand.camera
# App Group. The Apple portal registers only group.-prefixed App Groups, so a profile
# that lists no application-groups at all is accepted for this team-prefixed group;
# a profile that lists groups must list this one (or a pattern matching it).
# The host profile also needs the System Extension capability. Release notarization
# remains the enclosing package.sh's responsibility. No installation occurs here.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="$1"; CAMERA_BINARY="$2"; IDENTITY="$3"
DISTRIBUTION=0
case "${4:-}" in
    "") ;;
    --distribution) DISTRIBUTION=1 ;;
    *) echo "Unknown camera bundle mode: $4" >&2; exit 1 ;;
esac
EXTENSION="$APP/Contents/Library/SystemExtensions/app.stand.mac.camera.systemextension"
HOST_PROFILE="${STAND_CAMERA_HOST_PROFILE:-}"
EXT_PROFILE="${STAND_CAMERA_EXTENSION_PROFILE:-}"
TEAM="${STAND_CAMERA_TEAM_ID:-}"
if [ -z "$TEAM" ]; then TEAM="$(echo "$IDENTITY" | sed -n 's/.*(\([A-Z0-9]*\))$/\1/p')"; fi
READY=0
if [ -n "$HOST_PROFILE" ] || [ -n "$EXT_PROFILE" ]; then
    [ -n "$HOST_PROFILE" ] && [ -n "$EXT_PROFILE" ] || {
        echo "Camera signing needs both STAND_CAMERA_HOST_PROFILE and STAND_CAMERA_EXTENSION_PROFILE." >&2; exit 1;
    }
    case "$IDENTITY" in
        "Developer ID Application:"*|"Apple Development:"*) ;;
        *) echo "Camera signing needs an Apple-issued Developer ID Application or Apple Development signing identity." >&2; exit 1 ;;
    esac
    [[ "$TEAM" =~ ^[A-Z0-9]{10}$ ]] || { echo "Camera signing needs STAND_CAMERA_TEAM_ID (the 10-character Apple Team ID)." >&2; exit 1; }
    READY=1
elif [ "${STAND_CAMERA_REQUIRED:-0}" = 1 ]; then
    echo "Camera activation requires both Apple-issued camera provisioning profiles and a signing identity." >&2
    exit 1
fi
EMBED=1
if [ "$DISTRIBUTION" = 1 ] && [ "$READY" = 0 ]; then EMBED=0; fi
mkdir -p "$APP/Contents/Resources"
if [ "$EMBED" = 1 ]; then
    [ -x "$CAMERA_BINARY" ] || { echo "Missing StandCamera executable: $CAMERA_BINARY" >&2; exit 1; }
    mkdir -p "$EXTENSION/Contents/MacOS"
    cp "$CAMERA_BINARY" "$EXTENSION/Contents/MacOS/StandCamera"
    cp Resources/StandCamera.Info.plist "$EXTENSION/Contents/Info.plist"
fi

# Generate entitlements without ever printing the profiles' contents or certificate data.
python3 - "$APP" "$EXTENSION" "$TEAM" "$READY" "$HOST_PROFILE" "$EXT_PROFILE" "$EMBED" <<'PY'
import fnmatch
import os
import re
import shutil
import pathlib
import plistlib
import subprocess
import sys

app, extension = map(pathlib.Path, sys.argv[1:3])
team, ready, host_profile, extension_profile, embed = sys.argv[3:]
ready = ready == "1"
embed = embed == "1"
group = (team if ready else "unsigned") + ".app.stand.camera"

def read(path):
    return plistlib.loads(path.read_bytes())

def write(path, value):
    path.write_bytes(plistlib.dumps(value, sort_keys=False))

def validate_profile(path, identifier, host=False):
    result = subprocess.run(["security", "cms", "-D", "-i", path], capture_output=True)
    if result.returncode:
        raise SystemExit("Camera provisioning profile could not be decoded: " + path)
    try:
        profile = plistlib.loads(result.stdout)
        entitlements = profile["Entitlements"]
        application = entitlements.get("com.apple.application-identifier", entitlements.get("application-identifier", ""))
        permitted_groups = entitlements.get("com.apple.security.application-groups", [])
        if team not in profile.get("TeamIdentifier", []):
            raise ValueError("Team ID does not match")
        if not fnmatch.fnmatchcase(team + "." + identifier, application):
            raise ValueError("bundle identifier does not match")
        # No listed groups: the team-prefixed group needs no portal registration.
        if permitted_groups and not any(fnmatch.fnmatchcase(group, allowed) for allowed in permitted_groups):
            raise ValueError("App Group is not granted")
        if host and entitlements.get("com.apple.developer.system-extension.install") is not True:
            raise ValueError("System Extension capability is not granted")
        import datetime
        expiry = profile.get("ExpirationDate")
        if expiry is not None and expiry <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
            raise ValueError("profile has expired")
    except (KeyError, ValueError, TypeError, plistlib.InvalidFileException) as error:
        raise SystemExit("Camera provisioning profile is unsuitable (" + str(error) + "): " + path)

host_entitlements = read(pathlib.Path("Resources/Stand.entitlements"))
camera_entitlements = read(pathlib.Path("Resources/StandCamera.entitlements"))
camera_entitlements["com.apple.security.application-groups"] = [group]
host_info = read(app / "Contents/Info.plist")
if embed:
    info = read(extension / "Contents/Info.plist")
    info["CMIOExtension"]["CMIOExtensionMachServiceName"] = group
    info["CFBundleShortVersionString"] = host_info["CFBundleShortVersionString"]
    # Increment STAND_CAMERA_BUILD when distributing an updated camera extension.
    camera_build = os.environ.get("STAND_CAMERA_BUILD", "2")
    if not re.fullmatch(r"[1-9][0-9]{0,3}(?:\.[0-9]{1,2}){0,2}", camera_build):
        raise SystemExit("STAND_CAMERA_BUILD must be a numeric bundle version such as 1 or 1.2.3")
    info["CFBundleVersion"] = camera_build
else:
    # A reused assembly directory must not retain an old ad-hoc camera or provisioning profile.
    if extension.is_symlink():
        extension.unlink()
    elif extension.exists():
        shutil.rmtree(extension)
    for stale in (app / "Contents/embedded.provisionprofile",
                  app / "Contents/Resources/StandCameraExtension.entitlements"):
        stale.unlink(missing_ok=True)
host_info["StandCameraActivationReady"] = ready
host_info["StandCameraIncluded"] = embed
host_info["NSSystemExtensionUsageDescription"] = "Stand Camera provides the employee's animated face as a selectable meeting camera."
host_info["NSCameraUsageDescription"] = "Stand verifies its virtual camera output when you run the camera output check."
if ready:
    validate_profile(host_profile, "app.stand.mac", host=True)
    validate_profile(extension_profile, "app.stand.mac.camera")
    host_entitlements["com.apple.developer.system-extension.install"] = True
    host_entitlements["com.apple.security.application-groups"] = [group]
    for value, identifier in ((host_entitlements, "app.stand.mac"), (camera_entitlements, "app.stand.mac.camera")):
        value["com.apple.developer.team-identifier"] = team
        value["com.apple.application-identifier"] = team + "." + identifier
    (app / "Contents/embedded.provisionprofile").write_bytes(pathlib.Path(host_profile).read_bytes())
    (extension / "Contents/embedded.provisionprofile").write_bytes(pathlib.Path(extension_profile).read_bytes())
if embed:
    write(extension / "Contents/Info.plist", info)
write(app / "Contents/Info.plist", host_info)
write(app / "Contents/Resources/StandCameraHost.entitlements", host_entitlements)
if embed:
    write(app / "Contents/Resources/StandCameraExtension.entitlements", camera_entitlements)
PY

if [ "$EMBED" = 0 ]; then
    echo "Camera omitted from distribution: no camera profiles configured. The face preview remains available."
    exit 0
fi
if [ "$READY" = 1 ]; then
    codesign --force --options runtime --timestamp \
        --entitlements "$APP/Contents/Resources/StandCameraExtension.entitlements" --sign "$IDENTITY" "$EXTENSION"
else
    codesign --force --entitlements "$APP/Contents/Resources/StandCameraExtension.entitlements" --sign - "$EXTENSION"
    echo "Camera bundled for inspection; activation needs Apple signing/profiles. The face preview works without them."
fi
codesign --verify --strict "$EXTENSION"
