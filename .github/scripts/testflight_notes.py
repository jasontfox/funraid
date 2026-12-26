"""Confirm the uploaded internal build and its en-US TestFlight notes."""

import base64
from contextlib import contextmanager
from datetime import datetime
from http.client import HTTPException
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import time
import unicodedata
from urllib import error, parse, request


BASE_URL = "https://api.appstoreconnect.apple.com/v1"
BUNDLE_ID = "io.github.jasontfox.funraid"
LOCALE = "en-US"
MAX_RESPONSE = 1024 * 1024
PENDING_INTERNAL_STATES = {
    "PROCESSING",
    "MISSING_EXPORT_COMPLIANCE",
    "READY_FOR_BETA_TESTING",
    "IN_EXPORT_COMPLIANCE_REVIEW",
}

# Ruby's OpenSSL returns a DER signature. ES256 uses the two 32-byte coordinates.
SIGN_TOKEN = """
require 'openssl'
require 'base64'
require 'json'

def encode(value)
  Base64.urlsafe_encode64(value, padding: false)
end

input = JSON.parse(STDIN.read)
key = OpenSSL::PKey.read(Base64.strict_decode64(input.fetch('key')))
abort unless key.is_a?(OpenSSL::PKey::EC) && key.private? &&
             key.group.curve_name == 'prime256v1'
now = Time.now.to_i
header = {alg: 'ES256', kid: input.fetch('kid'), typ: 'JWT'}
claims = {iss: input.fetch('issuer'), iat: now, exp: now + 300, aud: 'appstoreconnect-v1'}
message = [header, claims].map { |item| encode(JSON.generate(item)) }.join('.')
signature = OpenSSL::ASN1.decode(key.sign('SHA256', message))
raw = signature.value.map { |part| part.value.to_s(2).rjust(32, "\\x00") }.join
STDOUT.write(message + '.' + encode(raw))
"""


class VerificationError(Exception):
    """An error with a fixed, safe-to-log message."""


def make_token():
    try:
        credentials = {
            "key": "".join(os.environ["APP_STORE_CONNECT_KEY_BASE64"].split()),
            "kid": os.environ["APP_STORE_CONNECT_KEY_ID"],
            "issuer": os.environ["APP_STORE_CONNECT_ISSUER_ID"],
        }
        if not re.fullmatch(r"[A-Z0-9]+", credentials["kid"]):
            raise ValueError
        if not re.fullmatch(r"[0-9a-fA-F-]{36}", credentials["issuer"]):
            raise ValueError
        if not base64.b64decode(credentials["key"], validate=True):
            raise ValueError
        token = subprocess.run(
            ["ruby", "-e", SIGN_TOKEN],
            input=json.dumps(credentials),
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=10,
            check=True,
            env={key: value for key, value in os.environ.items()
                 if not key.startswith("APP_STORE_CONNECT_")},
        ).stdout
        if not re.fullmatch(r"[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+", token):
            raise ValueError
        return token
    except (KeyError, ValueError, OSError, subprocess.SubprocessError):
        raise VerificationError("App Store Connect token generation failed.") from None


class NoRedirect(request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


@contextmanager
def request_timeout(seconds):
    def expire(_signum, _frame):
        raise TimeoutError

    previous = signal.signal(signal.SIGALRM, expire)
    try:
        signal.setitimer(signal.ITIMER_REAL, seconds)
        yield
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)
        signal.signal(signal.SIGALRM, previous)


class Budget:
    def __init__(self, now=time.monotonic, sleep=time.sleep):
        self.now = now
        self.sleep = sleep
        self.deadline = now() + 1200

    def remaining(self):
        remaining = self.deadline - self.now()
        if remaining <= 0:
            raise VerificationError("Timed out waiting for TestFlight confirmation.")
        return remaining

    def poll(self):
        self.sleep(min(30, self.remaining()))
        self.remaining()


class Apple:
    def __init__(self, budget, token=make_token, opener=None, *, read_only=False):
        self.budget = budget
        self.token = token
        self.opener = opener or request.build_opener(NoRedirect)
        self.read_only = read_only

    def call(self, path, *, query=None, method="GET", data=None):
        if self.read_only and (method != "GET" or data is not None):
            raise VerificationError("Read-only App Store Connect transport requires GET without a body.")
        self.budget.remaining()
        bearer = self.token()
        url = BASE_URL + path
        if query:
            url += "?" + parse.urlencode(query)
        req = request.Request(
            url,
            data=None if data is None else json.dumps({"data": data}).encode("utf-8"),
            headers={
                "Authorization": "Bearer " + bearer,
                "Accept": "application/json",
                "Content-Type": "application/json",
            },
            method=method,
        )
        try:
            timeout = min(20, self.budget.remaining())
            with request_timeout(timeout), self.opener.open(req, timeout=timeout) as response:
                payload = response.read(MAX_RESPONSE + 1)
        except error.HTTPError as exc:
            exc.close()
            raise VerificationError("App Store Connect returned an HTTP error.") from None
        except (OSError, ValueError, HTTPException):
            raise VerificationError("App Store Connect request failed.") from None
        self.budget.remaining()
        if len(payload) > MAX_RESPONSE:
            raise VerificationError("App Store Connect response exceeded the size limit.")
        try:
            return json.loads(payload.decode("utf-8"), object_pairs_hook=unique_object)
        except (ValueError, RecursionError):
            raise VerificationError("Malformed App Store Connect JSON.") from None


def unique_object(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError
    return result


def invalid():
    return VerificationError("Malformed App Store Connect resource.")


def document(payload):
    if not isinstance(payload, dict) or "data" not in payload or "errors" in payload:
        raise invalid()
    links = payload.get("links", {})
    if not isinstance(links, dict):
        raise invalid()
    if links.get("next") not in (None, ""):
        raise VerificationError("App Store Connect pagination prevents confirmation.")
    return payload["data"]


def resource(item, kind):
    if (
        not isinstance(item, dict) or item.get("type") != kind
        or not isinstance(item.get("id"), str) or not item["id"]
        or any(ord(char) < 32 or 127 <= ord(char) <= 159
               or 0xD800 <= ord(char) <= 0xDFFF for char in item["id"])
    ):
        raise invalid()
    return item


def attributes(item):
    attrs = item.get("attributes")
    if not isinstance(attrs, dict):
        raise invalid()
    return attrs


def collection(payload, kind):
    items = document(payload)
    if not isinstance(items, list):
        raise invalid()
    result = [resource(item, kind) for item in items]
    if len({item["id"] for item in result}) != len(result):
        raise invalid()
    return result


def relationship(item, name, kind):
    relationships = item.get("relationships")
    if not isinstance(relationships, dict) or not isinstance(relationships.get(name), dict):
        raise invalid()
    return resource(relationships[name].get("data"), kind)["id"]


def path_id(value):
    # urllib always leaves unreserved characters intact, including dot segments.
    if value in (".", ".."):
        return value.replace(".", "%2E")
    return parse.quote(value, safe="")


def one(items, message, *, optional=False):
    if not items and optional:
        return None
    if len(items) != 1:
        raise VerificationError(message)
    return items[0]


def check_build(build, number, app_id):
    attrs = attributes(build)
    if attrs.get("version") != number or relationship(build, "app", "apps") != app_id:
        raise VerificationError("App Store Connect returned a different app or build number.")
    if attrs.get("expired") is not False or attrs.get("buildAudienceType") != "INTERNAL_ONLY":
        raise VerificationError("The build is expired or its internal-only audience is unverified.")
    if attrs.get("processingState") not in ("VALID", "PROCESSING"):
        raise VerificationError("The build processing state prevents confirmation.")
    return attrs


def upload_date(attrs):
    value = attrs.get("uploadedDate")
    try:
        if not isinstance(value, str):
            raise ValueError
        date = datetime.fromisoformat(value[:-1] + "+00:00" if value.endswith("Z") else value)
        if date.tzinfo is None:
            raise ValueError
        return date.isoformat()
    except ValueError:
        raise VerificationError("The build upload timestamp is invalid.") from None


def find_build(api, budget, app_id, version, number):
    filters = {
        "filter[app]": app_id,
        "filter[version]": number,
        "filter[preReleaseVersion.version]": version,
        "filter[preReleaseVersion.platform]": "IOS",
        "include": "app,preReleaseVersion",
    }
    pinned = None
    while True:
        build = one(collection(api.call("/builds", query=filters), "builds"),
                    "Ambiguous matching builds.", optional=True)
        if build is not None:
            attrs = check_build(build, number, app_id)
            if pinned is not None and pinned != build["id"]:
                raise VerificationError("The matching build changed during polling.")
            pinned = build["id"]
            path = "/builds/" + path_id(pinned)
            pre = resource(document(api.call(path + "/preReleaseVersion")), "preReleaseVersions")
            pre_attrs = attributes(pre)
            if (
                relationship(build, "preReleaseVersion", "preReleaseVersions") != pre["id"]
                or pre_attrs.get("version") != version or pre_attrs.get("platform") != "IOS"
            ):
                raise VerificationError("The build does not match the exact iOS version.")
            if attrs["processingState"] == "VALID":
                return build, upload_date(attrs)
        budget.poll()


def find_us_localization(api, path):
    items = collection(api.call(path + "/betaBuildLocalizations"), "betaBuildLocalizations")
    matches = []
    for item in items:
        locale = attributes(item).get("locale")
        if not isinstance(locale, str) or not locale:
            raise invalid()
        if locale == LOCALE:
            matches.append(item)
    return one(matches, "Ambiguous en-US TestFlight notes.", optional=True)


def localization_notes(item):
    notes = attributes(item).get("whatsNew")
    if notes is not None and not isinstance(notes, str):
        raise invalid()
    return notes


def confirm_notes(api, path, build_id, notes):
    localization = find_us_localization(api, path)
    if localization is None:
        response = api.call("/betaBuildLocalizations", method="POST", data={
            "type": "betaBuildLocalizations",
            "attributes": {"locale": LOCALE, "whatsNew": notes},
            "relationships": {"build": {"data": {"type": "builds", "id": build_id}}},
        })
    elif localization_notes(localization) != notes:
        response = api.call("/betaBuildLocalizations/" + path_id(localization["id"]),
                            method="PATCH", data={
                                "type": "betaBuildLocalizations",
                                "id": localization["id"],
                                "attributes": {"whatsNew": notes},
                            })
    else:
        return
    written = resource(document(response), "betaBuildLocalizations")
    readback = find_us_localization(api, path)
    if (
        readback is None or readback["id"] != written["id"]
        or (localization is not None and readback["id"] != localization["id"])
        or localization_notes(readback) != notes
    ):
        raise VerificationError("The en-US TestFlight notes readback did not match.")


@contextmanager
def availability_stage(name):
    try:
        yield
    except VerificationError as exc:
        raise VerificationError(f"{name}: {exc}") from None


def internal_beta_state(api, path, build_id):
    detail = resource(document(api.call(path + "/buildBetaDetail")), "buildBetaDetails")
    relationships = detail.get("relationships", {})
    if not isinstance(relationships, dict):
        raise invalid()
    if "build" in relationships:
        build = relationships["build"]
        if not isinstance(build, dict):
            raise invalid()
        if "links" in build and not isinstance(build["links"], dict):
            raise invalid()
        if "data" in build:
            if resource(build["data"], "builds")["id"] != build_id:
                raise VerificationError("The beta detail belongs to a different build.")
        elif "links" not in build:
            raise invalid()
    state = attributes(detail).get("internalBuildState")
    if state == "IN_BETA_TESTING":
        return state
    if not isinstance(state, str) or state not in PENDING_INTERNAL_STATES:
        raise VerificationError("The internal beta state prevents confirmation.")
    return state


def internal_group(api, app_id):
    groups = collection(api.call("/apps/" + path_id(app_id) + "/betaGroups", query={
        "limit": 200,
        "fields[betaGroups]": "isInternalGroup,hasAccessToAllBuilds",
    }), "betaGroups")
    internal = []
    eligible = []
    for group in groups:
        attrs = attributes(group)
        is_internal = attrs.get("isInternalGroup")
        if type(is_internal) is not bool:
            raise invalid()
        if not is_internal:
            continue
        all_builds = attrs.get("hasAccessToAllBuilds")
        if "hasAccessToAllBuilds" in attrs and type(all_builds) is not bool:
            raise invalid()
        internal.append(group)
        if all_builds is True:
            eligible.append(group)
    if not eligible and len(internal) == 1:
        group = internal[0]
        if "hasAccessToAllBuilds" not in attributes(group):
            return group
    return one(eligible, "Expected one internal group with access to all builds.")


def confirm_availability(api, budget, path, build_id, app_id):
    while True:
        with availability_stage("detail"):
            if internal_beta_state(api, path, build_id) != "IN_BETA_TESTING":
                budget.poll()
                continue
        with availability_stage("groups"):
            group = internal_group(api, app_id)
        with availability_stage("membership"):
            group_path = "/betaGroups/" + path_id(group["id"]) + "/relationships/builds"
            members = collection(api.call(group_path, query={"limit": 200}), "builds")
            if any(member["id"] == build_id for member in members):
                return
            budget.poll()


def verify(api, budget, version, number, notes, report, *, expected_build_id=None):
    apps = collection(api.call("/apps", query={"filter[bundleId]": BUNDLE_ID}), "apps")
    app = one(apps, "Expected one app for the Funraid bundle ID.")
    if attributes(app).get("bundleId") != BUNDLE_ID:
        raise VerificationError("App Store Connect returned a different bundle ID.")
    build, uploaded = find_build(api, budget, app["id"], version, number)
    build_id = build["id"]
    if expected_build_id is not None and build_id != expected_build_id:
        raise VerificationError("App Store Connect returned a different build ID.")
    report.update(build_id=build_id, uploaded_at=uploaded, processing="valid")
    path = "/builds/" + path_id(build_id)
    if expected_build_id is None:
        confirm_notes(api, path, build_id, notes)
    else:
        localization = find_us_localization(api, path)
        if localization is None or localization_notes(localization) != notes:
            raise VerificationError("The existing en-US TestFlight notes did not match.")
    report["notes"] = "verified"
    confirm_availability(api, budget, path, build_id, app["id"])
    report["group_availability"] = "verified"


def read_inputs():
    version = os.environ.get("VERSION", "")
    run = os.environ.get("GITHUB_RUN_NUMBER", "")
    if not re.fullmatch(r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", version):
        raise VerificationError("The release version is invalid.")
    if not re.fullmatch(r"[1-9][0-9]{0,17}", run):
        raise VerificationError("The GitHub run number is invalid.")
    path = Path("release-notes") / (version + ".md")
    try:
        with path.open("rb") as file:
            raw = file.read(16001)
        notes = raw.decode("utf-8")
    except (OSError, UnicodeError):
        raise VerificationError("The tagged release notes could not be read.") from None
    if (
        not notes.strip() or len(raw) > 16000 or len(notes) > 4000
        or any(char != "\n" and unicodedata.category(char) in ("Cc", "Zl", "Zp")
               for char in notes)
    ):
        raise VerificationError("The tagged release notes are invalid.")
    if notes.endswith("\n"):
        notes = notes[:-1]
    return version, str(1000 + int(run)), notes


def main():
    report = {
        "processing": "unconfirmed",
        "notes": "unconfirmed",
        "group_availability": "unconfirmed",
        "tester_receipt": "unconfirmed",
    }
    status = 0
    try:
        version, number, notes = read_inputs()
        report.update(version=version, build_number=number)
        budget = Budget()
        verify(Apple(budget), budget, version, number, notes, report)
    except VerificationError as exc:
        print(str(exc), file=sys.stderr)
        status = 1
    print(json.dumps(report))
    return status


if __name__ == "__main__":
    sys.exit(main())
