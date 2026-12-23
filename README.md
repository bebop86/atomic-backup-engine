# Atomic Snapshot & Encrypted Backup Engine

> Atomic, incremental, encrypted backups in Bash.

![CI](https://github.com/bebop86/atomic-backup-engine/actions/workflows/ci.yml/badge.svg)

## Features
- Incremental snapshots using rsync hardlinks
- Atomic snapshots: a failed run never leaves a partial one under the final name
- Lock file to prevent overlapping runs
- SHA-256 manifests and verification
- Optional GPG public-key encrypted archives
- Retention policy and daily systemd timer
- shellcheck, bats tests and GitHub Actions CI

## Architecture
```
source → rsync → snapshot.tmp → manifest → mv → snapshot
                                                 ├→ tar | gpg → archive
                                                 └→ retention
```

## Requirements
Linux, Bash, rsync, flock, GNU coreutils, tar and GnuPG. Tests need bats and shellcheck.

## Usage
```bash
git clone https://github.com/bebop86/atomic-backup-engine.git
cd atomic-backup-engine
bin/backup.sh -s ~/test-data -d ~/snapshots -e backup@example.com -r 7
```

| Option | Meaning |
|---|---|
| `-s DIR` | Source directory |
| `-d DIR` | Destination directory |
| `-c FILE` | Config file |
| `-e KEY` | Encrypt an archive to this GPG key |
| `-r N` | Keep the newest N snapshots (0 = all) |
| `-k SNAPSHOT` | Verify a snapshot |
| `-n` / `-v` | Dry run / verbose |
| `-h` / `-V` | Help / version |

## Sample output
```
INFO: Snapshot created: /home/tak/snapshots/2026-12-23_22-12-12
INFO: Encrypted archive: /home/tak/snapshots/archives/2026-12-23_22-12-12.tar.gz.gpg
```

## Restore
```bash
restore=$(mktemp -d)
gpg --decrypt ARCHIVE.tar.gz.gpg | tar -xzf - -C "$restore"
bin/backup.sh -k "$restore"/*
```

## Scheduling
Create `~/.config/atomic-backup/backup.conf`:
```bash
SOURCE_DIR="$HOME/test-data"
DEST_DIR="$HOME/snapshots"
GPG_RECIPIENT="backup@example.com"
KEEP=7
```
The service expects the repo in `~/projects/atomic-backup-engine`.
```bash
mkdir -p ~/.config/systemd/user
cp systemd/atomic-backup.* ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now atomic-backup.timer
```

## Design decisions
- **Hardlinks:** each snapshot looks complete, but unchanged files are stored once.
- **Temp then rename:** `mv` on the same filesystem is atomic.
- **Public-key encryption:** unattended backups need no passphrase.

## Limitations
- Local snapshots are not encrypted, only the archives.
- The manifest detects changed or missing files, not added ones, and is not signed.
- The config file is executed as Bash, so use only trusted files.

## Development
```bash
make check
```

## License
MIT
