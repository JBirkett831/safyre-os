# COPR build entry point ("make_srpm" method).
#
# COPR clones the repo and runs:
#   make -f .copr/Makefile srpm outdir=<dir> spec=<path to one .spec>
# and expects exactly one source RPM in <dir>. Each Safyre package is its own
# COPR package entry pointing at its own spec, so this builds just that one.
TOP := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)

srpm:
	command -v rpmbuild >/dev/null || dnf -y install rpm-build
	command -v rpmspec >/dev/null || dnf -y install rpm-build
	command -v cargo >/dev/null || dnf -y install cargo
	command -v curl >/dev/null || dnf -y install curl
	$(MAKE) -C "$(TOP)" srpms OUT="$(outdir)" SPECS="$(spec)"
