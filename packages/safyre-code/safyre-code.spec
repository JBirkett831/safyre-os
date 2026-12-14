# safyre-code: Safyre Code, Safyre's code editor, built from a pinned
# commit. Rust libraries are bundled (see fetch-sources.sh).
%global commit 3a20e83c915f01e3b7bf679096feff149ac0c90f
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           safyre-code
Version:        0.1.0
Release:        0.1.20261213git%{shortcommit}%{?dist}
Summary:        Safyre Code: write code, here or on a server

# safyre-code itself (and its icon) is MIT. The rest comes from the bundled
# Rust libraries (from %%cargo_license_summary; per-library list in
# LICENSE.dependencies).
SourceLicense:  MIT
License:        MIT AND Apache-2.0 AND (Apache-2.0 OR MIT) AND (Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT) AND (MIT OR Apache-2.0 OR LGPL-2.1-or-later) AND (Unlicense OR MIT)
URL:            https://github.com/JBirkett831/safyre-code
Source0:        %{name}-%{commit}.tar.gz
Source1:        %{name}-%{commit}-vendor.tar.xz

BuildRequires:  cargo-rpm-macros >= 26
BuildRequires:  desktop-file-utils
BuildRequires:  pkgconfig(gtk4)
BuildRequires:  pkgconfig(gtksourceview-5)
BuildRequires:  pkgconfig(vte-2.91-gtk4)
BuildRequires:  pkgconfig(webkitgtk-6.0)
# The search and file-jump tests make git repositories.
BuildRequires:  git-core

# Listed in Saf Store.
Provides:       safyre-app = 1
Requires:       gtksourceview5
Requires:       vte291-gtk4
# The ⟳ Preview window.
Requires:       webkitgtk6.0
# Server projects: files, terminal, Run and the AI panel go over SSH.
Requires:       openssh-clients
Requires:       git
# The UI font.
Requires:       rsms-inter-fonts
# gio: opens links when SafNet is missing.
Requires:       glib2
# Python errors, hover text and suggestions in local projects. (tmux is
# used only on servers, never here, so it is not pulled in.)
Recommends:     python3-lsp-server
Provides:       bundled(crate(safyre-code)) = %{version}

%description
Safyre Code is a code editor for websites, server work and Discord bots. A
project is a folder on this computer or on a server reached over SSH. It has
a file list, tabbed editing with colours, a terminal, an AI panel, a Run
button and a Preview window that reloads on save. Files save by themselves,
and nothing changed outside is overwritten without asking.

%prep
%autosetup -n %{name}-%{commit} -a1
%cargo_prep -v vendor

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
install -Dpm 0755 target/rpm/safyre-code %{buildroot}%{_bindir}/safyre-code
desktop-file-install --dir=%{buildroot}%{_datadir}/applications data/org.safyre.Code.desktop
install -Dpm 0644 data/safyre-code.svg %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/safyre-code.svg

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/org.safyre.Code.desktop
# The file, server, project and editor-logic tests; the windows need a screen.
%cargo_test -- --lib

%files
%license LICENSE LICENSE.dependencies cargo-vendor.txt
%doc README.md
%{_bindir}/safyre-code
%{_datadir}/applications/org.safyre.Code.desktop
%{_datadir}/icons/hicolor/scalable/apps/safyre-code.svg

%changelog
* Sun Dec 13 2026 Safyre OS contributors - 0.1.0-0.1.20261213git3a20e83
- First version: local and SSH projects, tabs, autosave, terminal, AI
  panel, Run and Preview.
