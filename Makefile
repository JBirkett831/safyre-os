# Safyre OS build and test entry points. Run `make help` for a list.
SHELL := /bin/bash
FEDORA ?= $(shell rpm -E %fedora)
IMAGE  ?= registry.fedoraproject.org/fedora:$(FEDORA)
OUT    ?= $(CURDIR)/build/srpms
SPECS  := $(wildcard packages/*/*.spec)
SHELL_FILES := $(wildcard scripts/*.sh scripts/lib/*.sh scripts/session/* tests/*.sh tests/identity/*.sh tests/vm/*.sh tests/helpers/*.bash images/local-repo.sh images/build.sh images/check-image.sh images/config.sh images/mac/build.sh images/mac/make-package.sh images/mac/supported-fw.sh images/mac/check-image.sh images/mac/platform-hash.sh images/mac/config.sh images/mac/root/usr/libexec/safyre-root-uuid images/mac/root/usr/lib/dracut/modules.d/90safyre-root-uuid/module-setup.sh images/root/usr/libexec/safyre-install-post packages/*/*.sh packages/safnet-search/safnet-search-check packages/safyre-release-identity/safyre-boot-name.in packages/safyre-release-identity-fedora/upstream.env)

.PHONY: help lint iso check-iso mac-image check-mac-image test-scripts test-packages test-install-package test-removal test-identity availability srpms clean

help:
	@echo "make lint           ShellCheck on all scripts, rpmlint on all specs"
	@echo "make test-scripts   bats tests for install/uninstall/session scripts and the ISO overlay (no root)"
	@echo "make test-packages  build every RPM in a Fedora $(FEDORA) container, install, test"
	@echo "make test-install-package  build safyre-settings + safyre-install from git (SAFYRE_SETTINGS_SRC, _REF), install, check"
	@echo "make test-removal   (aarch64) remove Plasma, restore it, remove Safyre, in a Fedora Asahi Remix KDE container"
	@echo "make test-identity  (aarch64) Asahi basic identity -> Safyre's, upgrade paths (dnf + PackageKit)"
	@echo "make availability   markdown table of which apps exist for aarch64/x86_64"
	@echo "make srpms OUT=dir  one source RPM per package (used by COPR)"
	@echo "make iso ARCH=x     live ISO into build/iso (privileged podman, this machine's arch; ~25 GB free disk)"
	@echo "make check-iso ISO=file  check a live ISO (images/check-image.sh, unprivileged container)"
	@echo "make mac-image      (aarch64) Mac image (Asahi installer zip + installer_data.json) into build/mac (privileged podman; ~15 GB free disk; CI builds it)"
	@echo "make check-mac-image ZIP=file [JSON=file]  check a Mac image (images/mac/check-image.sh, unprivileged container)"

lint:
	shellcheck -x $(SHELL_FILES)
ifneq ($(SPECS),)
	SAFYRE_SPEC_LINT=1 rpmlint -c rpmlint.toml $(SPECS)
endif

test-scripts:
	bats tests/scripts tests/images

test-packages:
	podman run --rm --pull=missing \
	  -v "$(CURDIR)":/src:ro,z \
	  -v safyre-dnf-cache:/var/cache/libdnf5:z \
	  $(IMAGE) /src/tests/in-container.sh

# safyre-install is built from git (images/local-repo.sh), not the pinned
# commit, until Task 8 re-pins. SAFYRE_SETTINGS_SRC: a local checkout (its
# committed branch SAFYRE_SETTINGS_REF) or a git URL.
SAFYRE_SETTINGS_SRC ?= https://github.com/JBirkett831/safyre-settings
SAFYRE_SETTINGS_REF ?= iso
# A local checkout may be a git worktree (its .git points outside), so it is
# cloned to build/settings.git (committed state only) and read from there.
test-install-package:
ifneq ($(wildcard $(SAFYRE_SETTINGS_SRC)/.),)
	rm -rf build/settings.git
	git clone -q --bare "$(SAFYRE_SETTINGS_SRC)" build/settings.git
endif
	podman run --rm --pull=missing \
	  -v "$(CURDIR)":/src:ro,z \
	  -e SAFYRE_SETTINGS_GIT=$(if $(wildcard $(SAFYRE_SETTINGS_SRC)/.),/src/build/settings.git,$(SAFYRE_SETTINGS_SRC)) \
	  -e SAFYRE_SETTINGS_REF=$(SAFYRE_SETTINGS_REF) \
	  -v safyre-dnf-cache:/var/cache/libdnf5:z \
	  $(IMAGE) /src/tests/in-container.sh install

test-removal:
ifeq ($(shell uname -m),aarch64)
	podman run --rm --pull=missing \
	  -v "$(CURDIR)":/src:ro,z \
	  -v safyre-dnf-cache:/var/cache/libdnf5:z \
	  $(IMAGE) /src/tests/in-container.sh removal
else
	@echo "test-removal needs an aarch64 host (Asahi packages)"
endif

test-identity:
ifeq ($(shell uname -m),aarch64)
	podman run --rm --pull=missing \
	  -v "$(CURDIR)":/src:ro,z \
	  -v safyre-dnf-cache:/var/cache/libdnf5:z \
	  $(IMAGE) /src/tests/in-container.sh identity
else
	@echo "test-identity needs an aarch64 host (Asahi packages)"
endif

availability:
	@scripts/check-availability.sh

# Live ISO (kiwi). Needs root inside the container (loop devices, chroot), so
# podman runs privileged; build/iso/work holds kiwi's image root.
# ISO_PACKAGES=--copr-only skips building Safyre packages from this checkout.
ARCH ?= $(shell uname -m)
ISO_PACKAGES ?= --local-packages
ROOT_PODMAN ?= $(if $(filter 0,$(shell id -u)),podman,sudo podman)
iso:
	mkdir -p build/iso/work
	$(ROOT_PODMAN) run --rm --privileged --pull=missing \
	  -v "$(CURDIR)":/src:z -v "$(CURDIR)/build/iso/work":/work:z \
	  registry.fedoraproject.org/fedora:45 \
	  /src/images/build.sh $(ARCH) /src/build/iso $(ISO_PACKAGES)

check-iso:
	@test -n "$(ISO)" || { echo "usage: make check-iso ISO=path/to.iso"; exit 2; }
	podman run --rm --pull=missing -v "$(abspath $(dir $(ISO)))":/iso:ro,z -v "$(CURDIR)/images":/images:ro,z \
	  registry.fedoraproject.org/fedora:45 bash -c \
	  'dnf -y -q install xorriso mtools erofs-utils >/dev/null && /images/check-image.sh "/iso/$(notdir $(ISO))"'

# Mac image (kiwi oem + make-package.sh). Privileged with the host's /dev:
# kiwi loop-mounts the disk and needs the partition nodes udev makes.
MAC_PACKAGES ?= --copr-only
mac-image:
	mkdir -p build/mac/work
	$(ROOT_PODMAN) run --rm --privileged --pull=missing -v /dev:/dev \
	  -v "$(CURDIR)":/src:z -v "$(CURDIR)/build/mac/work":/work:z \
	  registry.fedoraproject.org/fedora:45 \
	  /src/images/mac/build.sh /src/build/mac $(MAC_PACKAGES)

JSON ?= $(dir $(ZIP))installer_data.json
check-mac-image:
	@test -n "$(ZIP)" || { echo "usage: make check-mac-image ZIP=path/to.zip [JSON=path/to/installer_data.json]"; exit 2; }
	podman run --rm --pull=missing -v "$(abspath $(dir $(ZIP)))":/zip:ro,z -v "$(abspath $(dir $(JSON)))":/json:ro,z \
	  -v "$(CURDIR)/images":/images:ro,z -v "$(CURDIR)/build":/tmpw:z -e TMPDIR=/tmpw \
	  registry.fedoraproject.org/fedora:45 bash -c \
	  'dnf -y -q install unzip jq btrfs-progs e2fsprogs rpm dracut grub2-tools-extra >/dev/null && /images/mac/check-image.sh "/zip/$(notdir $(ZIP))" "/json/$(notdir $(JSON))"'

# Each Safyre package gets a tarball named <name>-<version>.tar.gz holding
# everything the specs install from (art, config, session script, licenses).
# A package with its own packages/<name>/fetch-sources.sh (an upstream program
# such as regreet) gets its sources from that script instead.
# Sources are staged in build/sources (a fixed folder).
srpms:
	@mkdir -p "$(OUT)" build/sources
	@set -e; for spec in $(SPECS); do \
	  dir=$$(dirname "$$spec"); \
	  if [ -x "$$dir/fetch-sources.sh" ]; then \
	    "$$dir/fetch-sources.sh" "$(CURDIR)/build/sources"; \
	  fi; \
	  name=$$(rpmspec -q --srpm --define "_sourcedir $(CURDIR)/build/sources" --qf '%{name}' "$$spec"); \
	  ver=$$(rpmspec -q --srpm --define "_sourcedir $(CURDIR)/build/sources" --qf '%{version}' "$$spec"); \
	  if [ -x "$$dir/fetch-sources.sh" ]; then \
	    find "$$dir" -maxdepth 1 -type f ! -name '*.spec' ! -name fetch-sources.sh \
	      -exec cp -p {} build/sources/ \; ; \
	  else \
	    tar -czf "build/sources/$$name-$$ver.tar.gz" --transform "s,^,$$name-$$ver/," \
	      art config scripts/session LICENSE LICENSE-art; \
	  fi; \
	  rpmbuild -bs --define "_sourcedir $(CURDIR)/build/sources" \
	    --define "_srcrpmdir $(OUT)" "$$spec"; \
	done

clean:
	rm -rf build
