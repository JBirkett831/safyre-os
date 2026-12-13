# saf-store: Saf Store, Safyre's app store (only Safyre apps), built from a
# pinned commit. Rust libraries are bundled (see fetch-sources.sh).
%global commit 6930edfc87ac4609da525f0f55b2c5f1430a0ebe
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           saf-store
Version:        0.1.0
Release:        0.3.20261212git%{shortcommit}%{?dist}
Summary:        Saf Store: get Safyre apps

# saf-store itself is MIT. The rest comes from the bundled Rust libraries
# (from %%cargo_license_summary; per-library list in LICENSE.dependencies).
SourceLicense:  MIT
License:        MIT AND Apache-2.0 AND BSD-2-Clause AND BSD-3-Clause AND ISC AND Zlib AND Unicode-3.0 AND (0BSD OR MIT OR Apache-2.0) AND (Apache-2.0 OR MIT) AND (Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT) AND (BSD-2-Clause OR Apache-2.0 OR MIT) AND (MIT OR Apache-2.0 OR Zlib) AND (Unlicense OR MIT)
URL:            https://github.com/JBirkett831/saf-store
Source0:        %{name}-%{commit}.tar.gz
Source1:        %{name}-%{commit}-vendor.tar.xz

BuildRequires:  cargo-rpm-macros >= 26
BuildRequires:  desktop-file-utils
BuildRequires:  pkgconfig(egl)
BuildRequires:  pkgconfig(xkbcommon)
BuildRequires:  pkgconfig(wayland-client)

# Listed in Saf Store itself.
Provides:       safyre-app = 1
# The icons of apps not installed yet.
Requires:       safyre-app-icons
# Lists, installs and removes the apps.
Requires:       PackageKit
# gio launch opens an app.
Requires:       glib2
# The font it draws with.
Requires:       ibm-plex-mono-fonts
# winit loads these at run time.
Requires:       libxkbcommon
Requires:       libwayland-client
Requires:       libwayland-egl
Provides:       bundled(crate(saf-store)) = %{version}

%description
Saf Store lists the apps made for Safyre, each with a short description,
and installs, opens or removes one with a click. Search finds apps by name
or by what they do. Only Safyre's own apps are listed.

%prep
%autosetup -n %{name}-%{commit} -a1
%cargo_prep -v vendor

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
install -Dpm 0755 target/rpm/saf-store %{buildroot}%{_bindir}/saf-store
desktop-file-install --dir=%{buildroot}%{_datadir}/applications data/saf-store.desktop
install -Dpm 0644 data/saf-store.svg %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/saf-store.svg

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/saf-store.desktop
# The list, store and layout tests; the window needs a screen.
%cargo_test -- --lib

%files
%license LICENSE LICENSE.dependencies cargo-vendor.txt
%doc README.md
%{_bindir}/saf-store
%{_datadir}/applications/saf-store.desktop
%{_datadir}/icons/hicolor/scalable/apps/saf-store.svg

%changelog
* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.3.20261212git6930edf
- Icon: a round glass drop.

* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.2.20261212git475b32a
- Opens with the apps even when PackageKit started mid-upgrade (restarts
  it and asks again).

* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.1.20261212git3481d37
- First version: Safyre apps with search; install, open and remove.
