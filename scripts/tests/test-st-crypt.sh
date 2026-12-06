#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_PATH="$SCRIPT_DIR/../sh_ext_all/scripts/st-crypt.sh"
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"' EXIT

mkdir "$TEMP_DIR/bin"
cat > "$TEMP_DIR/bin/lsblk" <<'EOF'
#!/usr/bin/env bash
case "$*" in
    "-dn -o TYPE /dev/sdb"|"-dn -o TYPE /dev/nvme0n1")
        printf 'disk\n'
        ;;
    "-dn -o TYPE /dev/sdb2")
        printf 'part\n'
        ;;
    "-dn -o TYPE /dev/without-partition-2")
        printf 'disk\n'
        ;;
    "-nrpo NAME,PARTN /dev/sdb")
        printf '/dev/sdb1 1\n/dev/sdb2 2\n'
        ;;
    "-nrpo NAME,PARTN /dev/nvme0n1")
        printf '/dev/nvme0n1p1 1\n/dev/nvme0n1p2 2\n'
        ;;
    "-nrpo NAME,PARTN /dev/without-partition-2")
        printf '/dev/without-partition-2p1 1\n'
        ;;
    *)
        exit 2
        ;;
esac
EOF
chmod +x "$TEMP_DIR/bin/lsblk"
PATH="$TEMP_DIR/bin:$PATH"

# shellcheck disable=SC1090
source "$SCRIPT_PATH"

message() {
    printf '%s\n' "$2" >&2
}

assert_resolves_to() {
    local device="$1"
    local expected="$2"
    local actual

    actual="$(resolve_open_device "$device")"
    if [[ "$actual" != "$expected" ]]; then
        printf 'Expected %s to resolve to %s, got %s\n' "$device" "$expected" "$actual" >&2
        exit 1
    fi
}

assert_resolves_to /dev/sdb /dev/sdb2
assert_resolves_to /dev/nvme0n1 /dev/nvme0n1p2
assert_resolves_to /dev/sdb2 /dev/sdb2

if resolve_open_device /dev/without-partition-2 >/dev/null 2>"$TEMP_DIR/error"; then
    printf 'Expected missing partition 2 to fail\n' >&2
    exit 1
fi
if ! grep -q 'Encrypted data partition 2 not found' "$TEMP_DIR/error"; then
    printf 'Expected a clear error for a disk without partition 2\n' >&2
    exit 1
fi

SUDO_LOG="$TEMP_DIR/sudo.log"
# shellcheck disable=SC2034
TCPLAY_BIN="mock-tcplay"
sudo() {
    printf '%s\n' "$*" >> "$SUDO_LOG"
    if [[ "${SUDO_FAIL_MOUNT:-0}" == 1 && "$1" == "mount" ]]; then
        return 1
    fi
}
prompt_for_password() {
    printf 'test-passphrase'
}
mountpoint() {
    return 1
}

unset SUDO_USER SUDO_UID DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
open /dev/sdb test-mapping "$TEMP_DIR/mount" >/dev/null 2>&1
if ! grep -Fq 'mock-tcplay -p -m test-mapping -d /dev/sdb2' "$SUDO_LOG"; then
    printf 'Expected tcplay to open partition 2 of the selected disk\n' >&2
    exit 1
fi

cat > "$TEMP_DIR/bin/id" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == "-u" && "$2" == "test-desktop" ]] && printf '1001\n'
EOF
cat > "$TEMP_DIR/bin/getent" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == "passwd" && "$2" == "test-desktop" ]] &&
    printf 'test-desktop:x:1001:1001:Test User:/home/test-desktop:/bin/bash\n'
EOF
cat > "$TEMP_DIR/bin/runuser" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$RUNUSER_LOG"
exit "${RUNUSER_EXIT:-0}"
EOF
chmod +x "$TEMP_DIR/bin/id" "$TEMP_DIR/bin/getent" "$TEMP_DIR/bin/runuser"

if ! open_mountpoint_in_file_manager "$TEMP_DIR/mount" >"$TEMP_DIR/headless" 2>&1; then
    printf 'Expected headless file-manager launch to be non-fatal\n' >&2
    exit 1
fi
if ! grep -Fq "$TEMP_DIR/mount" "$TEMP_DIR/headless" || [[ -e "$TEMP_DIR/runuser.log" ]]; then
    printf 'Expected headless mode to report the mount path without launching a file manager\n' >&2
    exit 1
fi

export SUDO_USER=test-desktop
export SUDO_UID=1001
export DISPLAY=:77
export XAUTHORITY=/tmp/test-xauthority
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1001/bus
export RUNUSER_LOG="$TEMP_DIR/runuser.log"
open_mountpoint_in_file_manager "$TEMP_DIR/mount" >"$TEMP_DIR/opened" 2>&1
if ! grep -Fq -- '-u test-desktop -- env HOME=/home/test-desktop DISPLAY=:77' "$RUNUSER_LOG" ||
    ! grep -Fq "xdg-open $TEMP_DIR/mount" "$RUNUSER_LOG"; then
    printf 'Expected xdg-open to run as the invoking desktop user for the mount path\n' >&2
    exit 1
fi

export RUNUSER_EXIT=1
if ! open_mountpoint_in_file_manager "$TEMP_DIR/mount" >"$TEMP_DIR/opener-failed" 2>&1; then
    printf 'Expected an opener failure to leave the mount successful\n' >&2
    exit 1
fi
if ! grep -q 'file manager could not be opened' "$TEMP_DIR/opener-failed"; then
    printf 'Expected a clear fallback message when the file manager cannot start\n' >&2
    exit 1
fi

launch_count="$(wc -l < "$RUNUSER_LOG")"
export SUDO_FAIL_MOUNT=1
if open /dev/sdb test-failed-mount "$TEMP_DIR/mount" >/dev/null 2>&1; then
    printf 'Expected a failed mount to fail the Open operation\n' >&2
    exit 1
fi
if [[ "$(wc -l < "$RUNUSER_LOG")" != "$launch_count" ]]; then
    printf 'Expected a failed mount not to launch the file manager\n' >&2
    exit 1
fi

printf 'st-crypt partition and directory-open tests passed\n'
