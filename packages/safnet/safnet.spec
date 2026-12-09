# safnet: Safyre's private web browser, built from a pinned commit. Rust
# libraries are bundled (see fetch-sources.sh).
%global commit 206939dcd97c6f41c7e55c0a37c792c7a4c42051
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           safnet
Version:        0.1.0
Release:        0.2.20261208git%{shortcommit}%{?dist}
Summary:        Safyre's private web browser

# safnet itself is MIT. The rest comes from the bundled Rust libraries
# (from %%cargo_license_summary; per-library list in LICENSE.dependencies).
SourceLicense:  MIT
License:        MIT AND Apache-2.0 AND BSD-3-Clause AND CDLA-Permissive-2.0 AND ISC AND MPL-2.0 AND Unicode-3.0 AND Zlib AND (0BSD OR MIT OR Apache-2.0) AND (Apache-2.0 OR MIT) AND (Apache-2.0 OR ISC OR MIT) AND (Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT) AND (MIT OR Apache-2.0 OR Zlib) AND (Unlicense OR MIT)
URL:            https://github.com/JBirkett831/safnet
Source0:        %{name}-%{commit}.tar.gz
Source1:        %{name}-%{commit}-vendor.tar.xz

BuildRequires:  cargo-rpm-macros >= 26
BuildRequires:  desktop-file-utils
BuildRequires:  gcc
BuildRequires:  pkgconfig(gtk4)
BuildRequires:  pkgconfig(webkitgtk-6.0)

Requires:       webkitgtk6.0
Requires:       gtk4
Requires:       glib2
# xdg-settings, for "make default browser".
Requires:       xdg-utils
Recommends:     meniscus
# The save picker.
Recommends:     safyre-files
Provides:       bundled(crate(safnet)) = %{version}

%description
SafNet is Safyre's web browser, private by default: trackers are blocked,
sites you aren't signed into are forgotten when you close them, and nothing
is sent anywhere. It is shaped for the meniscus drop desktop.

%prep
%autosetup -n %{name}-%{commit} -a1
%cargo_prep -v vendor

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
install -Dpm 0755 target/rpm/safnet %{buildroot}%{_bindir}/safnet
desktop-file-install --dir=%{buildroot}%{_datadir}/applications safnet.desktop
install -Dpm 0644 data/safnet.svg %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/safnet.svg

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/safnet.desktop
# Unit tests only; drawing needs a screen.
%cargo_test -- --lib

%files
%license LICENSE LICENSE.dependencies cargo-vendor.txt
%doc README.md
%{_bindir}/safnet
%{_datadir}/applications/safnet.desktop
%{_datadir}/icons/hicolor/scalable/apps/safnet.svg

%changelog
* Tue Dec 08 2026 Safyre OS contributors - 0.1.0-0.2.20261208git206939d
- Block sites: links, redirects, popups and frames to them never load.

* Tue Dec 08 2026 Safyre OS contributors - 0.1.0-0.1.20261208git4f3a73a
- First release.
