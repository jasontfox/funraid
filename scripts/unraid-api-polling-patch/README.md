# Unraid API state polling workaround

If the Unraid web interface shows that the array has started but Funraid still shows it starting, the Unraid API may be reporting old state. Its file watcher can lose track of a state file when Unraid replaces it several times in quick succession. This workaround makes the API check the affected files every second and keeps the existing 10-second interval for disk and share state. Use it if you see this problem while waiting for an upstream fix. [Upstream issue comment](https://github.com/unraid/api/issues/1788#issuecomment-6099460153) · [Original patch script](https://gist.github.com/BIightning/e17779b84ff7e69ce666ffcfd6ea7273)

The patch was tested with Unraid 7.4.1 and API 4.37.12+023a3ca0. The optional boot entry was tested on a disposable development server. Installing or reverting the patch briefly restarts the API. The script needs root access on Unraid and works without an API key or an array stop/start.

## Copy the script to Unraid

Start from the root of a complete Funraid checkout containing this directory. If you use a release, choose an annotated release tag that contains this directory. Set `UNRAID_HOST` to your server's known SSH alias or hostname and confirm its SSH host key.

```bash
UNRAID_HOST='your-unraid-ssh-host'
PATCH='scripts/unraid-api-polling-patch/unraid-api-polling-patch.sh'
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum "$PATCH"
else
  shasum -a 256 "$PATCH"
fi
```

If you are developing or reviewing the patch, the optional fixture suite runs on Linux with Bash, Node.js, and GNU tools. Run it with `bash scripts/unraid-api-polling-patch/test.sh`.

Copy the script and open a root shell on Unraid.

```bash
STAGE=$(ssh "root@$UNRAID_HOST" 'mktemp -d /tmp/funraid-polling.XXXXXXXX') &&
  scp "$PATCH" "root@$UNRAID_HOST:$STAGE/unraid-api-polling-patch.sh" &&
  printf 'Staged on Unraid in %s\n' "$STAGE" &&
  ssh "root@$UNRAID_HOST"
```

On Unraid, set `STAGE` to the directory printed above and check that its script hash matches the checkout's hash. After it matches, install the staged script under `/boot/config`. If that destination already holds a different script, inspect it before replacing it.

```bash
STAGE='/tmp/funraid-polling.REPLACE_WITH_PRINTED_SUFFIX'
sha256sum "$STAGE/unraid-api-polling-patch.sh"
```

```bash
(
  set -e
  source_script="$STAGE/unraid-api-polling-patch.sh"
  destination='/boot/config/unraid-api-polling-patch.sh'
  bash -n "$source_script"
  if [[ -e "$destination" || -L "$destination" ]]; then
    [[ -f "$destination" && ! -L "$destination" ]] && cmp -s "$source_script" "$destination" ||
      { printf '%s already exists and needs inspection\n' "$destination" >&2; exit 1; }
  else
    staged=$(mktemp /boot/config/.unraid-api-polling-patch.XXXXXXXX)
    trap 'rm -f -- "$staged"' EXIT
    cp -- "$source_script" "$staged"
    cmp -- "$source_script" "$staged"
    mv -T -- "$staged" "$destination"
  fi
)
```

## Verify the original bundle and apply

Record the Unraid and API versions from the web interface. The commands below use the verified original SHA-256 for API 4.37.12+023a3ca0. For a different build, establish the original hash from a trusted copy of that exact build and test apply and revert on a disposable Unraid VM first. Keep the original hash for apply, boot, and rollback.

On the target server, use `status` without a pin to display the current bundle hash and any backup hash. Pinned status checks the expected watcher layout and identifies the exact original or exact patch. Stop if pinned status fails and inspect its output before continuing.

```bash
bash /boot/config/unraid-api-polling-patch.sh status
PIN='9ad31f6fcc49bd8eba465a0e1fc6bf7ee473e96590f1cb5f66abac7ada7a0359'
bash /boot/config/unraid-api-polling-patch.sh status "$PIN"
```

Run this read-only readiness check before applying the patch. The local API socket should return a successful GraphQL response with a `__typename` in `data`.

```bash
curl -q --fail --silent --show-error --max-time 5 --noproxy '*' \
  --unix-socket /run/unraid-api.sock --header 'Content-Type: application/json' \
  --data '{"query":"{__typename}"}' http://localhost/graphql
printf '\n'
```

Apply the patch and check its status. The script saves the verified original alongside the bundle and checks API readiness after restarting the service.

```bash
bash /boot/config/unraid-api-polling-patch.sh apply "$PIN" &&
  bash /boot/config/unraid-api-polling-patch.sh status "$PIN"
```

Confirm status reports `Exact polling patch is installed`. For the tested build, the patched SHA-256 is `b72b7297f84833d049faaf537d8349ada84369fcfcd8d6e24f08f935309bc69b`. Then repeat the readiness check.

To verify state reporting separately, connect to the server in Funraid as usual and compare its array and parity state with the Unraid web interface. Compare again during your next normal state change.

Repeating `apply` with the same pin after a successful install reports that the patch is already applied and skips the restart. If an apply reports an unconfirmed restart, follow the rollback steps before trying again.

## Optional boot entry

If you want the patch reapplied on startup, add a single marked line to `/boot/config/go` after the manual check succeeds. The entry runs in the background and waits for the local API. Keep the pinned SHA-256 literal in the line so it works without your SSH shell variables.

Check for an existing entry before editing. If exactly one existing line matches the intended path, pin, and command, leave it in place. Resolve any conflicting or duplicate entries before proceeding.

```bash
grep -nF 'unraid-api-polling-patch.sh' /boot/config/go
```

If there is no existing entry, create a unique backup and a staged copy on the boot device.

```bash
(
  set -e
  backup=$(mktemp /boot/config/go.before-funraid.XXXXXXXX)
  staged_go=$(mktemp /boot/config/go.funraid-stage.XXXXXXXX)
  cp -p -- /boot/config/go "$backup"
  cp -p -- /boot/config/go "$staged_go"
  printf 'Backup %s\nStaged copy %s\n' "$backup" "$staged_go"
)
```

Edit the staged copy, preserving the existing lines and adding this line in the normal startup path before any final `exit`. Replace `REPLACE_WITH_VERIFIED_ORIGINAL_SHA256` with your actual pin.

```bash
( /bin/bash /boot/config/unraid-api-polling-patch.sh boot 'REPLACE_WITH_VERIFIED_ORIGINAL_SHA256' ) >>/var/log/funraid-unraid-api-polling.log 2>&1 & # Funraid Unraid API state polling
```

Set `GO_BACKUP` and `GO_STAGED` to the paths printed above. Review the diff for the one intended addition, and confirm that it contains exactly one entry with your pin. Then install the validated copy, provided the live `go` file still matches its backup.

```bash
GO_BACKUP='/boot/config/go.before-funraid.REPLACE_WITH_PRINTED_SUFFIX'
GO_STAGED='/boot/config/go.funraid-stage.REPLACE_WITH_PRINTED_SUFFIX'
diff -u "$GO_BACKUP" "$GO_STAGED"
```

```bash
expected="( /bin/bash /boot/config/unraid-api-polling-patch.sh boot '$PIN' ) >>/var/log/funraid-unraid-api-polling.log 2>&1 & # Funraid Unraid API state polling"
[[ $PIN =~ ^[0-9a-f]{64}$ ]] &&
  [[ $(grep -cF 'unraid-api-polling-patch.sh' "$GO_STAGED") == 1 ]] &&
  grep -qFx "$expected" "$GO_STAGED" &&
  bash -n "$GO_STAGED" &&
  cmp -s /boot/config/go "$GO_BACKUP" &&
  chmod --reference=/boot/config/go "$GO_STAGED" &&
  mv -T -- "$GO_STAGED" /boot/config/go
```

After a normal reboot, inspect `/var/log/funraid-unraid-api-polling.log`, run pinned `status`, and repeat the independent readiness check. The hook skips the restart if the exact patch is already installed.

## Rollback and upgrades

If you added a boot entry, remove it first so it cannot reapply the patch. Use the same backup-and-stage procedure above with fresh filenames, then remove exactly the marked line from the staged copy. Review the diff for that one removal and use the following checks before replacing the live file. This preserves later edits to `go`. If the hook is still running from the current boot, let it finish before reverting.

```bash
if [[ -f "$GO_STAGED" ]] &&
   ! grep -qF 'unraid-api-polling-patch.sh' "$GO_STAGED" &&
   bash -n "$GO_STAGED" &&
   cmp -s /boot/config/go "$GO_BACKUP" &&
   chmod --reference=/boot/config/go "$GO_STAGED"; then
  mv -T -- "$GO_STAGED" /boot/config/go
fi
```

Set `PIN` to the original installation's recorded hash and revert. Confirm status reports `Pinned original bundle is installed` and run the independent readiness check again. If recovery fails, keep the output, log, and bundle backup for diagnosis.

```bash
bash /boot/config/unraid-api-polling-patch.sh revert "$PIN" &&
  bash /boot/config/unraid-api-polling-patch.sh status "$PIN"
```

An Unraid or API upgrade can change the bundle hash. Pinned apply and the boot hook leave unknown bundles alone. Revert also checks the current hash before restoring the saved original, which protects the upgraded bundle from a stale backup. After an upgrade, check whether the upstream fix resolves your issue. If you still need the workaround, verify the new original and supported watcher layout before updating the pin. Inspect any leftover backup or restart marker before reapplying.
