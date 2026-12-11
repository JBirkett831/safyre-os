# saf3d: Safyre's 3D designer (shapes, materials, ray-traced pictures),
# built from a pinned commit. Rust libraries are bundled (see fetch-sources.sh).
# Built without the "demo" feature, which is only for timing checks.
%global commit 59fb7dac870a2c31d0ca486730e60cb1c6db08d9
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           saf3d
Version:        0.1.0
Release:        0.1.20261211git%{shortcommit}%{?dist}
Summary:        Safyre's drop 3D designer

# saf3d itself is MIT. The rest comes from the bundled Rust libraries
# (from %%cargo_license_summary; per-library list in LICENSE.dependencies).
SourceLicense:  MIT
License:        MIT
URL:            https://github.com/JBirkett831/saf3d
Source0:        %{name}-%{commit}.tar.gz
Source1:        %{name}-%{commit}-vendor.tar.xz

BuildRequires:  cargo-rpm-macros >= 26
BuildRequires:  desktop-file-utils
BuildRequires:  pkgconfig(egl)
BuildRequires:  pkgconfig(xkbcommon)
BuildRequires:  pkgconfig(wayland-client)
BuildRequires:  pkgconfig(fontconfig)
# The tests draw text with Inter.
BuildRequires:  rsms-inter-fonts

# The font it draws its labels with.
Requires:       rsms-inter-fonts
# The Save PNG picker.
Requires:       xdg-desktop-portal
# winit loads these at run time.
Requires:       libxkbcommon
Requires:       libwayland-client
Requires:       libwayland-egl
Provides:       bundled(crate(saf3d)) = %{version}

%description
Saf3D is Safyre's 3D designer: build a scene from simple shapes, give them
materials like chrome, glass, water and wood, set the sky and the camera,
and render it with a ray tracer (mirror reflections, glass that bends light,
sharp shadows). Saves PNG and keeps every scene by itself.

%prep
%autosetup -n %{name}-%{commit} -a1
%cargo_prep -v vendor

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
install -Dpm 0755 target/rpm/saf3d %{buildroot}%{_bindir}/saf3d
desktop-file-install --dir=%{buildroot}%{_datadir}/applications saf3d.desktop

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/saf3d.desktop
%cargo_test -- --lib

%files
%license LICENSE LICENSE.dependencies cargo-vendor.txt
%doc README.md
%{_bindir}/saf3d
%{_datadir}/applications/saf3d.desktop

%changelog
* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-0.1.20261211git59fb7da
- First version: shapes, materials, sky, camera, ray-traced pictures, PNG
  saving, kept scenes.
