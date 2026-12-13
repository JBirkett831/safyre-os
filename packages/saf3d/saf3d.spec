# saf3d: Safyre's 3D designer (shapes, materials, ray-traced pictures),
# built from a pinned commit. Rust libraries are bundled (see fetch-sources.sh).
# Built without the "demo" feature, which is only for timing checks.
%global commit 84a16c0ada1580710f49abd354347fdcb4327103
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           saf3d
Version:        0.6.0
Release:        0.3.20261212git%{shortcommit}%{?dist}
Summary:        Saf3D: design 3D scenes
# Listed in Saf Store.
Provides:       safyre-app = 1

# saf3d itself is MIT. The rest comes from the bundled Rust libraries
# (from %%cargo_license_summary; per-library list in LICENSE.dependencies).
SourceLicense:  MIT
License:        MIT AND Apache-2.0 AND BSD-2-Clause AND BSD-3-Clause AND ISC AND Zlib AND Unicode-3.0 AND (0BSD OR MIT OR Apache-2.0) AND (Apache-2.0 OR MIT) AND (Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT) AND (BSD-2-Clause OR Apache-2.0 OR MIT) AND (BSD-3-Clause OR MIT OR Apache-2.0) AND (MIT OR Apache-2.0 OR LGPL-2.1-or-later) AND (MIT OR Apache-2.0 OR Zlib) AND (Unlicense OR MIT) AND IJG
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
# Finds the default font family (runs fc-match).
Requires:       fontconfig
# winit loads these at run time.
Requires:       libxkbcommon
Requires:       libwayland-client
Requires:       libwayland-egl
Provides:       bundled(crate(saf3d)) = %{version}

%description
Saf3D is Safyre's 3D designer: build a scene from simple shapes, give them
materials like chrome, glass, water and wood, set the sky and the camera,
and render it with a ray tracer (mirror reflections, glass that bends light,
sharp shadows). Add 3D text in any installed font with bevelled edges, SVG
logos and pictures, shape terrains with brushes and erosion, import OBJ and glTF models, cut and join shapes, and grow rocks and trees. Saves PNG or JPEG, exports models as OBJ or glTF, and keeps
every scene by itself.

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
# The scene and renderer unit tests; drawing needs a screen.
%cargo_test -- --lib

%files
%license LICENSE LICENSE.dependencies cargo-vendor.txt
%doc README.md
%{_bindir}/saf3d
%{_datadir}/applications/saf3d.desktop

%changelog
* Sat Dec 12 2026 Safyre OS contributors - 0.6.0-0.3.20261212git84a16c0
- Listed in Saf Store (safyre-app tag, store summary).

* Sat Dec 12 2026 Safyre OS contributors - 0.6.0-0.2.20261212git84a16c0
- Terrain brush keeps sculpting while held still.
- Glass and other see-through materials no longer show the windows behind.
- No white dots on a checker ground in renders.

* Fri Dec 11 2026 Safyre OS contributors - 0.6.0-0.1.20261211git08dc1e4
- Booleans (cuts, joins, keeps overlap), metaball blobs, rock and tree
  makers, symmetric lattices, JPEG saving, and drag a bead onto another to
  group. Completes the design's goals list.

* Fri Dec 11 2026 Safyre OS contributors - 0.5.0-0.1.20261211git53a7463
- Picture textures (flat, box, cylinder, sphere mapping), up to four
  pattern layers per material, smoke and fog inside objects, endless slabs,
  cloud planes and real 3D sky clouds.

* Fri Dec 11 2026 Safyre OS contributors - 0.4.0-0.1.20261211git6f44716
- Groups, multi-select, replicate, align and randomize; spot, square and
  area lights with gels; soft shadows, blurred reflections, depth blur and
  sky light; time of day, night, moon, stars, rainbow and sun glow; OBJ and
  glTF model import.

* Fri Dec 11 2026 Safyre OS contributors - 0.3.0-0.1.20261211gitb592e85
- Terrains: six fractal styles, sculpt brushes (raise, lower, smooth,
  flatten, roughen), water and thermal erosion, heightmap import, a choice
  of resolution, and grass, rock and snow that follow height and slope.

* Fri Dec 11 2026 Safyre OS contributors - 0.2.0-0.1.20261211gitff38b54
- 3D text in any installed font with front and back bevels, SVG logos,
  picture objects with see-through parts cut out, and model export as OBJ
  or glTF (.glb).

* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-0.1.20261211gite355bd2
- First version: shapes, materials, sky, camera, ray-traced pictures, PNG
  saving, kept scenes, scene names.
