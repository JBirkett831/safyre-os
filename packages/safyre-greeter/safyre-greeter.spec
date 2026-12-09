Name:           safyre-greeter
Version:        0.1.0
Release:        9%{?dist}
Summary:        Safyre login screen (greetd + ReGreet, themed)

License:        MIT
URL:            https://github.com/JBirkett831/safyre-os
Source0:        %{name}-%{version}.tar.gz

BuildArch:      noarch
BuildRequires:  systemd-rpm-macros
Requires:       greetd
Requires:       regreet
# dbus-run-session, which the greeter command uses.
Requires:       dbus-daemon
Requires:       cage
Requires:       safyre-session = %{version}-%{release}
Requires:       safyre-branding = %{version}-%{release}
Requires:       safyre-theme = %{version}-%{release}

%description
Safyre's login screen: greetd runs ReGreet full screen (inside cage), styled
in black, white and grey with a water-drop password field. Every installed
session, Plasma included, can be picked; Safyre's install.sh preselects Safyre.

Fedora's /etc/greetd/config.toml is not changed: a systemd drop-in starts
greetd with Safyre's own settings file instead. Installing this package does
not switch the login screen; Safyre's install.sh does that.

%prep
%autosetup

%build
# Nothing to build: configuration files only.

%install
install -Dpm 0644 config/greeter/greetd-config.toml %{buildroot}%{_datadir}/safyre/greetd/config.toml
install -Dpm 0644 config/greeter/regreet.toml %{buildroot}%{_datadir}/safyre/regreet/regreet.toml
install -Dpm 0644 config/greeter/regreet.css %{buildroot}%{_datadir}/safyre/regreet/regreet.css
install -Dpm 0644 config/greeter/greetd-safyre.conf %{buildroot}%{_unitdir}/greetd.service.d/safyre.conf

%post
# Make systemd notice the new drop-in. It only matters if greetd is in use.
if [ -d /run/systemd/system ]; then systemctl daemon-reload || :; fi

%postun
if [ -d /run/systemd/system ]; then systemctl daemon-reload || :; fi

%files
%license LICENSE
%dir %{_datadir}/safyre
%{_datadir}/safyre/greetd/
%{_datadir}/safyre/regreet/
%dir %{_unitdir}/greetd.service.d
%{_unitdir}/greetd.service.d/safyre.conf

%changelog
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
- First release: greetd drop-in, ReGreet config and style.
