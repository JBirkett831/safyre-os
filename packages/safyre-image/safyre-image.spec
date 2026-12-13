# safyre-image: Safyre's image editor (layers, magic wand, recolour, text),
# built from a pinned commit. Rust libraries are bundled (see fetch-sources.sh).
%global commit 66bb788ce00390f14dded45a1d46244d3f5a4dd0
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           safyre-image
Version:        0.2.0
Release:        0.3.20261212git%{shortcommit}%{?dist}
Summary:        Safyre Image: edit pictures and photos
# Listed in Saf Store.
Provides:       safyre-app = 1

# safyre-image itself is MIT. The rest comes from the bundled Rust libraries
# (from %%cargo_license_summary; per-library list in LICENSE.dependencies).
SourceLicense:  MIT
License:        MIT AND Apache-2.0 AND BSD-2-Clause AND BSD-3-Clause AND ISC AND Zlib AND Unicode-3.0 AND (0BSD OR MIT OR Apache-2.0) AND (Apache-2.0 OR MIT) AND (Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT) AND (BSD-2-Clause OR Apache-2.0 OR MIT) AND (MIT OR Apache-2.0 OR Zlib) AND (Unlicense OR MIT)
URL:            https://github.com/JBirkett831/safyre-image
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
# Copy and paste of pictures.
Requires:       wl-clipboard
# The Open / Save pickers.
Requires:       xdg-desktop-portal
# winit loads these at run time.
Requires:       libxkbcommon
Requires:       libwayland-client
Requires:       libwayland-egl
Provides:       bundled(crate(safyre-image)) = %{version}

%description
Safyre Image edits pictures in a drop: tools are beads down the left edge,
layers beads down the right. Paste pictures straight from the browser, take
a background away with one click (even a fake checkerboard), cut parts to
their own layers, recolour them keeping their shading, draw, erase, add text
in any font, and rotate, flip, resize or crop. Saves PNG (see-through kept)
and JPEG, and keeps every picture's layers by itself.

%prep
%autosetup -n %{name}-%{commit} -a1
%cargo_prep -v vendor

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
install -Dpm 0755 target/rpm/safyre-image %{buildroot}%{_bindir}/safyre-image
desktop-file-install --dir=%{buildroot}%{_datadir}/applications safyre-image.desktop

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/safyre-image.desktop
# The picture and tool unit tests; drawing needs a screen.
%cargo_test -- --lib

%files
%license LICENSE LICENSE.dependencies cargo-vendor.txt
%doc README.md
%{_bindir}/safyre-image
%{_datadir}/applications/safyre-image.desktop

%changelog
* Sat Dec 12 2026 Safyre OS contributors - 0.2.0-0.3.20261212git66bb788
- Listed in Saf Store (safyre-app tag, store summary).

* Sat Dec 12 2026 Safyre OS contributors - 0.2.0-0.2.20261212git66bb788
- Fill tool (bucket, key G): fills the area like the clicked spot.

* Thu Dec 10 2026 Safyre OS contributors - 0.2.0-0.1.20261210gitce1910b
- Select tool (choose, move and resize layers by their dotted edges; type
  X and Y), Back to gallery, New picture of any size, Picture size (scale
  or change canvas), exact typed numbers, color wheel, Remove tint, font
  search, Change text, Backspace deletes the layer when nothing is
  selected, Esc puts the tool down, clicking a bead again closes its pill.

* Thu Dec 10 2026 Safyre OS contributors - 0.1.0-0.1.20261210git9a9ae03
- First version: layers, magic wand (solid backgrounds and fake
  checkerboards), lasso, brush, eraser, recolour, text, transform, undo,
  PNG and JPEG, kept pictures.
