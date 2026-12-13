Name:           safyre-greeter
Version:        0.1.0
Release:        14%{?dist}
Summary:        Safyre login screen (meniscus, with ReGreet as fallback)

License:        MIT
URL:            https://github.com/JBirkett831/safyre-os
Source0:        %{name}-%{version}.tar.gz

BuildArch:      noarch
BuildRequires:  systemd-rpm-macros
Requires:       greetd
# The login screen itself (meniscus --greeter), with first-start setup and
# its root helper (/usr/libexec/safyre-setup-helper).
Requires:       meniscus >= 0.1.0-0.34
# What the setup helper runs: nmcli (Wi-Fi), useradd/chpasswd/userdel, and
# curl (the time zone lookup).
Requires:       NetworkManager
Requires:       shadow-utils
Requires:       curl
# ReGreet and cage are the fallback login screen.
Requires:       regreet
# dbus-run-session, which the greeter command uses.
Requires:       dbus-daemon
Requires:       cage
# logger, which the fallback wrapper uses to say why it started ReGreet.
Requires:       util-linux-core
Requires(post): policycoreutils
Requires(postun): policycoreutils
%{?systemd_requires}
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

On a computer with no people accounts yet, the login screen asks for your name
and a password instead (first-start setup). A socket-started root helper,
safyre-setup-helper from meniscus, makes that first account; it refuses every
request once anyone has an account.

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
# First-start setup: the helper's socket and service, on by default, and the
# SELinux rules that let the login screen reach it.
install -Dpm 0644 config/setup/safyre-setup.socket %{buildroot}%{_unitdir}/safyre-setup.socket
install -Dpm 0644 config/setup/safyre-setup.service %{buildroot}%{_unitdir}/safyre-setup.service
install -Dpm 0644 config/setup/80-safyre-setup.preset %{buildroot}%{_presetdir}/80-safyre-setup.preset
install -Dpm 0644 config/setup/safyre-setup.cil %{buildroot}%{_datadir}/selinux/packages/targeted/safyre-setup.cil
install -d %{buildroot}%{_sysconfdir}/safyre %{buildroot}%{_localstatedir}/lib/safyre-greeter %{buildroot}%{_localstatedir}/log/safyre-greeter

%post
# Install the label rules first, so the folders are created with them.
if [ -x %{_sbindir}/semodule ]; then
  %{_sbindir}/semodule -n -X 200 -i %{_datadir}/selinux/packages/targeted/safyre-greeter.cil || :
  %{_sbindir}/semodule -n -X 200 -i %{_datadir}/selinux/packages/targeted/safyre-setup.cil || :
  if %{_sbindir}/selinuxenabled; then %{_sbindir}/load_policy || :; fi
fi
%tmpfiles_create %{_tmpfilesdir}/safyre-greeter.conf
%{_sbindir}/restorecon -R %{_localstatedir}/lib/safyre-greeter %{_localstatedir}/log/safyre-greeter || :
# Make systemd notice the new drop-in. It only matters if greetd is in use.
if [ -d /run/systemd/system ]; then systemctl daemon-reload || :; fi
# Enable the setup socket per its preset (first install only).
%systemd_post safyre-setup.socket

%preun
%systemd_preun safyre-setup.socket safyre-setup.service

%postun
if [ "$1" -eq 0 ] && [ -x %{_sbindir}/semodule ]; then
  %{_sbindir}/semodule -n -X 200 -r safyre-greeter || :
  %{_sbindir}/semodule -n -X 200 -r safyre-setup || :
  if %{_sbindir}/selinuxenabled; then %{_sbindir}/load_policy || :; fi
fi
if [ -d /run/systemd/system ]; then systemctl daemon-reload || :; fi
# No restart: a running helper finishes its setup on the old binary.
%systemd_postun safyre-setup.socket safyre-setup.service

%files
%license LICENSE
%{_bindir}/safyre-greeter
%{_tmpfilesdir}/safyre-greeter.conf
%{_datadir}/selinux/packages/targeted/safyre-greeter.cil
%{_datadir}/selinux/packages/targeted/safyre-setup.cil
%{_unitdir}/safyre-setup.socket
%{_unitdir}/safyre-setup.service
%{_presetdir}/80-safyre-setup.preset
%dir %{_sysconfdir}/safyre
%dir %attr(0750, greetd, greetd) %{_localstatedir}/lib/safyre-greeter
%dir %attr(0750, greetd, greetd) %{_localstatedir}/log/safyre-greeter
%dir %{_datadir}/safyre
%{_datadir}/safyre/greetd/
%{_datadir}/safyre/regreet/
%dir %{_unitdir}/greetd.service.d
%{_unitdir}/greetd.service.d/safyre.conf

%changelog
* Sun Dec 13 2026 Safyre OS contributors - 0.1.0-14
- Lockstep 0.1.0-14.

* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-13
- Lockstep 0.1.0-13.

* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-12
- First-start setup: the safyre-setup socket and service, their SELinux
  rule, and a text setup before ReGreet when meniscus fails with no accounts.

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
