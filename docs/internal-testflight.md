# Internal TestFlight

The [Internal TestFlight workflow](../.github/workflows/internal-testflight.yml) verifies simulator coverage for pull requests to `main` and owner dispatches. A live dispatch on protected `main` requires a successful rehearsal with the same inputs. GitHub serializes trusted runs without canceling an active delivery.

The iOS 27 simulator and upload jobs use GitHub’s arm64 `xcode-27` runner with Xcode 27.2 (27B52) and the iOS 27.2 SDK. The simulator job uses an iPhone 17e running iOS 27.2. A separate runner executes the iOS 26 simulator lane. [Xcode 27.3 upgrade plan](ios-27-sdk-upgrade-plan.md)

## Trunk bootstrap freeze

Keep ordinary merges and TestFlight delivery frozen while the bootstrap PR is under review. The owner puts exactly one `CI policy reviewed: <sha>` line in the PR body with the full lowercase SHA of its current head. Before the publisher is active on protected `main`, use independent manual verification for this bootstrap PR only. Review both fresh simulator proofs from the same attempt, verify the artifacts and screenshots, and confirm both credential jobs were skipped. For subsequent PRs, verify the latest protected publisher run and its `Funraid / protected simulator` status on the exact head before integration. Recheck the live merge parents and tested tree before merging and the landed tree before lifting the merge freeze.

Keep `develop` protected and inactive at rollback commit `c6b1369a203e08ea1e3412e514ad6173a25f7ca2`. The `testflight` environment stays restricted to `develop` during bootstrap. Keep the retired workflow on that branch idle. Publish the tag and rehearse only after the authorized publisher trials. Transfer the environment and deliver only after a successful rehearsal and separate owner authorization. The procedure below applies after authorization.

## One-time setup

1. Keep the `develop` ruleset active with pull requests required and force pushes and deletion blocked. During the freeze, keep the `testflight` environment restricted to the exact branch `develop`. Store its credentials as environment secrets. [GitHub deployment environments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
2. On the Mac, open **Xcode → Settings → Accounts**, select the Apple account and team `VKUX7MVU67`, then click **Manage Certificates**. Use an active Apple Distribution identity with its private key on this Mac, or choose **+ → Apple Distribution** to create one. Control-click the identity, select **Export Certificate**, and save a password-protected `.p12`. [Apple signing certificates](https://developer.apple.com/documentation/xcode/sharing-your-teams-signing-certificates)
3. In **Apple Developer → Certificates, Identifiers & Profiles → Profiles → +**, select **App Store Connect** under Distribution. Choose the explicit App ID `io.github.jasontfox.funraid` and the Apple Distribution certificate from step 2, then generate and download the `.mobileprovision`. [Apple provisioning profiles](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile)
4. As Account Holder or Admin, open **App Store Connect → Users and Access → Integrations → App Store Connect API → Team Keys**. Click **Generate API Key** or **+**, name the key for Funraid CI, choose **Developer** access, and click **Generate**. Download the `.p8` once and record the Key ID and Issuer ID from that screen. The Developer role for a team key applies across the team's apps. [App Store Connect API keys](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/)
5. In **GitHub Settings → Environments → testflight**, set the three signing secrets and the three API secrets below.

   | Secret | Value |
   | --- | --- |
   | `TESTFLIGHT_CERTIFICATE_BASE64` | Base64-encoded Apple Distribution `.p12` |
   | `TESTFLIGHT_CERTIFICATE_PASSWORD` | The `.p12` export password |
   | `TESTFLIGHT_PROFILE_BASE64` | Base64-encoded App Store Connect `.mobileprovision` |
   | `APP_STORE_CONNECT_KEY_BASE64` | Base64-encoded App Store Connect API `.p8` |
   | `APP_STORE_CONNECT_KEY_ID` | API key ID |
   | `APP_STORE_CONNECT_ISSUER_ID` | Team API issuer ID |

   On macOS, you can pipe a file directly into GitHub Secrets from an authenticated CLI. Repeat with the profile and API key files and their matching names.

   ```sh
   base64 -i /path/to/funraid-distribution.p12 |
     gh secret set TESTFLIGHT_CERTIFICATE_BASE64 --repo jasontfox/funraid --env testflight
   ```

6. In **App Store Connect → Funraid → TestFlight**, create one internal testing group with access to all builds, enable **Automatic distribution**, and add the intended App Store Connect users. Each processed CI build can then reach the group automatically. [Apple internal testing](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/)
7. Under **GitHub Settings → Secrets and variables → Actions → Variables**, set the repository variable `TESTFLIGHT_UPLOAD_ENABLED` to `true` once the environment and Apple assets are ready. Remove the variable or set it to `false` to pause future uploads.

## Rehearse and deliver

1. Confirm that the reviewed workflow and dispatch inputs are on protected `main` and the publisher trials have passed. On the release commit, set both marketing versions and put the approved What to Test text in `release-notes/X.Y.Z.md`. Use the same text for the GitHub release and en-US What to Test. The workflow removes one final LF for display and hashes the original file bytes.
2. Obtain owner authorization to publish the annotated `vX.Y.Z` tag and release. Verify that the tag points directly to the full SHA at the protected `main` tip.
3. As `jasontfox`, open **Actions → Internal TestFlight → Run workflow**, choose `main`, and enter the following rehearsal inputs.

   | Input | Rehearsal value |
   | --- | --- |
   | `commit` | Full lowercase commit SHA at the protected `main` tip |
   | `version` | The three-part version without `v` |
   | `source_run` | Optional numeric Actions run ID with verified original evidence for both simulator lanes on the exact tree |
   | `dry_run` | `true` |
   | `dry_run_id` | Leave empty |

   Leaving `source_run` empty allows the workflow to find eligible evidence and run any uncovered lane. An explicit source with unusable evidence fails before simulator jobs start.
4. Confirm the rehearsal's latest attempt succeeded and both **Upload internal TestFlight build** and **Confirm internal TestFlight build** were skipped. Copy the numeric rehearsal ID from the gate summary or the end of the `/actions/runs/ID` URL. Rehearsal proof is usable for up to seven days and becomes invalid sooner if GitHub expires it or the original evidence changes.
5. Obtain separate owner authorization to transfer the `testflight` environment to `main` and perform live delivery. Verify the environment is restricted to the exact branch `main`. As `jasontfox`, dispatch again on `main` with the exact same `commit`, `version`, and `source_run` (including an empty source). Set `dry_run` to `false` and enter the rehearsal ID as `dry_run_id`. Keep `TESTFLIGHT_UPLOAD_ENABLED` enabled for the live run. The workflow repeats its proof and history checks before signing and before upload.
6. Record the intended build number, verified archive SHA-256, upload result, and confirmation result from GitHub Actions. **Confirm internal TestFlight build** verifies the exact build's processing status, en-US What to Test text, and availability in the sole internal group with access to all builds. Ask a tester to confirm receipt when available and record receipt separately.

CI uses `1000 + github.run_number` for `CFBundleVersion` and enforces the owner-confirmed floor of 1079. Keep the workflow identity and reserve this sequence for CI, including numbers consumed by tests and rehearsals.

## Retry and recover

Use **Re-run all jobs** only after identifying a pre-upload failure. A live attempt can proceed only when its rehearsal and original proofs remain valid, its exact commit remains the protected `main` tip, and the dispatch history rules out any prior upload for that commit. Missing or ambiguous history blocks delivery. A full rerun keeps the original build number, so confirm the history of that number before retrying. Create a new rehearsal if the proof expires. [GitHub rerun behavior](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/re-run-workflows-and-jobs)

If upload may have started or confirmation failed, pause further delivery and reconcile the exact version and build number in App Store Connect, including builds still processing. Once Apple has accepted the build, repair only its metadata in App Store Connect. Check its processing state, compare en-US What to Test with the tagged notes, and verify internal group visibility. Never rerun a possible upload.

To back out the tooling, pause `TESTFLIGHT_UPLOAD_ENABLED`, let outstanding attempts finish or cancel, and reconcile Apple before restoring the last verified workflow through a protected pull request.

The marketing version comes from the project's Release build settings. Funraid uses Apple's system HTTPS and Keychain, and declares `ITSAppUsesNonExemptEncryption=false`. Revisit this declaration if the app's cryptography changes. [Apple export compliance](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations)
