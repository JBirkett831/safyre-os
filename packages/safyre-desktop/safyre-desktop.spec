Name:           safyre-desktop
Version:        0.1.0
Release:        14%{?dist}
Summary:        Safyre OS: everything for the Safyre desktop in one package

License:        MIT
URL:            https://github.com/JBirkett831/safyre-os
Source0:        %{name}-%{version}.tar.gz

BuildArch:      noarch
BuildRequires:  systemd-rpm-macros

# Safyre's own packages.
Requires:       safyre-branding = %{version}-%{release}
Requires:       safyre-plymouth-theme = %{version}-%{release}
Requires:       safyre-theme = %{version}-%{release}
Requires:       safyre-session = %{version}-%{release}
Requires:       safyre-greeter = %{version}-%{release}

%description
Installs all of Safyre OS on top of Fedora: the branding, the boot splash, the
theme, the Safyre session and the login screen. Only Safyre's own apps come
with it; Safyre's install.sh adds kitty, Blender and Firefox on existing
machines.

It also keeps the login screen (greetd) switched on after system presets are
applied, and stops dnf from removing Safyre by accident (uninstall.sh lifts
that).

Apps from other sources (VS Code, Vivaldi, Flatpaks) are installed by Safyre's
install.sh, which also switches the login screen and boot splash.

%prep
%autosetup

%build
# Nothing to build: this package only pulls in other packages.

%install
install -Dpm 0644 config/system/70-safyre.preset %{buildroot}%{_presetdir}/70-safyre.preset
install -Dpm 0644 config/system/safyre-protected.conf %{buildroot}%{_sysconfdir}/dnf/protected.d/safyre.conf

%files
%license LICENSE
%{_presetdir}/70-safyre.preset
%{_sysconfdir}/dnf/protected.d/safyre.conf

%changelog
* Sun Dec 13 2026 Safyre OS contributors - 0.1.0-14
- Lockstep 0.1.0-14.

* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-13
- Only Safyre's own apps; install.sh adds kitty, Blender, Firefox on existing machines.

* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-12
- Lockstep 0.1.0-12.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-11
- Keeps greetd on, Plasma Login Manager off, and protects Safyre from removal.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-10
- Rebuilt in step with safyre-greeter (meniscus login screen).

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-9
- Rebuilt in step with safyre-session 0.1.0-9 (Touch Bar screenshot button).

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-8
- Rebuilt in step with safyre-session 0.1.0-8 (Safyre password prompt).

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-7
- Rebuilt in step with safyre-session 0.1.0-7 (keyring).

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-6
- Rebuilt in step with safyre-session 0.1.0-6 ("Safyre" now runs meniscus).

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-5
- Rebuilt in step with safyre-session 0.1.0-5.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-4
- Rebuilt in step with safyre-session 0.1.0-4.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-3
- Rebuilt in step with safyre-session 0.1.0-3.

* Sun Dec 06 2026 Safyre OS contributors - 0.1.0-2
- Rebuilt in step with safyre-session 0.1.0-2 (meniscus preview session).

* Sun Dec 06 2026 Safyre OS contributors - 0.1.0-1
- First release.
