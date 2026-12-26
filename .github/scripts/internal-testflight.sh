#!/bin/bash
set -euo pipefail
umask 077

work_dir="${RUNNER_TEMP:?}/funraid-testflight"
keychain="$work_dir/signing.keychain-db"
profile_dirs=(
    "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
    "$HOME/Library/MobileDevice/Provisioning Profiles"
)
archive="$work_dir/Funraid.xcarchive"
bundle_id=io.github.jasontfox.funraid
team_id=VKUX7MVU67

fail() {
    echo "::error::$*" >&2
    exit 1
}

build_number() {
    python3 -B - <<'PY'
import os
import re
import sys

run_number = os.environ.get("GITHUB_RUN_NUMBER", "")
if not re.fullmatch(r"[1-9][0-9]{0,18}", run_number) or int(run_number) + 1000 <= 1033:
    sys.exit("::error::The intended build must exceed the accepted build floor of 1033.")
print(int(run_number) + 1000)
PY
}

preflight() {
    local build xcode_version sdk_version
    build="$(build_number)"
    xcode_version="$(xcodebuild -version)"
    grep -Fxq 'Build version 27B52' <<< "$xcode_version" || fail "Expected Xcode build 27B52."
    sdk_version="$(xcrun --sdk iphoneos --show-sdk-version)"
    [[ "$sdk_version" == '27.2' ]] || fail "Expected iOS SDK 27.2."
    printf 'Intended internal TestFlight build %s\n' "$build"
}

archive_digest() {
    python3 -B - "$archive" <<'PY'
import hashlib
import json
import os
from pathlib import Path
import stat
import sys


def fail_walk(error):
    raise error


root = Path(sys.argv[1])
digest = hashlib.sha256()
try:
    if not stat.S_ISDIR(root.lstat().st_mode):
        raise ValueError
    entries = [
        (Path(directory) / name).relative_to(root).as_posix()
        for directory, directories, files in os.walk(root, onerror=fail_walk, followlinks=False)
        for name in directories + files
    ]
    for relative in sorted(entries):
        path = root / relative
        mode = path.lstat().st_mode
        if stat.S_ISDIR(mode):
            kind, value = "dir", ""
        elif stat.S_ISREG(mode):
            contents = hashlib.sha256()
            with path.open("rb") as stream:
                for block in iter(lambda: stream.read(1024 * 1024), b""):
                    contents.update(block)
            kind, value = "file", contents.hexdigest()
        elif stat.S_ISLNK(mode):
            kind, value = "link", os.readlink(path)
        else:
            raise ValueError
        record = json.dumps([relative, mode, kind, value], ensure_ascii=True, separators=(",", ":"))
        digest.update((record + "\n").encode("ascii"))
except (OSError, ValueError):
    sys.exit("::error::Could not verify the archive contents.")
print(digest.hexdigest())
PY
}

show_signing_errors() {
    python3 - "$work_dir" "$1" <<'PY'
import re
import sys
from pathlib import Path

work = Path(sys.argv[1])
certificate = (work / "certificate-name").read_text()
profile = (work / "profile-name").read_text()
errors = re.compile(
    r"\berror:|^security:|"
    r": (?:errSec\w+|code object is not signed|invalid signature|"
    r"a sealed resource|resource envelope|CSSMERR_)",
    re.IGNORECASE,
)
shown = set()
for line in (work / f"{sys.argv[2]}.log").read_text(errors="replace").splitlines():
    if not errors.search(line):
        continue
    for name, replacement in [(certificate, "[certificate]"), (profile, "[profile]")]:
        if name:
            line = re.sub(re.escape(name), replacement, line, flags=re.IGNORECASE)
    line = "".join(character for character in line if character.isprintable())[:500]
    if line not in shown:
        print(f"  {line}")
        shown.add(line)
        if len(shown) == 5:
            break
PY
}

run_private() {
    local stage="$1"
    shift
    local status codes=""
    "$@" >"$work_dir/$stage.log" 2>&1 && return 0
    status=$?
    case "$stage" in
        archive|verify-signature|extract-certificate|verify-profile)
            show_signing_errors "$stage" >&2 2>/dev/null || true
            ;;
        upload)
            codes="$(grep -Eo 'ITMS-[0-9]{5}' "$work_dir/$stage.log" | sort -u | paste -sd, - || true)"
            ;;
    esac
    fail "$stage failed (exit $status)${codes:+ with App Store Connect codes $codes}."
}

prepare() {
    : "${TESTFLIGHT_CERTIFICATE_BASE64:?Missing distribution certificate}"
    : "${TESTFLIGHT_CERTIFICATE_PASSWORD:?Missing certificate password}"
    : "${TESTFLIGHT_PROFILE_BASE64:?Missing App Store provisioning profile}"

    mkdir "$work_dir"
    printf '%s' "$TESTFLIGHT_CERTIFICATE_BASE64" | base64 -D > "$work_dir/signing.p12"
    printf '%s' "$TESTFLIGHT_PROFILE_BASE64" | base64 -D > "$work_dir/profile.mobileprovision"

    local password
    password="$(openssl rand -hex 32)"
    run_private keychain-create security create-keychain -p "$password" "$keychain"
    run_private keychain-unlock security unlock-keychain -p "$password" "$keychain"
    run_private keychain-settings security set-keychain-settings -lut 3600 "$keychain"
    run_private keychain-import security import "$work_dir/signing.p12" -k "$keychain" -f pkcs12 \
        -P "$TESTFLIGHT_CERTIFICATE_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security
    rm "$work_dir/signing.p12"
    run_private keychain-partition security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain"
    run_private keychain-search security list-keychains -d user -s "$keychain"
    run_private profile-decode security cms -D -i "$work_dir/profile.mobileprovision" -o "$work_dir/profile.plist"
    run_private identity security find-identity -v -p codesigning "$keychain"

    python3 - "$work_dir" "$bundle_id" "$team_id" <<'PY'
import hashlib
import plistlib
import re
import sys
from datetime import datetime, timezone
from pathlib import Path
from uuid import UUID

work, bundle, team = Path(sys.argv[1]), *sys.argv[2:]
profile = plistlib.loads((work / "profile.plist").read_bytes())
entitlements = profile["Entitlements"]
if (
    profile["TeamIdentifier"] != [team]
    or entitlements["application-identifier"] != f"{team}.{bundle}"
    or entitlements["com.apple.developer.team-identifier"] != team
    or entitlements.get("get-task-allow", False)
    or not entitlements.get("beta-reports-active", False)
    or "ProvisionedDevices" in profile
    or profile.get("ProvisionsAllDevices", False)
    or profile["ExpirationDate"] <= datetime.now(timezone.utc).replace(tzinfo=None)
):
    sys.exit("Expected a current App Store distribution profile for Funraid and its Apple team.")

identities = dict(re.findall(
    rf'(?m)^\s*\d+\) ([0-9A-F]{{40}}) "(Apple Distribution: [^"\n]+ \({team}\))"$',
    (work / "identity.log").read_text(),
))
profile_certificates = {
    hashlib.sha1(certificate).hexdigest().upper() for certificate in profile["DeveloperCertificates"]
}
matching = set(identities) & profile_certificates
if len(matching) != 1:
    sys.exit("Expected one valid Apple Distribution identity for the team that matches the profile.")

uuid = profile.get("UUID")
if not isinstance(uuid, str):
    sys.exit("Expected a valid provisioning profile UUID.")
try:
    uuid = str(UUID(uuid)).upper()
except ValueError:
    sys.exit("Expected a valid provisioning profile UUID.")
name = profile.get("Name")
if not isinstance(name, str) or not name.strip() or not name.isprintable():
    sys.exit("Expected a valid provisioning profile name.")

(work / "profile-uuid").write_text(uuid)
(work / "profile-name").write_text(name)
fingerprint = matching.pop()
(work / "certificate-sha1").write_text(fingerprint)
(work / "certificate-name").write_text(identities[fingerprint])
PY

    local profile_dir profile_path profile_uuid previous_profile_path=""
    profile_uuid="$(cat "$work_dir/profile-uuid")"
    for profile_dir in "${profile_dirs[@]}"; do
        mkdir -p "$profile_dir"
        profile_path="$(cd "$profile_dir" && pwd -P)/$profile_uuid.mobileprovision"
        [[ "$profile_path" != "$previous_profile_path" ]] || continue
        if [[ -e "$profile_path" || -L "$profile_path" ]]; then
            fail "A provisioning profile with the expected UUID is already installed."
        fi
        printf '%s\n' "$profile_path" >> "$work_dir/installed-profiles"
        cp "$work_dir/profile.mobileprovision" "$profile_path"
        previous_profile_path="$profile_path"
    done
}

verify_app() {
    local app="$1" expected_version="$2" expected_build="$3" profile_uuid="$4" fingerprint="$5"
    local plist="$app/Info.plist"
    [[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == "$bundle_id" ]] ||
        fail "Unexpected app bundle identifier."
    [[ "$(plutil -extract CFBundleShortVersionString raw "$plist")" == "$expected_version" ]] ||
        fail "Unexpected app marketing version."
    [[ "$(plutil -extract CFBundleVersion raw "$plist")" == "$expected_build" ]] ||
        fail "Unexpected app build number."
    [[ "$(plutil -extract ITSAppUsesNonExemptEncryption raw "$plist")" == false ]] ||
        fail "Unexpected app export compliance declaration."

    local verification
    verification="$(mktemp -d "$work_dir/verification.XXXXXXXX")"
    run_private verify-signature codesign --verify --deep --strict "$app"
    run_private extract-certificate codesign -d --extract-certificates="$verification/codesign-" "$app"
    [[ "$(shasum -a 1 "$verification/codesign-0" | awk '{print toupper($1)}')" == "$fingerprint" ]] ||
        fail "The app was signed with an unexpected certificate."
    run_private verify-profile security cms -D -i "$app/embedded.mobileprovision" -o "$verification/embedded.plist"
    python3 - "$work_dir" "$verification/embedded.plist" "$profile_uuid" "$fingerprint" "$bundle_id" "$team_id" <<'PY'
import hashlib
import plistlib
import sys
from pathlib import Path
from uuid import UUID
from xml.parsers.expat import ExpatError

work, embedded_path, expected_uuid, fingerprint, bundle, team = Path(sys.argv[1]), *sys.argv[2:]
try:
    embedded = plistlib.loads(Path(embedded_path).read_bytes())
except (OSError, ValueError, TypeError, OverflowError, ExpatError):
    sys.exit("::error::Could not read the embedded provisioning profile plist.")

embedded_uuid = embedded.get("UUID") if isinstance(embedded, dict) else None
if not isinstance(embedded_uuid, str):
    sys.exit("::error::The embedded provisioning profile has a missing or invalid UUID.")
try:
    embedded_uuid = UUID(embedded_uuid)
except ValueError:
    sys.exit("::error::The embedded provisioning profile has a missing or invalid UUID.")
try:
    expected_uuid = UUID(expected_uuid)
except ValueError:
    sys.exit("::error::The expected provisioning profile has an invalid UUID.")

if embedded_uuid != expected_uuid:
    entitlements = embedded.get("Entitlements")
    certificates = embedded.get("DeveloperCertificates")
    matches = {
        "profile name": embedded.get("Name") == (work / "profile-name").read_text(),
        "team": embedded.get("TeamIdentifier") == [team],
        "app identifier": isinstance(entitlements, dict)
        and entitlements.get("application-identifier") == f"{team}.{bundle}",
        "signing certificate association": isinstance(certificates, list)
        and any(
            isinstance(certificate, bytes) and hashlib.sha1(certificate).hexdigest().upper() == fingerprint
            for certificate in certificates
        ),
    }
    details = ", ".join(f"{field} {'matches' if match else 'differs'}" for field, match in matches.items())
    sys.exit(f"::error::The app contains an unexpected provisioning profile UUID ({details}).")
PY
}

verify_archive_app() (
    local products="$archive/Products" applications="$archive/Products/Applications"
    local app="$applications/Funraid.app"
    [[ -d "$archive" && ! -L "$archive" &&
       -d "$products" && ! -L "$products" &&
       -d "$applications" && ! -L "$applications" ]] ||
        fail "Expected ordinary archive product directories."
    shopt -s nullglob dotglob
    local apps=("$applications"/*.app)
    [[ "${apps[0]-}" == "$app" && "${#apps[@]}" -eq 1 && -d "$app" && ! -L "$app" ]] ||
        fail "Expected exactly one Funraid.app archive product."
    verify_app "$app" "$@"
)

build_archive() {
    local profile_uuid profile_name fingerprint certificate_name build version
    profile_uuid="$(cat "$work_dir/profile-uuid")"
    profile_name="$(cat "$work_dir/profile-name")"
    fingerprint="$(cat "$work_dir/certificate-sha1")"
    certificate_name="$(cat "$work_dir/certificate-name")"
    build="$(build_number)"
    local project=(-project Funraid.xcodeproj -scheme Funraid -configuration Release -destination 'generic/platform=iOS')

    xcodebuild "${project[@]}" -showBuildSettings -json > "$work_dir/build-settings.json" \
        2> "$work_dir/build-settings.log" || fail "Could not read Xcode build settings."
    version="$(python3 - "$work_dir/build-settings.json" <<'PYTHON'
import json
import sys

with open(sys.argv[1]) as settings:
    funraid = next(target for target in json.load(settings) if target["target"] == "Funraid")
    print(funraid["buildSettings"]["MARKETING_VERSION"])
PYTHON
    )"
    [[ "$version" == "${VERSION:?Missing release version}" ]] ||
        fail "The archive marketing version must match the tagged version."
    run_private archive xcodebuild "${project[@]}" -archivePath "$archive" \
        -derivedDataPath "$work_dir/DerivedData" archive \
        "CURRENT_PROJECT_VERSION=$build" "DEVELOPMENT_TEAM=$team_id" CODE_SIGN_STYLE=Manual \
        "CODE_SIGN_IDENTITY=$certificate_name" "PROVISIONING_PROFILE_SPECIFIER=$profile_name"
    verify_archive_app "$version" "$build" "$profile_uuid" "$fingerprint"

    python3 - "$work_dir" "$bundle_id" "$team_id" "$profile_name" "$fingerprint" <<'PY'
import plistlib
import sys
from pathlib import Path

work, bundle, team, profile, certificate = Path(sys.argv[1]), *sys.argv[2:]
with (work / "upload.plist").open("wb") as options:
    plistlib.dump({
        "destination": "upload",
        "method": "app-store-connect",
        "signingStyle": "manual",
        "signingCertificate": certificate,
        "teamID": team,
        "provisioningProfiles": {bundle: profile},
        "manageAppVersionAndBuildNumber": False,
        "testFlightInternalTestingOnly": True,
    }, options)
PY

    archive_digest > "$work_dir/archive.sha256"
    echo "Verified Funraid $version ($build) for internal TestFlight."
    printf 'Verified archive SHA-256 %s\n' "$(cat "$work_dir/archive.sha256")"
}

upload() {
    local build digest expected_digest
    build="$(build_number)"
    expected_digest="$(cat "$work_dir/archive.sha256")"
    digest="$(archive_digest)"
    [[ "$digest" == "$expected_digest" ]] || fail "The signed archive changed after verification."
    verify_archive_app "${VERSION:?Missing release version}" "$build" \
        "$(cat "$work_dir/profile-uuid")" "$(cat "$work_dir/certificate-sha1")"

    : "${APP_STORE_CONNECT_KEY_BASE64:?Missing App Store Connect API key}"
    : "${APP_STORE_CONNECT_KEY_ID:?Missing App Store Connect key ID}"
    : "${APP_STORE_CONNECT_ISSUER_ID:?Missing App Store Connect issuer ID}"
    [[ "$APP_STORE_CONNECT_KEY_ID" =~ ^[A-Z0-9]+$ ]] || fail "Invalid App Store Connect key ID."
    api_key="$work_dir/AuthKey_${APP_STORE_CONNECT_KEY_ID}.p8"
    trap 'rm -f -- "$api_key"' EXIT
    printf '%s' "$APP_STORE_CONNECT_KEY_BASE64" | base64 -D > "$api_key"

    run_private upload xcodebuild -exportArchive -archivePath "$archive" \
        -exportOptionsPlist "$work_dir/upload.plist" -exportPath "$work_dir/upload" \
        -allowProvisioningUpdates -authenticationKeyPath "$api_key" \
        -authenticationKeyID "$APP_STORE_CONNECT_KEY_ID" -authenticationKeyIssuerID "$APP_STORE_CONNECT_ISSUER_ID"
    echo "Uploaded Funraid to App Store Connect for internal TestFlight processing."
}

cleanup() {
    if [[ -f "$work_dir/installed-profiles" ]]; then
        local profile_path
        while IFS= read -r profile_path; do
            rm -f -- "$profile_path"
        done < "$work_dir/installed-profiles"
    fi
    if [[ -f "$keychain" ]]; then
        security delete-keychain "$keychain" >/dev/null 2>&1 || true
    fi
    rm -rf -- "$work_dir"
}

case "${1:-}" in
    preflight) preflight ;;
    prepare) prepare ;;
    archive) build_archive ;;
    upload) upload ;;
    cleanup) cleanup ;;
    *) fail "Expected preflight, prepare, archive, upload, or cleanup." ;;
esac
