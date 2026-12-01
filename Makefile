PREFIX ?= $(HOME)/.local
BINDIR := $(PREFIX)/bin
ZSHDIR := $(PREFIX)/share/zsh/site-functions

.PHONY: lint test smoke install uninstall

lint:
	shellcheck qvm tests/smoke.sh tests/qvm.bats
	shfmt -i 2 -ci -d qvm tests/smoke.sh
	zsh -n completions/_qvm

test:
	bats tests

# Creates, uses and deletes a real VM; needs macOS on Apple Silicon, QEMU and network access.
smoke:
	tests/smoke.sh

install:
	install -d "$(BINDIR)" "$(ZSHDIR)"
	install -m 0755 qvm "$(BINDIR)/qvm"
	install -m 0644 completions/_qvm "$(ZSHDIR)/_qvm"

uninstall:
	rm -f "$(BINDIR)/qvm" "$(ZSHDIR)/_qvm"
