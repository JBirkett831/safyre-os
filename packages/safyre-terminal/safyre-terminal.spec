# safyre-terminal: kitty with Safyre's look and the drop fit, built from a
# pinned commit. It is a launcher, a kitty config and two kitty Python
# plugins (a watcher and a kitten), so the package is noarch.
%global commit 4ed5527330da7d795998657ba235488b87a0790c
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           safyre-terminal
Version:        0.1.0
Release:        0.2.20261212git%{shortcommit}%{?dist}
Summary:        Safyre Terminal: type commands
# Listed in Saf Store.
Provides:       safyre-app = 1

License:        MIT
URL:            https://github.com/JBirkett831/safyre-terminal
Source0:        %{name}-%{commit}.tar.gz
BuildArch:      noarch

BuildRequires:  make
BuildRequires:  python3
BuildRequires:  desktop-file-utils

# It is kitty: the launcher runs kitty with Safyre's config, and kitty runs
# the watcher and kitten with its own Python.
Requires:       kitty
# The font safyre.conf asks for.
Requires:       ibm-plex-mono-fonts
Requires:       hicolor-icon-theme

%description
Safyre Terminal is kitty with Safyre's black and white look, run as its own app
(safyre-terminal) so meniscus treats it as a terminal. A kitty watcher pads
each window so the text stays inside the meniscus drop's oval, and a shortcut
cycles the fit. Every kitty feature is untouched, and your own kitty settings
still apply on top.

%prep
%autosetup -n %{name}-%{commit}

%build
# Nothing to build.

%install
%make_install PREFIX=%{_prefix}

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/safyre-terminal.desktop
# Drop-fit maths and palette contrast; the config check needs a running kitty.
python3 -m unittest discover -s tests
python3 tools/contrast.py

%files
%license LICENSE
%doc README.md
%{_bindir}/safyre-terminal
%{_datadir}/safyre-terminal/
%{_datadir}/applications/safyre-terminal.desktop
%{_datadir}/icons/hicolor/scalable/apps/safyre-terminal.svg

%changelog
* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.2.20261212git4ed5527
- Listed in Saf Store (safyre-app tag, store summary).

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-0.1.20261209git4ed5527
- First package: kitty with Safyre's look, the drop fit watcher and kitten,
  a desktop entry and icon. Installed system-wide (was per-user in ~/.local).
