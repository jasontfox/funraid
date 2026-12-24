# Internal TestFlight

The [Internal TestFlight workflow](../.github/workflows/internal-testflight.yml) runs Funraid's iOS simulator tests for pull requests and pushes to `develop`. After tests pass, a manual run on protected `develop` in `jasontfox/funraid` can sign and upload an internal-only build. GitHub serializes trusted runs without canceling an active delivery.

Both jobs run on GitHub’s arm64 `xcode-27` runner with Xcode 27.2 (27B52) and the iOS 27.2 SDK. The test job uses an iPhone 17e simulator running iOS 27.2. The Xcode 27.3 update is deferred until GitHub completes its runner image rollout and a fresh pull request run verifies that toolchain. [Upgrade plan](ios-27-sdk-upgrade-plan.md)

## One-time setup

1. Keep the `develop` ruleset active with pull requests required and force pushes and deletion blocked. Keep the `testflight` environment restricted to the exact branch `develop`. Store its credentials as environment secrets. [GitHub deployment environments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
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

6. In **App Store Connect → Funraid → TestFlight**, create an internal testing group, enable **Automatic distribution**, and add the intended App Store Connect users. Each processed CI build can then reach the group automatically. [Apple internal testing](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/)
7. Under **GitHub Settings → Secrets and variables → Actions → Variables**, set the repository variable `TESTFLIGHT_UPLOAD_ENABLED` to `true` once the environment and Apple assets are ready. Remove the variable or set it to `false` to pause future uploads.

## Run and verify

Push the annotated release tag on the verified integration commit and confirm that the remote `develop` tip equals the peeled tag commit. Once the workflow is present on the default branch, open **Actions → Internal TestFlight → Run workflow**, select `develop`, and enter the tag (for example, `v0.23.0`) as `release_tag`. Before signing, the workflow checks that the annotated tag points to the tested commit and that both app configurations have the tagged marketing version. The signing job uses a detached checkout of that commit.

After the upload, verify the archived version and build in GitHub Actions, confirm that App Store Connect finishes processing, and check that the internal group sees the build.

Reruns reuse the original workflow revision, commit, and build number. A run created before the rerun check was added retains the previous behavior and skips the upload job on every rerun. On newer runs, **Re-run all jobs** can retry delivery if the original commit is still the tip of `develop` and GitHub's job history accounts for every prior attempt. An attempt qualifies if **Upload to App Store Connect** was explicitly skipped, or if no upload job steps were recorded and the upload job was skipped or acquired no runner. A complete attempt containing only the simulator test job also qualifies. [GitHub rerun behavior](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/re-run-workflows-and-jobs)

The check runs before signing or upload credentials are used. If a prior upload may have started, check App Store Connect for the exact app version and build number, including builds still processing. If the build is absent and you still need to deliver it, start a fresh run on `develop` with the release tag still at its tip to obtain a new build number.

CI uses `1000 + github.run_number` for `CFBundleVersion`. Keep build numbers above 1000 reserved for this workflow and keep its workflow identity so GitHub continues its run number sequence. Organizer first uploaded Funraid `0.21.2 (27)`. For a manual delivery of a version already uploaded by CI, coordinate the next build number with the workflow to avoid duplicates.

The marketing version comes from the project's Release build settings. Funraid uses Apple's system HTTPS and Keychain, and declares `ITSAppUsesNonExemptEncryption=false`. Revisit this declaration if the app's cryptography changes. [Apple export compliance](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations)
