Name:           safyre-session
Version:        0.1.0
Release:        1%{?dist}
Summary:        The Safyre desktop session (placeholder: stock niri)

License:        MIT
URL:            https://github.com/JBirkett831/safyre-os
Source0:        %{name}-%{version}.tar.gz

BuildArch:      noarch
BuildRequires:  desktop-file-utils
Requires:       niri
Requires:       fuzzel
Requires:       mako
Requires:       swaybg
Requires:       kitty
Requires:       brightnessctl
Requires:       wireplumber
# dbus-update-activation-environment, used by safyre-session.
Requires:       dbus-tools
Requires:       safyre-theme = %{version}-%{release}
Requires:       safyre-branding = %{version}-%{release}

%description
Adds "Safyre" to the list of sessions on the login screen. It runs the niri
compositor with Safyre's own configuration: the Safyre wallpaper, a
black-and-white launcher (fuzzel) and notifications (mako), rounded windows,
and no bar along any screen edge.

The Safyre theme applies only inside this session. Other sessions such as
Plasma are not changed.

%prep
%autosetup

%build
# Nothing to build: a shell script and configuration files.

%install
install -Dpm 0755 scripts/session/safyre-session %{buildroot}%{_bindir}/safyre-session
install -Dpm 0644 config/session/safyre.desktop %{buildroot}%{_datadir}/wayland-sessions/safyre.desktop
install -Dpm 0644 config/niri/config.kdl %{buildroot}%{_datadir}/safyre/niri/config.kdl
install -Dpm 0644 config/fuzzel/fuzzel.ini %{buildroot}%{_datadir}/safyre/fuzzel/fuzzel.ini
install -Dpm 0644 config/mako/config %{buildroot}%{_datadir}/safyre/mako/config

%check
# desktop-file-validate does not know DesktopNames, the key login managers use
# for session files (niri's own session file has it too). Any other message fails.
out=$(desktop-file-validate %{buildroot}%{_datadir}/wayland-sessions/safyre.desktop 2>&1 || :)
if [ -n "$(printf '%s\n' "$out" | grep -v 'key "DesktopNames"' | grep .)" ]; then
  printf '%s\n' "$out"
  exit 1
fi

%files
%license LICENSE
%{_bindir}/safyre-session
%{_datadir}/wayland-sessions/safyre.desktop
%dir %{_datadir}/safyre
%{_datadir}/safyre/niri/
%{_datadir}/safyre/fuzzel/
%{_datadir}/safyre/mako/

%changelog
* Sun Dec 06 2026 Safyre OS contributors - 0.1.0-1
- First release: niri session with Safyre config, launcher, notifications.
