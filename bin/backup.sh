#!/usr/bin/bash
#
# backup.sh - Create an incremental, atomic snapshot of a directory,
#             with optional GPG encryption and retention.

set -euo pipefail

VERSION="0.1.0"
SCRIPT_NAME="$(basename "$0")"

# Defaults (can be overridden by config file, then by command-line options)
SOURCE_DIR=""
DEST_DIR=""
CONFIG_FILE=""
DRY_RUN=0
VERBOSE=0
VERIFY_PATH=""
MANIFEST=".manifest.sha256"
GPG_RECIPIENT=""
archive_tmp=""
KEEP=0    # 0 = keep everything

log() {
    local level="$1"; shift
    printf '[%s] %s: %s\n' "$(date '+%F %T')" "$level" "$*" >&2
}

die() {
    log ERROR "$*"
    exit 1
}

create_manifest() {
    (
        cd "$1"
        find . -type f ! -path "./$MANIFEST" -print0 | sort -z | xargs -0 -r sha256sum > "$MANIFEST"
    )
}

verify_snapshot() {
    [[ -f "$1/$MANIFEST" ]] || die "No manifest in: $1"
    (cd "$1" && sha256sum --check --quiet "$MANIFEST") || die "Verification FAILED: $1"
    log INFO "Verified: $1"
}

encrypt_snapshot() {
    local name archive
    name="$(basename "$1")"
    archive="$DEST_DIR/archives/$name.tar.gz.gpg"
    archive_tmp="$archive.tmp"

    mkdir -p "$DEST_DIR/archives"
    tar -C "$DEST_DIR" -czf - "$name" |
        gpg --batch --yes --encrypt --recipient "$GPG_RECIPIENT" --output "$archive_tmp"
    mv -- "$archive_tmp" "$archive"
    log INFO "Encrypted archive: $archive"
}

prune_snapshots() {
    local snapshots=() dir i
    for dir in "$DEST_DIR"/????-??-??_??-??-??; do
        [[ -d "$dir" ]] && snapshots+=("$dir")
    done

    for (( i = 0; i < ${#snapshots[@]} - KEEP; i++ )); do
        dir="${snapshots[i]}"
        rm -rf -- "$dir"
        rm -f -- "$DEST_DIR/archives/$(basename "$dir").tar.gz.gpg"
        log INFO "Pruned: $dir"
    done
}

usage() {
    cat << EOF
Usage: $SCRIPT_NAME -s SOURCE -d DEST [options]

Create a timestamped snapshot of SOURCE inside DEST.
Unchanged files are hardlinked to the previous snapshot.

Options:
  -s SOURCE   Directory to back up (required)
  -d DEST     Directory where snapshots are stored (required)
  -c FILE     Config file to load (optional)
  -e KEY      Also write an archive encrypted to this GPG key
  -r N        Keep only the newest N snapshots (0 = keep all)
  -k SNAPSHOT Verify a snapshot against its manifest
  -n          Dry run: show what would be copied, change nothing
  -v          Verbose rsync output
  -h          Show this help
  -V          Show version

Example:
  $SCRIPT_NAME -s ~/test-data -d ~/snapshots -e backup@example.com -r 7
EOF
}

# --- Pass 1: find the config file (-c) before anything else ---
# Order of precedence: defaults < config file < command-line options
for ((i = 1; i <= $#; i++)); do
    if [[ "${!i}" == "-c" ]]; then
        next=$((i + 1))
        CONFIG_FILE="${!next:-}"
    fi
done

if [[ -n "$CONFIG_FILE" ]]; then
    [[ -f "$CONFIG_FILE" ]] || die "Config file not found: $CONFIG_FILE"
    # shellcheck source=/dev/null
    source "$CONFIG_FILE"
fi

# --- Pass 2: parse options (these override the config file) ---
while getopts ":s:d:c:k:e:r:nvhV" opt; do
    case "$opt" in
        s) SOURCE_DIR="$OPTARG" ;;
        d) DEST_DIR="$OPTARG" ;;
        c) ;;  # already handled above
        e) GPG_RECIPIENT="$OPTARG" ;;
        r) KEEP="$OPTARG" ;;
        n) DRY_RUN=1 ;;
        v) VERBOSE=1 ;;
        k) VERIFY_PATH="$OPTARG" ;;
        h) usage; exit 0 ;;
        V) echo "$SCRIPT_NAME $VERSION"; exit 0 ;;
        :) die "Option -$OPTARG requires an argument" ;;
        \?) die "Unknown option: -$OPTARG (use -h for help)" ;;
    esac
done

if [[ -n "$VERIFY_PATH" ]]; then
    verify_snapshot "$VERIFY_PATH"
    exit 0
fi

# --- Validate ---
[[ -n "$SOURCE_DIR" ]] || { usage; die "Source directory (-s) is required"; }
[[ -n "$DEST_DIR" ]]   || { usage; die "Destination directory (-d) is required"; }
[[ -d "$SOURCE_DIR" ]] || die "Source is not a directory: $SOURCE_DIR"
[[ -r "$SOURCE_DIR" ]] || die "Source is not readable: $SOURCE_DIR"
[[ "$KEEP" =~ ^[0-9]+$ ]] || die "-r needs a whole number: $KEEP"
KEEP=$((10#$KEEP))

if [[ -n "$GPG_RECIPIENT" ]]; then
    gpg --list-keys "$GPG_RECIPIENT" >/dev/null 2>&1 || die "No GPG public key for: $GPG_RECIPIENT"
fi

# --- Prepare the destination and lock it ---
if (( ! DRY_RUN )); then
    mkdir -p "$DEST_DIR"
    exec 9>"$DEST_DIR/.lock"
    flock -n 9 || die "Another backup is already running"
fi

timestamp="$(date +%F_%H-%M-%S)"
snapshot_path="$DEST_DIR/$timestamp"
tmp_path="$snapshot_path.tmp"

[[ ! -e "$snapshot_path" ]] || die "Snapshot already exists: $snapshot_path"

rsync_opts=(-a)
(( DRY_RUN )) && rsync_opts+=(--dry-run -v)
(( VERBOSE )) && rsync_opts+=(-v)

# --- Find the newest completed snapshot (.tmp folders don't match) ---
previous=""
for dir in "$DEST_DIR"/????-??-??_??-??-??; do
    [[ -d "$dir" ]] && previous="$dir"
done

if [[ -n "$previous" ]]; then
    # A relative --link-dest is resolved from the target, so make it absolute
    rsync_opts+=(--link-dest="$(realpath "$previous")")
    log INFO "Linking against: $previous"
fi

log INFO "Source:      $SOURCE_DIR"
log INFO "Destination: $snapshot_path"

cleanup() {
    if [[ -d "$tmp_path" ]]; then
        rm -rf -- "$tmp_path"
    fi
    if [[ -n "$archive_tmp" ]]; then
        rm -f -- "$archive_tmp"
    fi
}

# Trailing slash on the source = copy the CONTENTS, not the folder itself
if (( DRY_RUN )); then
    rsync "${rsync_opts[@]}" "${SOURCE_DIR%/}/" "$snapshot_path/"
    log INFO "Dry run complete. Nothing was written."
else
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    rsync "${rsync_opts[@]}" "${SOURCE_DIR%/}/" "$tmp_path/"
    [[ ! -e "$tmp_path/$MANIFEST" ]] || die "Source already contains $MANIFEST"
    create_manifest "$tmp_path"
    mv -- "$tmp_path" "$snapshot_path"
    log INFO "Snapshot created: $snapshot_path"
    if [[ -n "$GPG_RECIPIENT" ]]; then
        encrypt_snapshot "$snapshot_path"
    fi
    if (( KEEP > 0 )); then
        prune_snapshots
    fi
fi
