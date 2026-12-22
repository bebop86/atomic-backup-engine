# Atomic Snapshot & Encrypted Backup Engine

> Atomic, incremental, encrypted backups in pure Bash.

**Status:** 🚧 In development

## Goals
- Incremental snapshots using rsync hardlinks
- Atomic: a failed run never leaves a partial snapshot
- SHA-256 integrity manifests and verification
- GPG-encrypted archives
- Retention policy and systemd timer automation

## Roadmap
- [ ] Stage 1: Basic snapshot
- [ ] Stage 2: Incremental snapshots (`--link-dest`)
- [ ] Stage 3: Atomic writes, locking, cleanup traps
- [ ] Stage 4: Integrity manifests and `verify`
- [ ] Stage 5: Encryption
- [ ] Stage 6: Retention and automation
- [ ] Stage 7: Tests, CI, documentation

## Usage
Coming soon.

## License
MIT
