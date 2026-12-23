lint:
	shellcheck bin/backup.sh

test:
	bats tests/

check: lint test

.PHONY: lint test check
