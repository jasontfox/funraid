import contextlib
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch
from urllib import error, parse

import testflight_notes as notes


RELEASE_NOTES = "Improved log refresh.\nThanks for testing."
APP_ID = "funraid"
BUILD_ID = "build/id"
PRE_ID = "pre"
GROUP_ID = "internal/group"
LOCALIZATION_ID = "localization/id"


def resource(kind, identifier, relationships=None, **attrs):
    item = {"type": kind, "id": identifier, "attributes": attrs}
    if relationships:
        item["relationships"] = relationships
    return item


def link(kind, identifier):
    return {"data": {"type": kind, "id": identifier}}


def build(identifier=BUILD_ID, app=APP_ID, state="VALID"):
    return resource("builds", identifier, {
        "app": link("apps", app),
        "preReleaseVersion": link("preReleaseVersions", PRE_ID),
    }, version="1009", uploadedDate="2026-12-25T00:00:00Z", expired=False,
                    buildAudienceType="INTERNAL_ONLY", processingState=state)


def localization(text=RELEASE_NOTES, locale="en-US", identifier=LOCALIZATION_ID):
    return resource("betaBuildLocalizations", identifier, locale=locale, whatsNew=text)


def group(identifier=GROUP_ID, **attrs):
    return resource("betaGroups", identifier, **{"isInternalGroup": True, **attrs})


def member(identifier=BUILD_ID):
    return link("builds", identifier)["data"]


class Clock:
    def __init__(self):
        self.time = 0
        self.sleeps = []

    def monotonic(self):
        return self.time

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.time += seconds


class Fixture:
    def __init__(self, url, data, method="GET", query=None):
        self.url = url
        self.query = query or {}
        self.method = method
        self.payload = {"data": data}
        self.body = None


class VerificationTests(unittest.TestCase):
    def setUp(self):
        self.clock = Clock()
        self.budget = notes.Budget(now=self.clock.monotonic, sleep=self.clock.sleep)
        self.opener = Mock()
        self.opener.open.side_effect = self.open_fixture
        self.token = Mock(return_value="synthetic.token.value")
        self.api = notes.Apple(self.budget, self.token, self.opener)
        self.report = {}
        self.path = "/builds/build%2Fid"
        self.search = Fixture("/builds", [build()], query={
            "filter[app]": APP_ID, "filter[version]": "1009",
            "filter[preReleaseVersion.version]": "0.25.1",
            "filter[preReleaseVersion.platform]": "IOS", "include": "app,preReleaseVersion",
        })
        self.pre = Fixture(self.path + "/preReleaseVersion",
                           resource("preReleaseVersions", PRE_ID, platform="IOS", version="0.25.1"))
        self.localizations = Fixture(self.path + "/betaBuildLocalizations", [localization()])
        self.detail = Fixture(self.path + "/buildBetaDetail", self.detail_data("IN_BETA_TESTING"))
        self.groups = Fixture("/apps/funraid/betaGroups", [group(hasAccessToAllBuilds=True)], query={
            "limit": "200", "fields[betaGroups]": "isInternalGroup,hasAccessToAllBuilds",
        })
        self.membership = Fixture("/betaGroups/internal%2Fgroup/relationships/builds", [member()],
                                  query={"limit": "200"})
        self.fixtures = [
            Fixture("/apps", [resource("apps", APP_ID, bundleId=notes.BUNDLE_ID)],
                    query={"filter[bundleId]": notes.BUNDLE_ID}),
            self.search, self.pre, self.localizations, self.detail, self.groups, self.membership,
        ]

    def open_fixture(self, req, *, timeout):
        item = self.fixtures.pop(0)
        url = parse.urlsplit(req.full_url)
        self.assertEqual(url.scheme, "https")
        self.assertEqual(url.netloc, "api.appstoreconnect.apple.com")
        self.assertEqual(url.path, "/v1" + item.url)
        self.assertEqual(dict(parse.parse_qsl(url.query)), item.query)
        self.assertEqual(req.get_method(), item.method)
        self.assertEqual(req.get_header("Authorization"), "Bearer synthetic.token.value")
        self.assertLessEqual(timeout, 20)
        if item.body is not None:
            self.assertEqual(json.loads(req.data), {"data": item.body})
        else:
            self.assertIsNone(req.data)
        return io.BytesIO(json.dumps(item.payload).encode())

    def detail_data(self, state, build_id=BUILD_ID):
        return resource("buildBetaDetails", "detail", {"build": link("builds", build_id)},
                        internalBuildState=state)

    def verify(self, **kwargs):
        notes.verify(self.api, self.budget, "0.25.1", "1009", RELEASE_NOTES, self.report, **kwargs)
        self.assertEqual(self.fixtures, [])

    def test_identical_notes_and_exact_internal_build(self):
        self.verify()
        self.assertEqual(self.report, {
            "processing": "valid", "notes": "verified", "group_availability": "verified",
            "build_id": BUILD_ID, "uploaded_at": "2026-12-25T00:00:00+00:00",
        })
        self.assertEqual(self.token.call_count, 7)

    def test_create_notes_and_preserve_other_locale(self):
        self.localizations.payload["data"] = [localization("Other", "fr-FR", "other")]
        write = Fixture("/betaBuildLocalizations", localization(), method="POST")
        write.body = {
            "type": "betaBuildLocalizations",
            "attributes": {"locale": "en-US", "whatsNew": RELEASE_NOTES},
            "relationships": {"build": link("builds", BUILD_ID)},
        }
        self.fixtures[4:4] = [write, Fixture(self.localizations.url, [localization()])]
        self.verify()

    def setup_update(self, readback):
        self.localizations.payload["data"] = [localization("Old")]
        write = Fixture("/betaBuildLocalizations/localization%2Fid", localization(), method="PATCH")
        write.body = {
            "type": "betaBuildLocalizations", "id": LOCALIZATION_ID,
            "attributes": {"whatsNew": RELEASE_NOTES},
        }
        self.fixtures[4:4] = [write, Fixture(self.localizations.url, [readback])]

    def test_update_notes(self):
        self.setup_update(localization())
        self.verify()

    def test_update_readback_mismatch_fails_without_repeating_write(self):
        self.setup_update(localization("Not the release notes"))
        with self.assertRaisesRegex(notes.VerificationError, "readback did not match"):
            self.verify()
        self.assertEqual(self.fixtures, [self.detail, self.groups, self.membership])
        self.assertNotIn("notes", self.report)

    def test_poll_absent_processing_and_pending_availability(self):
        absent = Fixture("/builds", [], query=self.search.query)
        processing = Fixture("/builds", [build(state="PROCESSING")], query=self.search.query)
        pending = Fixture(self.detail.url, self.detail_data("PROCESSING"), query=self.detail.query)
        no_membership = Fixture(self.membership.url, [member("wrong")], query=self.membership.query)
        self.fixtures[1:1] = [absent, processing, self.pre]
        self.fixtures[7:7] = [pending, self.detail, self.groups, no_membership]
        self.verify()
        self.assertEqual(self.clock.sleeps, [30] * 4)

    def test_reject_build_id_change_after_processing(self):
        processing = Fixture("/builds", [build(state="PROCESSING")], query=self.search.query)
        self.fixtures[1:1] = [processing, self.pre]
        self.search.payload["data"] = [build(identifier="replacement")]
        with self.assertRaisesRegex(notes.VerificationError, "changed during polling"):
            self.verify()

    def test_wrong_build_app(self):
        self.search.payload["data"] = [build(app="wrong")]
        with self.assertRaisesRegex(notes.VerificationError, "different app"):
            self.verify()

    def test_wrong_pre_release_version(self):
        self.pre.payload["data"]["attributes"]["version"] = "0.25.2"
        with self.assertRaisesRegex(notes.VerificationError, "exact iOS version"):
            self.verify()

    def test_disabled_or_unknown_processing_states_fail_closed(self):
        for name, value in (
            ("processingState", "UNRECOGNIZED"),
            ("expired", True),
            ("buildAudienceType", "APP_STORE_ELIGIBLE"),
        ):
            with self.subTest(name=name):
                candidate = build()
                candidate["attributes"][name] = value
                with self.assertRaises(notes.VerificationError):
                    notes.check_build(candidate, "1009", APP_ID)

    def test_paginated_collection(self):
        self.groups.payload["links"] = {"next": "https://secret.invalid/page"}
        with self.assertRaisesRegex(notes.VerificationError, "^groups: App Store Connect pagination"):
            self.verify()

    def test_malformed_response(self):
        self.localizations.payload["data"] = {"type": "betaBuildLocalizations"}
        with self.assertRaisesRegex(notes.VerificationError, "Malformed"):
            self.verify()

    def test_beta_detail_reverse_linkage_is_optional(self):
        for relationships in ({}, {"build": {"links": {"related": "opaque"}}}):
            with self.subTest(relationships=relationships):
                self.setUp()
                self.detail.payload["data"]["relationships"] = relationships
                self.verify()

    def test_reject_malformed_or_conflicting_beta_detail_reverse_linkage(self):
        for relationships in (
            None, [], {"build": None}, {"build": {"data": None}},
            {"build": {"data": []}}, {"build": {"links": None}},
            {"build": link("apps", BUILD_ID)},
            {"build": link("builds", "wrong")},
        ):
            with self.subTest(relationships=relationships):
                self.setUp()
                self.detail.payload["data"]["relationships"] = relationships
                with self.assertRaisesRegex(notes.VerificationError, "^detail"):
                    self.verify()

    def test_unrecognized_detail_state(self):
        self.detail.payload["data"] = self.detail_data("REDACT_INTERNAL_STATE")
        with self.assertRaisesRegex(notes.VerificationError, "^detail") as caught:
            self.verify()
        self.assertNotIn("REDACT", str(caught.exception))

    def test_sole_internal_group_can_omit_access_flag(self):
        self.groups.payload["data"] = [group(), group("external", isInternalGroup=False)]
        self.verify()

    def test_only_explicit_all_builds_group_qualifies_among_multiple_internal_groups(self):
        self.groups.payload["data"].extend([
            group("unspecified"), group("restricted", hasAccessToAllBuilds=False),
            group("external", isInternalGroup=False, hasAccessToAllBuilds=True),
        ])
        self.verify()

    def test_ineligible_or_malformed_groups(self):
        for groups in (
            [group("first", hasAccessToAllBuilds=True), group("second", hasAccessToAllBuilds=True)],
            [group(), group("second")],
            [group(), group("restricted", hasAccessToAllBuilds=False)],
            [group(hasAccessToAllBuilds=False)],
            [group(isInternalGroup=False, hasAccessToAllBuilds=True)],
            [group(hasAccessToAllBuilds=None)],
            [group(hasAccessToAllBuilds="true")],
            [group(isInternalGroup=1, hasAccessToAllBuilds=True)],
            [resource("betaGroups", GROUP_ID, hasAccessToAllBuilds=True)],
            [group(), group(isInternalGroup=False)],
        ):
            with self.subTest(groups=groups):
                self.setUp()
                self.groups.payload["data"] = groups
                with self.assertRaisesRegex(notes.VerificationError, "^groups"):
                    self.verify()

    def test_membership_accepts_multiple_ids_with_exact_match(self):
        self.membership.payload["data"] = [member("wrong"), member(), member("other")]
        self.verify()

    def test_membership_rejects_duplicates_and_malformed_data(self):
        for data in ([member(), member()], [member(), {"type": "apps", "id": "bad"}],
                     [member(), {"type": "builds", "id": ""}], None, member()):
            with self.subTest(data=data):
                self.setUp()
                self.membership.payload["data"] = data
                with self.assertRaisesRegex(notes.VerificationError, "^membership"):
                    self.verify()

    def test_paginated_membership_does_not_confirm_even_with_exact_match(self):
        self.membership.payload["links"] = {"next": "https://secret.invalid/page"}
        with self.assertRaisesRegex(notes.VerificationError, "^membership.*pagination") as caught:
            self.verify()
        self.assertNotIn("secret.invalid", str(caught.exception))

    def test_pinned_build_with_exact_notes(self):
        del self.detail.payload["data"]["relationships"]
        self.verify(expected_build_id=BUILD_ID)

    def test_pinned_build_refuses_wrong_identity_before_notes(self):
        with self.assertRaisesRegex(notes.VerificationError, "[Bb]uild"):
            self.verify(expected_build_id="wrong")
        self.assertIn(self.localizations, self.fixtures)
        self.assertNotIn("notes", self.report)

    def test_pinned_build_refuses_missing_or_changed_notes_without_writes(self):
        for localizations in ([], [localization("Changed")], [localization(RELEASE_NOTES, "fr-FR")]):
            with self.subTest(localizations=localizations):
                self.setUp()
                self.localizations.payload["data"] = localizations
                with self.assertRaisesRegex(notes.VerificationError, "notes"):
                    self.verify(expected_build_id=BUILD_ID)
                self.assertEqual(self.fixtures, [self.detail, self.groups, self.membership])
                self.assertNotIn("notes", self.report)

    def test_unavailable_membership_times_out_under_the_same_budget(self):
        self.membership.payload["data"] = []
        self.fixtures += [self.detail, self.groups, self.membership] * 39
        with self.assertRaisesRegex(notes.VerificationError, "^membership: Timed out"):
            self.verify()
        self.assertEqual(self.clock.time, 1200)
        self.assertEqual(self.report["notes"], "verified")
        self.assertNotIn("group_availability", self.report)


class TransportTests(unittest.TestCase):
    def setUp(self):
        self.opener = Mock()
        self.api = notes.Apple(notes.Budget(), token=lambda: "REDACT_BEARER",
                               opener=self.opener)

    def test_read_only_refuses_non_get_and_get_with_body_before_credentials(self):
        token = Mock()
        api = notes.Apple(notes.Budget(), token=token, opener=self.opener, read_only=True)
        for kwargs in ({"method": "POST"}, {"method": "PATCH", "data": {}},
                       {"method": "DELETE"}, {"method": "GET", "data": {}}):
            with self.subTest(kwargs=kwargs):
                with self.assertRaises(notes.VerificationError):
                    api.call("/apps", **kwargs)
        token.assert_not_called()
        self.opener.open.assert_not_called()

    def test_duplicate_json_keys_are_rejected_without_echoing_data(self):
        self.opener.open.return_value = io.BytesIO(
            b'{"data": [{"id": "REDACT_FIRST", "id": "REDACT_SECOND"}]}'
        )
        with self.assertRaisesRegex(notes.VerificationError, "^Malformed App Store Connect JSON.$"):
            self.api.call("/apps")

    def test_bad_json_never_echoes_body(self):
        self.opener.open.return_value = io.BytesIO(b'<html>REDACT_BODY</html>')
        with self.assertRaisesRegex(notes.VerificationError, "^Malformed App Store Connect JSON.$"):
            self.api.call("/apps")

    def test_http_error_does_not_echo_body_or_url(self):
        self.opener.open.side_effect = error.HTTPError("https://REDACT_URL", 403,
                                                       "REDACT_REASON", None,
                                                       io.BytesIO(b"REDACT_BODY"))
        with self.assertRaisesRegex(notes.VerificationError,
                                    "^App Store Connect returned an HTTP error.$"):
            self.api.call("/apps")

    def test_reject_oversized_response(self):
        stream = Mock(spec=io.BytesIO, wraps=io.BytesIO(b"x" * (notes.MAX_RESPONSE + 2)))
        self.opener.open.return_value = contextlib.closing(stream)
        with self.assertRaisesRegex(notes.VerificationError, "size limit"):
            self.api.call("/apps")
        stream.read.assert_called_once_with(notes.MAX_RESPONSE + 1)

    def test_redirect_handler_denies_redirect(self):
        self.assertIsNone(notes.NoRedirect().redirect_request(
            None, None, 302, None, None, "https://untrusted.example"
        ))

    def test_opaque_ids_are_encoded(self):
        self.assertEqual(notes.path_id("../alpha+δ?"), "..%2Falpha%2B%CE%B4%3F")
        self.assertEqual(notes.path_id(".."), "%2E%2E")

    def test_token_key_goes_only_in_stdin(self):
        credentials = {
            "APP_STORE_CONNECT_KEY_BASE64": "c3ludGhldGljCg==",
            "APP_STORE_CONNECT_KEY_ID": "SYNTHETIC",
            "APP_STORE_CONNECT_ISSUER_ID": "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
        }
        with patch.dict(os.environ, credentials), patch.object(notes.subprocess, "run") as run:
            run.return_value.stdout = "test.token.minted"
            self.assertEqual(notes.make_token(), "test.token.minted")
            args, kwargs = run.call_args
            self.assertEqual(args[0][:2], ["ruby", "-e"])
            for secret in credentials.values():
                self.assertNotIn(secret, " ".join(args[0]))
                self.assertNotIn(secret, kwargs["env"].values())
            self.assertEqual(json.loads(kwargs["input"])["key"],
                             credentials["APP_STORE_CONNECT_KEY_BASE64"])
            self.assertEqual(kwargs["stderr"], notes.subprocess.DEVNULL)


class InputTests(unittest.TestCase):
    def test_remove_only_one_final_lf_and_preserve_unicode(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "0.25.1.md"
            path.write_bytes("  Log refresh ✓\n\n".encode())
            with patch.dict(os.environ, {"VERSION": "0.25.1", "GITHUB_RUN_NUMBER": "9"}):
                with patch.object(notes, "Path", return_value=Path(directory)):
                    self.assertEqual(notes.read_inputs(), ("0.25.1", "1009", "  Log refresh ✓\n"))

    def test_main_redacts_credentials_and_reports_unconfirmed_receipt(self):
        stdout = io.StringIO()
        stderr = io.StringIO()
        with patch.dict(os.environ, {"APP_STORE_CONNECT_KEY_BASE64": "REDACT_KEY"}, clear=True):
            with patch.object(notes, "read_inputs", return_value=("0.25.1", "1009", "REDACT_NOTES")):
                with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
                    self.assertEqual(notes.main(), 1)
        self.assertNotIn("REDACT", stdout.getvalue() + stderr.getvalue())
        self.assertEqual(json.loads(stdout.getvalue())["tester_receipt"], "unconfirmed")
