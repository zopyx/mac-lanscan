# NetScope — build entry points.
#
#   make          build the .app bundle (same as `make app`)
#   make build    plain `swift build -c release` (no bundle)
#   make app      package build/NetScope.app (release, signed ad-hoc)
#   make icon     regenerate Artwork/NetScope.icns
#   make dmg      build + build/NetScope-<version>.dmg
#   make test     swift test
#   make run      build the bundle and open it
#   make clean    remove build/ and generated artwork, keep .build/
#
# Every target is a thin wrapper around scripts/ so the shell scripts stay the
# single source of truth (and work without make, e.g. in CI).

SHELL := /bin/bash
ROOT  := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

VERSION     ?= 1.0.0
BUILD_DIR   ?= $(ROOT)/build
SWIFT       ?= swift

export VERSION BUILD_DIR

.DEFAULT_GOAL := app
.PHONY: all build app icon dmg test run clean help

all: app

build:
	$(SWIFT) build -c release

app:
	./scripts/build-app.sh

icon:
	$(SWIFT) scripts/make-icon.swift

dmg:
	./scripts/make-dmg.sh

test:
	$(SWIFT) test

run: app
	open "$(BUILD_DIR)/NetScope.app"

# Deliberately keeps .build/: re-downloading and re-compiling SwiftPM
# dependencies for a clean is a waste of several minutes.
clean:
	rm -rf "$(BUILD_DIR)"
	rm -rf "$(ROOT)/Artwork/NetScope.iconset"
	@echo "cleaned build/ and Artwork/NetScope.iconset (.build/ kept)"

help:
	@sed -n '2,12p' "$(ROOT)/Makefile" | sed 's/^# \{0,1\}//'
