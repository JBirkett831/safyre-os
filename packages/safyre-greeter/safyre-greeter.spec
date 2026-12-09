Name:           safyre-greeter
Version:        0.1.0
Release:        11%{?dist}
Summary:        Safyre login screen (meniscus, with ReGreet as fallback)

License:        MIT
URL:            https://github.com/JBirkett831/safyre-os
Source0:        %{name}-%{version}.tar.gz

BuildArch:      noarch
BuildRequires:  systemd-rpm-macros
Requires:       greetd
# The login screen itself (meniscus --greeter).
Requires:       meniscus >= 0.1.0-0.25
# ReGreet and cage are the fallback login screen.
Requires:       regreet
# dbus-run-session, which the greeter command uses.
Requires:       dbus-daemon
Requires:       cage
# logger, which the fallback wrapper uses to say why it started ReGreet.
Requires:       util-linux-core
Requires(post): policycoreutils
Requires(postun): policycoreutils
Requires:       safyre-session = %{version}-%{release}
Requires:       safyre-branding = %{version}-%{release}
Requires:       safyre-theme = %{version}-%{release}

%description
Safyre's login screen: greetd runs safyre-greeter, which shows meniscus's
login screen (one drop with your name and a bead password field, the clock
above, sessions bottom-left, sleep / restart / shut down bottom-right). If
meniscus is missing, never shows its first frame or keeps crashing, it starts
ReGreet full screen (inside cage) instead, styled in black, white and grey.
Every installed session, Plasma included, can be picked.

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
install -Dpm 0755 scripts/session/safyre-greeter %{buildroot}%{_bindir}/safyre-greeter
install -Dpm 0644 config/greeter/safyre-greeter-tmpfiles.conf %{buildroot}%{_tmpfilesdir}/safyre-greeter.conf
install -Dpm 0644 config/greeter/safyre-greeter.cil %{buildroot}%{_datadir}/selinux/packages/targeted/safyre-greeter.cil
install -d %{buildroot}%{_sysconfdir}/safyre %{buildroot}%{_localstatedir}/lib/safyre-greeter %{buildroot}%{_localstatedir}/log/safyre-greeter

%post
# Install the label rules first, so the folders are created with them.
if [ -x %{_sbindir}/semodule ]; then
  %{_sbindir}/semodule -n -X 200 -i %{_datadir}/selinux/packages/targeted/safyre-greeter.cil || :
  if %{_sbindir}/selinuxenabled; then %{_sbindir}/load_policy || :; fi
fi
%tmpfiles_create %{_tmpfilesdir}/safyre-greeter.conf
%{_sbindir}/restorecon -R %{_localstatedir}/lib/safyre-greeter %{_localstatedir}/log/safyre-greeter || :
# Make systemd notice the new drop-in. It only matters if greetd is in use.
if [ -d /run/systemd/system ]; then systemctl daemon-reload || :; fi

%postun
if [ "$1" -eq 0 ] && [ -x %{_sbindir}/semodule ]; then
  %{_sbindir}/semodule -n -X 200 -r safyre-greeter || :
  if %{_sbindir}/selinuxenabled; then %{_sbindir}/load_policy || :; fi
fi
if [ -d /run/systemd/system ]; then systemctl daemon-reload || :; fi

%files
%license LICENSE
%{_bindir}/safyre-greeter
%{_tmpfilesdir}/safyre-greeter.conf
%{_datadir}/selinux/packages/targeted/safyre-greeter.cil
%dir %{_sysconfdir}/safyre
%dir %attr(0750, greetd, greetd) %{_localstatedir}/lib/safyre-greeter
%dir %attr(0750, greetd, greetd) %{_localstatedir}/log/safyre-greeter
%dir %{_datadir}/safyre
%{_datadir}/safyre/greetd/
%{_datadir}/safyre/regreet/
%dir %{_unitdir}/greetd.service.d
%{_unitdir}/greetd.service.d/safyre.conf

%changelog
* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-11
- Rebuilt in step with safyre-desktop (Plasma removal groundwork).

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-10
- Rebuilt in step with safyre-greeter (meniscus login screen).
- Needs meniscus with the login screen mode (--greeter).
- The wrapper no longer mistakes a quick exit after "started" for a crash.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-9
- Rebuilt in step with safyre-session 0.1.0-9 (Touch Bar screenshot button).
- The fallback wrapper for the coming meniscus login screen (not used yet).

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
