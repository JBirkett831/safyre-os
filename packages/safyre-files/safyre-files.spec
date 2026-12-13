# safyre-files: Safyre's file manager (folders are drops, files are beads),
# built from a pinned commit. Rust libraries are bundled (see fetch-sources.sh).
%global commit 67935cf5ecfa775941c6d072188ab298e40bdf94
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           safyre-files
Version:        0.1.0
Release:        0.11.20261212git%{shortcommit}%{?dist}
Summary:        Safyre Files: browse your files
# Listed in Saf Store.
Provides:       safyre-app = 1

# safyre-files itself is MIT. The rest comes from the bundled Rust libraries
# (from %%cargo_license_summary; per-library list in LICENSE.dependencies).
SourceLicense:  MIT
License:        MIT AND Apache-2.0 AND BSD-2-Clause AND BSD-3-Clause AND ISC AND Zlib AND Unicode-3.0 AND (0BSD OR MIT OR Apache-2.0) AND (Apache-2.0 OR MIT) AND (Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT) AND (BSD-2-Clause OR Apache-2.0 OR MIT) AND (MIT OR Apache-2.0 OR Zlib) AND (Unlicense OR MIT)
URL:            https://github.com/JBirkett831/safyre-files
Source0:        %{name}-%{commit}.tar.gz
Source1:        %{name}-%{commit}-vendor.tar.xz

BuildRequires:  cargo-rpm-macros >= 26
BuildRequires:  desktop-file-utils
BuildRequires:  pkgconfig(egl)
BuildRequires:  pkgconfig(xkbcommon)
BuildRequires:  pkgconfig(wayland-client)

# The font it draws names with, and how it opens files.
Requires:       rsms-inter-fonts
Requires:       xdg-utils
# Peek shows the first page of a PDF with pdftoppm.
Recommends:     poppler-utils
# It is the file chooser (Open / Save / Choose folder) behind this.
Requires:       xdg-desktop-portal
# Installing: AppImages are read with unsquashfs (never run to install),
# RPMs go in with pkexec dnf, Flatpaks with flatpak --user.
Requires:       squashfs-tools
Requires:       polkit
Recommends:     flatpak
# winit loads these at run time.
Requires:       libxkbcommon
Requires:       libwayland-client
Requires:       libwayland-egl
Provides:       bundled(crate(safyre-files)) = %{version}

%description
Safyre Files shows your files as water drops: folders are drops holding
drops, files are beads. Click a folder to zoom into it; every folder you came
through stays as a ring around you, so you always know where you are. New
things glow for three days. Recent shows what was made or changed lately
anywhere in your home folder, and Applications holds every app.

It is also the Open / Save / Choose folder picker other apps get in the
meniscus session (a file chooser portal backend).

%prep
%autosetup -n %{name}-%{commit} -a1
%cargo_prep -v vendor

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
install -Dpm 0755 target/rpm/safyre-files %{buildroot}%{_bindir}/safyre-files
desktop-file-install --dir=%{buildroot}%{_datadir}/applications safyre-files.desktop
# The picker: a FileChooser portal backend, started by D-Bus on demand.
install -Dpm 0644 data/safyre.portal %{buildroot}%{_datadir}/xdg-desktop-portal/portals/safyre.portal
install -Dpm 0644 data/org.freedesktop.impl.portal.desktop.safyre.service \
  %{buildroot}%{_datadir}/dbus-1/services/org.freedesktop.impl.portal.desktop.safyre.service
# Browsers ask where to save each download, so the picker comes up.
# Firefox reads /etc/firefox/policies first (Fedora ships none of its own);
# Vivaldi reads recommended policies (the user can change them) from
# /etc/vivaldi/policies/recommended.
install -Dpm 0644 data/browsers/firefox-policies.json \
  %{buildroot}%{_sysconfdir}/firefox/policies/policies.json
install -Dpm 0644 data/browsers/vivaldi-policies.json \
  %{buildroot}%{_sysconfdir}/vivaldi/policies/recommended/safyre-files.json

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/safyre-files.desktop
# The model and scene unit tests; drawing needs a screen.
%cargo_test -- --lib

%files
%license LICENSE LICENSE.dependencies cargo-vendor.txt
%doc README.md
%{_bindir}/safyre-files
%{_datadir}/applications/safyre-files.desktop
%{_datadir}/xdg-desktop-portal/portals/safyre.portal
%{_datadir}/dbus-1/services/org.freedesktop.impl.portal.desktop.safyre.service
# Browsers ask where to save (see %%install).
%dir %{_sysconfdir}/firefox/policies
%config(noreplace) %{_sysconfdir}/firefox/policies/policies.json
%dir %{_sysconfdir}/vivaldi
%dir %{_sysconfdir}/vivaldi/policies
%dir %{_sysconfdir}/vivaldi/policies/recommended
%config(noreplace) %{_sysconfdir}/vivaldi/policies/recommended/safyre-files.json

%changelog
* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.11.20261212git67935cf
- Right click picks up (left click on a name goes in), Delete in the
  Trash, Uninstall for system apps and system Flatpaks.

* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.10.20261212git54767f0
- Listed in Saf Store (safyre-app tag, store summary).

* Thu Dec 10 2026 Safyre OS contributors - 0.1.0-0.9.20261210git54767f0
- F1 review leftovers: non-UTF-8 names, Exec escapes, wide labels, failed
  launches, own process group, symlinked Home, Recent glow by birth.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.8.20261207git7dee85a
- Install says plainly when an RPM is made for another kind of computer
  (e.g. an x86_64-only RPM on an ARM Mac), before asking for a password.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.7.20261207gitcb7a1fa
- The tiny drops inside a folder drop are shaded like the big ones.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.6.20261207git3ef4908
- Folder drops show what is inside them as tiny drops and beads (apps
  with their icons) instead of a list of names.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.5.20261207git08e5391
- Open with… (and Always use it), Peek (Space) for pictures, PDFs and
  text, and type-anywhere search that lights matches through the drops.
- Recent looks inside the folders that came with the account; those no
  longer glow. The glow is a visible golden light.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.4.20261207git63363cd
- Applications: group apps into your own drops; Install for AppImage,
  .flatpakref and .rpm (RPMs only when nothing else is removed or
  replaced); Uninstall for what Safyre installed and your own Flatpaks,
  "Part of the system" otherwise; installers in ~/Applications show faint.
- Firefox and Vivaldi ask where to save each download (policies the user
  can change), so the picker comes up.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.3.20261207git3b31e60
- Picker: Open, Save and Choose folder dialogs for apps in the meniscus
  session (portal backend), starting in the app's folder.
- Home has Computer and removable drives; Ctrl+L types a path; a visible
  Show hidden toggle.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.2.20261207git3ec9c57
- Moving things: select, carry, place one by one / as one drop / copy,
  put into a drop, name clashes asked, rename, Trash, new drop, copy path.
- Folder contents fill the oval round; scrolling slides them out
  through its edge.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.1.20261207git8c531c5
- First preview: look around (drops, beads, rings, glow, Recent,
  Applications).
