# Safyre OS build and test entry points. Run `make help` for a list.
SHELL := /bin/bash
FEDORA ?= $(shell rpm -E %fedora)
IMAGE  ?= registry.fedoraproject.org/fedora:$(FEDORA)
OUT    ?= $(CURDIR)/build/srpms
SPECS  := $(wildcard packages/*/*.spec)
SHELL_FILES := $(wildcard scripts/*.sh scripts/lib/*.sh scripts/session/* tests/*.sh tests/helpers/*.bash)

.PHONY: help lint test-scripts test-packages availability srpms clean

help:
	@echo "make lint           ShellCheck on all scripts, rpmlint on all specs"
	@echo "make test-scripts   bats tests for install/uninstall/session scripts (no root)"
	@echo "make test-packages  build every RPM in a Fedora $(FEDORA) container, install, test"
	@echo "make availability   markdown table of which apps exist for aarch64/x86_64"
	@echo "make srpms OUT=dir  one source RPM per package (used by COPR)"

lint:
	shellcheck -x $(SHELL_FILES)
ifneq ($(SPECS),)
	rpmlint -c rpmlint.toml $(SPECS)
endif

test-scripts:
	bats tests/scripts

test-packages:
	podman run --rm --pull=missing \
	  -v "$(CURDIR)":/src:ro,z \
	  -v safyre-dnf-cache:/var/cache/libdnf5:z \
	  $(IMAGE) /src/tests/in-container.sh

availability:
	@scripts/check-availability.sh

# Each package gets a tarball named <name>-<version>.tar.gz holding everything
# the specs install from (art, config, session script, licenses).
# Tarballs are staged in build/sources (a fixed folder, recreated each run).
srpms:
	@mkdir -p "$(OUT)" build/sources
	@set -e; for spec in $(SPECS); do \
	  name=$$(rpmspec -q --srpm --qf '%{name}' "$$spec"); \
	  ver=$$(rpmspec -q --srpm --qf '%{version}' "$$spec"); \
	  tar -czf "build/sources/$$name-$$ver.tar.gz" --transform "s,^,$$name-$$ver/," \
	    art config scripts/session LICENSE LICENSE-art; \
	  rpmbuild -bs --define "_sourcedir $(CURDIR)/build/sources" \
	    --define "_srcrpmdir $(OUT)" "$$spec"; \
	done

clean:
	rm -rf build
