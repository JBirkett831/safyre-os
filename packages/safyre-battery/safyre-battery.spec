# safyre-battery: Safyre's water drop battery gauge (a meniscus gadget),
# built from a pinned commit. Rust libraries are bundled (see fetch-sources.sh).
%global commit 662b56d0d7646d065f9fbf7aff4c4ed4e21f8484
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           safyre-battery
Version:        0.1.0
Release:        0.2.20261212git%{shortcommit}%{?dist}
Summary:        Safyre Battery: see your charge as a water drop
# Listed in Saf Store.
Provides:       safyre-app = 1

# safyre-battery itself is MIT. The rest comes from the bundled Rust libraries
# (from %%cargo_license_summary; per-library list in LICENSE.dependencies).
SourceLicense:  MIT
License:        MIT AND Apache-2.0 AND BSD-2-Clause AND BSD-3-Clause AND ISC AND Zlib AND Unicode-3.0 AND (0BSD OR MIT OR Apache-2.0) AND (Apache-2.0 OR MIT) AND (Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT) AND (BSD-2-Clause OR Apache-2.0 OR MIT) AND (MIT OR Apache-2.0 OR Zlib) AND (Unlicense OR MIT)
URL:            https://github.com/JBirkett831/safyre-battery
Source0:        %{name}-%{commit}.tar.gz
Source1:        %{name}-%{commit}-vendor.tar.xz

BuildRequires:  cargo-rpm-macros >= 26
BuildRequires:  desktop-file-utils
BuildRequires:  pkgconfig(egl)
BuildRequires:  pkgconfig(xkbcommon)
BuildRequires:  pkgconfig(wayland-client)

# The font the percentage is written in.
Requires:       rsms-inter-fonts
# winit loads these at run time.
Requires:       libxkbcommon
Requires:       libwayland-client
Requires:       libwayland-egl
Provides:       bundled(crate(safyre-battery)) = %{version}

%description
Safyre Battery is a round drop on the meniscus desktop filled with clear
water: the amount of water is how much battery is left, and the percentage
is written in the middle. Drag the drop around and the water sloshes; while
charging, bubbles rise.

%prep
%autosetup -n %{name}-%{commit} -a1
%cargo_prep -v vendor

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
install -Dpm 0755 target/rpm/safyre-battery %{buildroot}%{_bindir}/safyre-battery
desktop-file-install --dir=%{buildroot}%{_datadir}/applications safyre-battery.desktop

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/safyre-battery.desktop
# Battery, motion and water tests; drawing needs a screen.
%cargo_test -- --lib

%files
%license LICENSE LICENSE.dependencies cargo-vendor.txt
%doc README.md
%{_bindir}/safyre-battery
%{_datadir}/applications/safyre-battery.desktop

%changelog
* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.2.20261212git662b56d
- Listed in Saf Store (safyre-app tag, store summary).

* Tue Dec 08 2026 Safyre OS contributors - 0.1.0-0.1.20261208git662b56d
- First release: a water drop whose water is the battery level, sloshing
  when dragged, bubbles while charging.
