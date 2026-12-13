# safyre-notes: Safyre Notes, Safyre's notes app, built from a pinned
# commit. Rust libraries are bundled (see fetch-sources.sh).
%global commit 53b8347d0047c1c68ea9c0103553b35f5f7fa92f
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           safyre-notes
Version:        0.2.0
Release:        0.1.20261213git%{shortcommit}%{?dist}
Summary:        Safyre Notes: write things down

# safyre-notes itself is MIT; its icon is Safyre art (CC BY-SA 4.0). The rest
# comes from the bundled Rust libraries (from %%cargo_license_summary;
# per-library list in LICENSE.dependencies).
SourceLicense:  MIT AND CC-BY-SA-4.0
License:        MIT AND CC-BY-SA-4.0 AND Apache-2.0 AND BSD-2-Clause AND BSD-3-Clause AND ISC AND Zlib AND Unicode-3.0 AND (0BSD OR MIT OR Apache-2.0) AND (Apache-2.0 OR MIT) AND (Apache-2.0 OR GPL-2.0-only) AND (Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT) AND (BSD-2-Clause OR Apache-2.0 OR MIT) AND (MIT OR Apache-2.0 OR Zlib) AND (Unlicense OR MIT)
URL:            https://github.com/JBirkett831/safyre-notes
Source0:        %{name}-%{commit}.tar.gz
Source1:        %{name}-%{commit}-vendor.tar.xz

BuildRequires:  cargo-rpm-macros >= 26
BuildRequires:  desktop-file-utils
BuildRequires:  pkgconfig(egl)
BuildRequires:  pkgconfig(xkbcommon)
BuildRequires:  pkgconfig(wayland-client)
# The tests draw notes with Inter.
BuildRequires:  rsms-inter-fonts

# Listed in Saf Store.
Provides:       safyre-app = 1
# The font notes are written in.
Requires:       rsms-inter-fonts
# Copy and paste.
Requires:       wl-clipboard
# gio trash: deleted notes go to the Trash.
Requires:       glib2
# Finds the Documents folder.
Requires:       xdg-user-dirs
# winit loads these at run time.
Requires:       libxkbcommon
Requires:       libwayland-client
Requires:       libwayland-egl
Provides:       bundled(crate(safyre-notes)) = %{version}

%description
Safyre Notes keeps your notes as small round drops: click one to open it,
click + to start a new one, and just type. Notes save themselves. Headings,
lists, tick boxes and bold show as you type, search finds any word, and
notes can be pinned, renamed or moved to the Trash. Notes are plain text
files in your Documents folder.

%prep
%autosetup -n %{name}-%{commit} -a1
%cargo_prep -v vendor

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
install -Dpm 0755 target/rpm/safyre-notes %{buildroot}%{_bindir}/safyre-notes
desktop-file-install --dir=%{buildroot}%{_datadir}/applications data/safyre-notes.desktop
install -Dpm 0644 data/safyre-notes.svg %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/safyre-notes.svg

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/safyre-notes.desktop
# The notes, editor and layout tests; the windows need a screen.
%cargo_test -- --lib

%files
%license LICENSE LICENSE-art LICENSE.dependencies cargo-vendor.txt
%doc README.md
%{_bindir}/safyre-notes
%{_datadir}/applications/safyre-notes.desktop
%{_datadir}/icons/hicolor/scalable/apps/safyre-notes.svg

%changelog
* Sun Dec 13 2026 Safyre OS contributors - 0.2.0-0.1.20261213git53b8347
- A note's title is its file name, typed in a field at the top of the
  drop, apart from the text. Ctrl+Q closes every drop; copy and paste
  can't freeze the app; opening a missing file saves the note there.

* Sun Dec 13 2026 Safyre OS contributors - 0.1.0-0.1.20261213gitb8fd7c2
- First version: note beads, live styling, autosave, search, pins,
  rename and Trash.
