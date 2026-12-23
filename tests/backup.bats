#!/usr/bin/env bats

setup() {
    SCRIPT="$BATS_TEST_DIRNAME/../bin/backup.sh"
    WORK="$(mktemp -d)"
    mkdir "$WORK/src"
    echo "hello" > "$WORK/src/file.txt"
}

teardown() {
    rm -rf -- "$WORK"
}

backup() {
    "$SCRIPT" -s "$WORK/src" -d "$WORK/dest" "$@"
}

@test "creates a snapshot that verifies" {
    run backup
    [ "$status" -eq 0 ]
    run "$SCRIPT" -k "$WORK"/dest/????-*
    [ "$status" -eq 0 ]
}

@test "verify fails on a changed file" {
    backup
    echo "tampered" > "$(echo "$WORK"/dest/????-*)/file.txt"
    run "$SCRIPT" -k "$WORK"/dest/????-*
    [ "$status" -eq 1 ]
}

@test "retention keeps only N snapshots" {
    backup; sleep 1; backup; sleep 1
    backup -r 2
    snaps=("$WORK"/dest/????-*)
    [ "${#snaps[@]}" -eq 2 ]
}

@test "rejects a bad -r value" {
    run backup -r abc
    [ "$status" -eq 1 ]
}

@test "creates an encrypted archive" {
    export GNUPGHOME="$WORK/gnupg"
    mkdir -m 700 "$GNUPGHOME"
    gpg --batch --passphrase '' --quick-generate-key test@example.com default default never 3>&-
    run backup -e test@example.com
    gpgconf --kill all
    [ "$status" -eq 0 ]
    [ -f "$(echo "$WORK"/dest/archives/*.gpg)" ]
}
