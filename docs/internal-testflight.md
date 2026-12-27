# Internal TestFlight

The [Internal TestFlight workflow](../.github/workflows/internal-testflight.yml) verifies simulator coverage for pull requests to `main` and owner dispatches. A live dispatch on protected `main` requires a successful rehearsal with the same inputs. GitHub serializes trusted runs without canceling an active delivery.

The iOS 27 simulator and upload jobs use GitHub’s arm64 `xcode-27` runner with Xcode 27.2 (27B52) and the iOS 27.2 SDK. The simulator job uses an iPhone 17e running iOS 27.2. A separate runner executes the iOS 26 simulator lane.

## Delivery controls

Protected `main` is the integration and delivery branch. The `testflight` environment allows exactly the branch `main`. Keep `develop` protected and inactive. The [0.25.2 (1100) confirmation](https://github.com/jasontfox/funraid/actions/runs/52079620270/job/161035349271) recorded valid processing, matching en-US notes, and internal group availability after the cutover. Tester receipt was unconfirmed. [Retirement PR](https://github.com/jasontfox/funraid/pull/134)

Only an owner dispatch from protected `main` can sign or upload. A PR, merge, tag, or GitHub release cannot start delivery. Obtain owner authorization separately for source publication and live TestFlight delivery. Before live dispatch, verify the main-only environment policy and the upload switch. Pause delivery if either control has drifted.

## One-time setup

1. In **GitHub Settings → Environments → testflight**, verify **Selected branches and tags** has one branch policy for the exact name `main`. Store the signing and API credentials as environment secrets. [GitHub deployment environments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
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

## Verify and publish the release target

1. Put both `MARKETING_VERSION` settings in `Funraid.xcodeproj/project.pbxproj` and the approved What to Test text in `release-notes/X.Y.Z.md` through the protected PR workflow. After merge, fetch and verify that the reviewed merge commit is the remote `main` tip. Record its full lowercase SHA.
2. After source publication is authorized, create and push an annotated `vX.Y.Z` tag directly on that SHA. Verify the remote tag object is annotated and its direct target is the commit, then publish a GitHub release from the existing tag. For example, with `version` and `commit` set to the approved version and SHA, run these commands in the repository.

   ```sh
   git tag -a "v$version" "$commit" -m "Funraid $version"
   git push origin "refs/tags/v$version"
   git ls-remote origin "refs/tags/v$version" "refs/tags/v$version^{}"
   git cat-file -p "refs/tags/v$version"
   ```

   Compare the remote tag object SHA with the local tag and the peeled SHA with `commit`. The tag object's `type` line must read `commit`. Publish from that verified tag using the tagged notes.

   ```sh
   (
     notes_file=$(mktemp) || exit 1
     trap 'rm -f -- "$notes_file"' EXIT
     git show "v${version}:release-notes/$version.md" > "$notes_file" &&
       test -s "$notes_file" &&
       gh release create "v$version" --repo jasontfox/funraid --verify-tag --notes-file "$notes_file" &&
       gh release view "v$version" --repo jasontfox/funraid
   )
   ```

3. Compare the published release body with the tagged notes. Use that same text for en-US What to Test. The notes must be nonblank UTF-8, at most 4,000 characters and 16,000 bytes, with LF line breaks. The workflow removes one final LF for What to Test and hashes the original file bytes.

## Rehearse and deliver

As `jasontfox`, open **Actions → Internal TestFlight → Run workflow** and select `main`.

| Input | Rehearsal | Live delivery |
| --- | --- | --- |
| `commit` | Full lowercase SHA at the protected `main` tip | Same SHA |
| `version` | Three-part version without `v` | Same version |
| `source_run` | Optional numeric Actions run ID with original evidence for both lanes on the exact tree | Same value, including an empty input |
| `dry_run` | `true` | `false` |
| `dry_run_id` | Leave empty | Numeric rehearsal run ID |

1. Dispatch the rehearsal. Leaving `source_run` empty lets the workflow find eligible evidence and run any uncovered lane. An explicit source with unusable evidence fails before the simulator jobs start.
2. Inspect the latest rehearsal attempt. Require overall success, both original simulator proofs in the **Verify simulator coverage** summary, and a current `dry-proof-<attempt>` artifact containing `dry.json`. Check the artifact's run, attempt, commit, version, source input, tag object, tree and notes digest against the release target. Follow the gate's links to the exact original attempts and verify their evidence artifacts and the iOS 26 screenshots. Require both **Upload internal TestFlight build** and **Confirm internal TestFlight build** to be skipped. Copy the numeric rehearsal ID from the gate or run URL. The proof lasts at most seven days and can expire earlier if the underlying evidence expires or changes.
3. Obtain separate owner authorization for live delivery. Verify the environment still allows only `main`, `TESTFLIGHT_UPLOAD_ENABLED` is `true` and the protected tip, tag, release notes and proof still match. Check all prior dispatch attempts for possible upload before starting the live run. Use the live inputs above. The workflow repeats the evidence and dispatch history checks before signing and before upload.
4. Inspect the exact live attempt. Record the preflight build number and the **Archive and verify signed package** log with the verified version, build and archive SHA-256. CI checks the app identity, version, build, signing and provisioning in the archive and rechecks the archive before export. The archive is cleaned up on the runner. Record the **Upload to App Store Connect** result and retain links to both jobs.
5. Check the **Confirm internal TestFlight build** log for the same version and build, Apple's build ID and upload timestamp, valid processing, verified en-US notes and verified internal group membership. Record internal availability separately from tester receipt. Ask an internal tester to confirm receipt of the exact version and build when available.

CI uses `1000 + github.run_number` for `CFBundleVersion` and requires a number greater than the configured floor of 1079. Keep the workflow identity and reserve this sequence for CI. Tests and rehearsals consume run numbers.

## Retry and recover

Review every attempt of every dispatch for the exact commit before retrying. Require completed history, a skipped confirmation job and either a skipped upload job or a failed or cancelled upload job whose **Upload to App Store Connect** step was explicitly skipped. Missing jobs, missing step evidence, incomplete attempts or an upload step that may have started block a retry. Check the intended version and build in App Store Connect, including builds still processing. An absent build by itself does not resolve an uncertain upload.

Use **Re-run all jobs** only after proving the failure occurred before upload and verifying the exact release commit is still the protected `main` tip, the rehearsal and original proofs are valid, and the original build number is safe to use. A full rerun keeps that number. If the rehearsal expires and history proves no attempt reached upload, obtain fresh rehearsal proof before a new authorized live dispatch. The new run gets a new build number. [GitHub rerun behavior](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/re-run-workflows-and-jobs)

If upload may have started, pause further delivery and reconcile the run logs with the build record in App Store Connect. Use the exact version and intended build number. Keep retries paused while the upload state is unknown. If Apple has accepted the build, record its Apple build ID and recover against that same ID.

1. Inspect the accepted build's processing state, en-US What to Test and internal group availability. If confirmation failed or timed out and the metadata already matches, record the readback. If the en-US text is missing or differs, an authorized operator updates **What to Test** directly in **App Store Connect → Funraid → TestFlight** on that exact build. Use the tagged `release-notes/X.Y.Z.md` text with one final LF removed if present. Limit the change to that build's en-US metadata. Escalate invalid processing or unresolved group availability before declaring delivery complete.
2. Reopen the saved metadata or read it through an authorized App Store Connect GET. Compare the full en-US text with the tagged notes and verify the same Apple build ID, valid processing and internal group membership. Record the readback with the original upload attempt and the recovery action. Verify the Actions attempt history still shows the original upload with no subsequent upload execution. Keep tester receipt separate.
3. Perform recovery directly in App Store Connect for an accepted build. The workflow provides no metadata-only dispatch input. Leave the original delivery run and its failure evidence intact.

To back out the tooling, pause `TESTFLIGHT_UPLOAD_ENABLED`, let outstanding attempts finish or cancel, and reconcile Apple before restoring the last verified workflow through a protected pull request.

The marketing version comes from the project's Release build settings. Funraid uses Apple's system HTTPS and Keychain, and declares `ITSAppUsesNonExemptEncryption=false`. Revisit this declaration if the app's cryptography changes. [Apple export compliance](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations)
