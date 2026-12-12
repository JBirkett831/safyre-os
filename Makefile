# Safyre OS build and test entry points. Run `make help` for a list.
SHELL := /bin/bash
FEDORA ?= $(shell rpm -E %fedora)
IMAGE  ?= registry.fedoraproject.org/fedora:$(FEDORA)
OUT    ?= $(CURDIR)/build/srpms
SPECS  := $(wildcard packages/*/*.spec)
SHELL_FILES := $(wildcard scripts/*.sh scripts/lib/*.sh scripts/session/* tests/*.sh tests/identity/*.sh tests/vm/*.sh tests/helpers/*.bash packages/*/*.sh packages/safnet-search/safnet-search-check packages/safyre-release-identity/safyre-boot-name.in packages/safyre-release-identity-fedora/upstream.env)

.PHONY: help lint test-scripts test-packages test-removal test-identity availability srpms clean

help:
	@echo "make lint           ShellCheck on all scripts, rpmlint on all specs"
	@echo "make test-scripts   bats tests for install/uninstall/session scripts (no root)"
	@echo "make test-packages  build every RPM in a Fedora $(FEDORA) container, install, test"
	@echo "make test-removal   (aarch64) remove Plasma, restore it, remove Safyre, in a Fedora Asahi Remix KDE container"
	@echo "make test-identity  (aarch64) Asahi basic identity -> Safyre's, upgrade paths (dnf + PackageKit)"
	@echo "make availability   markdown table of which apps exist for aarch64/x86_64"
	@echo "make srpms OUT=dir  one source RPM per package (used by COPR)"

lint:
	shellcheck -x $(SHELL_FILES)
ifneq ($(SPECS),)
	SAFYRE_SPEC_LINT=1 rpmlint -c rpmlint.toml $(SPECS)
endif

test-scripts:
	bats tests/scripts

test-packages:
	podman run --rm --pull=missing \
	  -v "$(CURDIR)":/src:ro,z \
	  -v safyre-dnf-cache:/var/cache/libdnf5:z \
	  $(IMAGE) /src/tests/in-container.sh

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
