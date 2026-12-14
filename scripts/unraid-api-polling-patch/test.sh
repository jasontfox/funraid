#!/bin/bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
source ./unraid-api-polling-patch.sh

test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
main="$test_dir/main.js"
backup="$main.funraid-polling-original"
pending="$main.funraid-polling-restart"
lock="$test_dir/lock"
socket="$test_dir/api.sock"
node=$(command -v node)
api_cli="$test_dir/api"
export restart_log="$test_dir/restarts"
export restart_failures="$test_dir/failures"
export restart_unready="$test_dir/unready"

cat > "$api_cli" <<'MOCK'
#!/bin/bash
[[ $1 == restart ]] || exit 2
echo restart >> "$restart_log"
failure_count=$(cat "$restart_failures")
if (( failure_count > 0 )); then
    echo "$((failure_count - 1))" > "$restart_failures"
    exit 42
fi
exit 0
MOCK
chmod +x "$api_cli"

# Limit the mock to the readiness boundary while exercising the real timeout,
# CLI exit handling, input validation, hashing, syntax checking, and renames.
probe_api() { [[ ! -f $restart_unready ]]; }
wait_for_api() { probe_api; }
log() { printf '%s\n' "$*" >&2; }
invoke() { (run "$@"); }
reject() {
    if invoke "$@"; then
        echo "Unexpected success: $*" >&2
        exit 1
    fi
}
has_restarts() { [[ $(wc -l < "$restart_log") -eq $1 ]]; }

cat > "$test_dir/original.js" <<'JS'
const CHOKIDAR_USEPOLLING = false;
const watcherBefore = {
    usePolling: CHOKIDAR_USEPOLLING
};
const POLLED_STATE_KEY_SET = new Set(['disks', 'shares']);
const ATOMIC_REPLACEMENT_WINDOW_MS = 200;
const chokidarOptionsForStateKey = (key)=>({
        atomic: ATOMIC_REPLACEMENT_WINDOW_MS,
        ignoreInitial: true,
        ...POLLED_STATE_KEY_SET.has(key) ? {
            usePolling: true,
            interval: 10_000
        } : {
            usePolling: CHOKIDAR_USEPOLLING
        }
    });
class StateManager {}
const notificationWatcher = {
    usePolling: CHOKIDAR_USEPOLLING
};
JS
sed '/^const chokidarOptionsForStateKey/,/^class StateManager/ s/usePolling: CHOKIDAR_USEPOLLING$/usePolling: true, interval: 1000 \/\* funraid-polling-patch \*\//' \
    "$test_dir/original.js" > "$test_dir/patched.js"
expected_original=$(digest "$test_dir/original.js")
wrong_pin=$(printf '%064d' 0)

reset_fixture() {
    rm -f -- "$backup" "$pending" "$restart_unready"
    cp -- "$test_dir/original.js" "$main"
    chmod 0640 "$main"
    touch -d '2026-01-01T00:00:00Z' "$main"
    : > "$restart_log"
    echo 0 > "$restart_failures"
}

reset_fixture
metadata=$(stat -c '%a:%u:%g:%Y' "$main")
invoke status
invoke status "$expected_original"
reject apply
reject apply "$wrong_pin"
invoke apply "$expected_original"
cmp "$main" "$test_dir/patched.js"
[[ $(stat -c '%a:%u:%g:%Y' "$main") == "$metadata" ]]
invoke status "$expected_original"
invoke apply "$expected_original"
invoke boot "$expected_original"
has_restarts 1

cp -- "$test_dir/original.js" "$test_dir/foreign.js"
echo '// foreign' >> "$test_dir/foreign.js"
cp -- "$test_dir/foreign.js" "$main"
reject revert "$expected_original"
cmp "$main" "$test_dir/foreign.js"
cp -- "$test_dir/patched.js" "$main"
cp -- "$test_dir/foreign.js" "$backup"
reject revert "$expected_original"
cmp "$main" "$test_dir/patched.js"
cp -- "$test_dir/original.js" "$backup"
invoke revert "$expected_original"
[[ $(digest "$main") == "$expected_original" && ! -e $backup && ! -e $pending ]]
invoke revert "$expected_original"
has_restarts 2

reset_fixture
echo 1 > "$restart_failures"
reject apply "$expected_original"
[[ $(digest "$main") == "$expected_original" && ! -e $backup && ! -e $pending ]]
has_restarts 2

reset_fixture
touch "$restart_unready"
reject apply "$expected_original"
[[ $(digest "$main") == "$expected_original" && -f $backup && -f $pending ]]
has_restarts 2
reject status "$expected_original"
rm -- "$restart_unready"
invoke revert "$expected_original"
[[ ! -e $backup && ! -e $pending ]]
has_restarts 3

reset_fixture
invoke apply "$expected_original"
echo 1 > "$restart_failures"
reject revert "$expected_original"
[[ $(digest "$main") == "$expected_original" && -f $backup && -f $pending ]]
has_restarts 2
invoke revert "$expected_original"
[[ ! -e $backup && ! -e $pending ]]
has_restarts 3

reset_fixture
invoke boot "$expected_original"
cmp "$main" "$test_dir/patched.js"
has_restarts 1

for defect in ambiguous-target invalid-syntax absent-target; do
    reset_fixture
    case "$defect" in
        ambiguous-target)
            sed -i '/^            usePolling: CHOKIDAR_USEPOLLING$/i\            usePolling: CHOKIDAR_USEPOLLING,' "$main"
            ;;
        invalid-syntax) echo 'const = ;' >> "$main" ;;
        absent-target) sed -i 's/CHOKIDAR_USEPOLLING/OTHER_OPTION/g' "$main" ;;
    esac
    defective_digest=$(digest "$main")
    reject apply "$defective_digest"
    [[ $(digest "$main") == "$defective_digest" && ! -e $backup && ! -e $pending ]]
    has_restarts 0
done

echo 'Polling patch regression checks passed'
