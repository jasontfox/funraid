#!/bin/bash
# Hash-pinned workaround for the Unraid API state-file watcher (unraid/api#1788).

log() {
    printf '%s\n' "$*" >&2
    logger -t funraid-polling-patch -- "$*" 2>/dev/null || true
}

regular_file() {
    [[ -f $1 && ! -L $1 ]]
}

exists() {
    [[ -e $1 || -L $1 ]]
}

digest() {
    local result
    regular_file "$1" && result=$(sha256sum -- "$1") || return 1
    printf '%s\n' "${result%% *}"
}

probe_api() {
    local status
    status=$(curl -q --silent --output /dev/null --write-out '%{http_code}' --max-time 2 \
        --unix-socket "$socket" --noproxy '*' --header 'Content-Type: application/json' \
        --data '{"query":"{__typename}"}' http://localhost/graphql) && [[ $status == 200 ]]
}

wait_for_api() {
    local deadline=$((SECONDS + 60))
    until probe_api; do
        (( SECONDS < deadline )) || return 1
        sleep 2
    done
}

restart_api() {
    local rc=0
    timeout -k 5 60 "$api_cli" restart 9>&- || rc=$?
    if (( rc != 0 )); then
        log "API restart command failed (exit $rc)"
        return 1
    fi
    if ! wait_for_api; then
        log "API failed to respond on $socket after restart"
        return 1
    fi
}

generate_patch() {
    timeout -k 5 30 "$node" - "$1" > "$2" <<'JS'
const { readFileSync } = require('node:fs');
const source = readFileSync(process.argv[2], 'utf8');
const fail = message => { console.error(message); process.exit(1); };
const definitions = [...source.matchAll(/^const chokidarOptionsForStateKey = [^\r\n]*=>[ \t]*\(\{\r?$/gm)];
const managers = [...source.matchAll(/^class StateManager\b/gm)];
if (definitions.length !== 1 || managers.length !== 1 || definitions[0].index >= managers[0].index) {
    fail('Expected one state watcher options function before StateManager');
}
const start = definitions[0].index;
const beforeManager = source.slice(start, managers[0].index);
const end = beforeManager.search(/^[ \t]*\}\);\r?$/m);
if (end < 0) fail('Expected the end of the state watcher options function');
const options = beforeManager.slice(0, end);
const target = /^([ \t]+)usePolling: CHOKIDAR_USEPOLLING(,?)([ \t]*\r?)$/gm;
const matches = [...options.matchAll(target)];
const existingInterval = /^([ \t]+)interval: 10_?000,?[ \t]*\r?$/m.exec(options);
if (matches.length !== 1 || !existingInterval || existingInterval.index >= matches[0].index) {
    fail('Expected one state watcher polling assignment after the 10-second interval');
}
const assignment = matches[0];
const between = options.slice(existingInterval.index + existingInterval[0].length, assignment.index);
const after = options.slice(assignment.index + assignment[0].length);
if (!/^\n[ 	]*\} : \{\r?\n$/.test(between) || !/^\n[ 	]*\},?\r?\n$/.test(after)) {
    fail('Expected the polling assignment in the fallback branch of the state watcher options');
}
const patched = options.replace(target, (_, indent, comma, ending) =>
    `${indent}usePolling: true, interval: 1000${comma} /* funraid-polling-patch */${ending}`);
process.stdout.write(source.slice(0, start) + patched + source.slice(start + end));
JS
}

prepare_candidate() {
    local original=$1
    candidate=$(mktemp -- "${main}.funraid-polling.XXXXXXXX.js") &&
        cp -p -- "$original" "$candidate" &&
        generate_patch "$original" "$candidate" &&
        touch -r "$original" -- "$candidate" &&
        timeout -k 5 30 "$node" --check "$candidate" &&
        patched_hash=$(digest "$candidate") &&
        [[ $patched_hash != "$pin" ]]
}

install_original() {
    local restore
    [[ $(digest "$main") == "$patched_hash" && $(digest "$backup") == "$pin" ]] || return 1
    restore=$(mktemp -- "${main}.funraid-polling.XXXXXXXX.js") || return 1
    if cp -p -- "$backup" "$restore" && [[ $(digest "$restore") == "$pin" ]] &&
        [[ $(digest "$main") == "$patched_hash" ]] && mv -fT -- "$restore" "$main"; then
        return 0
    fi
    rm -f -- "$restore"
    return 1
}

record_restart() {
    # The lock serializes all instances. Noclobber leaves any unexpected marker intact.
    (set -o noclobber; printf '%s\n' "$pin" > "$pending")
}

finish_revert() {
    if restart_api && [[ $(digest "$main") == "$pin" ]]; then
        rm -- "$pending" && rm -- "$backup" || return 1
        log "Original bundle restored and API responding"
        return 0
    fi
    log "Could not confirm that the pinned original bundle is installed and the API is responding"
    log "Kept restart marker and backup"
    return 1
}

apply_patch() {
    if [[ $current_hash == "$patched_hash" ]]; then
        if exists "$pending"; then
            log "An earlier restart is unconfirmed. Revert the patch before trying again"
            return 1
        fi
        log "Polling patch already applied"
        return 0
    fi
    if exists "$backup" || exists "$pending"; then
        log "Original bundle already on disk with leftover patch files. Resolve with revert"
        return 1
    fi

    local staged_backup
    staged_backup=$(mktemp -- "${main}.funraid-polling.XXXXXXXX.js") || return 1
    if ! cp -p -- "$main" "$staged_backup" || [[ $(digest "$staged_backup") != "$pin" ]] ||
        ! ln -T -- "$staged_backup" "$backup"; then
        rm -f -- "$staged_backup"
        log "Could not save pinned original bundle"
        return 1
    fi
    rm -- "$staged_backup" || return 1
    if ! record_restart || [[ $(digest "$main") != "$pin" ]] ||
        ! mv -fT -- "$candidate" "$main"; then
        log "Could not install patched bundle. Revert can recover a matching original"
        return 1
    fi
    if restart_api && [[ $(digest "$main") == "$patched_hash" ]]; then
        rm -- "$pending" || return 1
        log "Polling patch applied and API responding"
        return 0
    fi
    log "Apply failed. Attempting original bundle recovery"
    if install_original; then
        finish_revert || log "Apply recovery failed"
    else
        log "Original bundle recovery refused or failed. Kept backup and restart marker"
    fi
    return 1
}

revert_patch() {
    if [[ $current_hash == "$pin" ]]; then
        if exists "$pending"; then
            finish_revert
        elif exists "$backup"; then
            rm -- "$backup" && log "Original bundle already on disk. Removed matching leftover backup"
        else
            log "Original bundle already installed"
        fi
        return $?
    fi
    if ! exists "$pending"; then
        record_restart || return 1
    fi
    if ! install_original; then
        log "Could not restore original bundle. Kept backup and restart marker"
        return 1
    fi
    finish_revert
}

inspect_bundle() {
    current_hash=$(digest "$main") || { log "Cannot hash API bundle at $main"; return 1; }
    if [[ -z $pin ]]; then
        printf 'Bundle SHA-256: %s\n' "$current_hash"
        if exists "$backup"; then
            local backup_hash
            backup_hash=$(digest "$backup") || { log "Cannot hash backup at $backup"; return 1; }
            printf 'Backup SHA-256: %s\n' "$backup_hash"
        fi
        if exists "$pending"; then
            log "Restart is unconfirmed"
        fi
        return 0
    fi

    local original=$main
    if exists "$backup"; then
        if [[ $(digest "$backup") != "$pin" ]]; then
            log "Original backup does not match pin $pin"
            return 1
        fi
        original=$backup
    elif [[ $current_hash != "$pin" ]]; then
        log "Unknown bundle $current_hash. Expected original $pin and found no matching backup"
        return 1
    fi

    if exists "$pending" &&
        { ! regular_file "$pending" || [[ $(cat -- "$pending") != "$pin" || $original != "$backup" ]]; }; then
        log "Restart marker does not match a pinned backup"
        return 1
    fi

    if [[ $action == revert && $current_hash == "$pin" ]]; then
        return 0
    fi
    if ! prepare_candidate "$original"; then
        log "Could not generate and syntax-check the patch for $pin"
        return 1
    fi
    if [[ $current_hash != "$pin" && $current_hash != "$patched_hash" ]]; then
        log "Unknown bundle $current_hash. Expected original $pin or its exact patch $patched_hash"
        return 1
    fi
}

wait_for_boot() {
    local deadline=$((SECONDS + 600))
    until regular_file "$main" && probe_api; do
        if (( SECONDS >= deadline )); then
            log "API bundle or socket did not become available during boot"
            return 1
        fi
        sleep 5
    done
}

run() {
    action=${1:-}
    pin=${2:-}
    if [[ $# -gt 2 ]] ||
        { [[ $action != status || $# == 2 ]] && [[ ! $pin =~ ^[0-9a-f]{64}$ ]]; }; then
        log "Usage: $0 status [EXPECTED_ORIGINAL_SHA256] | {apply|revert|boot} EXPECTED_ORIGINAL_SHA256"
        return 2
    fi
    case "$action" in
        boot) wait_for_boot || return 1 ;;
        status|apply|revert) ;;
        *) log "Unknown action: $action"; return 2 ;;
    esac
    exec 9<>"$lock" && flock -w 150 9 || { log "Could not lock $lock"; return 1; }
    trap 'if [[ -n ${candidate:-} ]]; then rm -f -- "$candidate"; fi' EXIT
    inspect_bundle || return 1
    case "$action" in
        apply|boot) apply_patch ;;
        revert) revert_patch ;;
        status)
            if [[ -n $pin ]]; then
                if [[ $current_hash == "$pin" ]]; then
                    log "Pinned original bundle is installed ($current_hash)"
                else
                    log "Exact polling patch is installed ($current_hash)"
                fi
                if exists "$pending"; then
                    log "Restart is unconfirmed"
                    return 1
                fi
            fi
            ;;
    esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    set -u
    if (( EUID != 0 )); then
        printf 'Run this script as root on the Unraid server.\n' >&2
        exit 1
    fi
    export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
    unset NODE_OPTIONS NODE_PATH
    umask 077
    main=/usr/local/unraid-api/dist/main.js
    backup="$main.funraid-polling-original"
    pending="$main.funraid-polling-restart"
    lock=/var/run/funraid-polling-patch.lock
    socket=/run/unraid-api.sock
    node=/usr/local/bin/node
    api_cli=/usr/local/sbin/unraid-api
    run "$@"
fi
