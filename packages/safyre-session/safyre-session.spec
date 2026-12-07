Name:           safyre-session
Version:        0.1.0
Release:        5%{?dist}
Summary:        The Safyre desktop sessions (niri, and the meniscus preview)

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
# Play/pause/next/previous keys under meniscus.
Requires:       playerctl
# dbus-update-activation-environment, used by safyre-session.
Requires:       dbus-tools
# The password window for pkexec (both sessions start it).
Requires:       polkit-kde
# The meniscus preview session: the compositor and what it starts.
Requires:       meniscus
Requires:       xwayland-satellite
Requires:       swaylock
Requires:       swayidle
Requires:       xdg-desktop-portal-wlr
# meniscus-portals.conf: everything but FileChooser and screen capture.
Requires:       xdg-desktop-portal-gtk
Requires:       safyre-theme = %{version}-%{release}
Requires:       safyre-branding = %{version}-%{release}

%description
Adds "Safyre" to the list of sessions on the login screen. It runs the niri
compositor with Safyre's own configuration: the Safyre wallpaper, a
black-and-white launcher (fuzzel) and notifications (mako), rounded windows,
and no bar along any screen edge.

It also adds "Safyre (meniscus preview)", which runs Safyre's own compositor,
meniscus (the drop desktop), while it is being tested on real hardware.

On Macs with a Touch Bar, it shows the media buttons (volume, brightness,
playback) by default, with F1-F12 under Fn; this applies to every session.

The Safyre theme applies only inside these sessions. Other sessions such as
Plasma are not changed.

%prep
%autosetup

%build
# Nothing to build: a shell script and configuration files.

%install
install -Dpm 0755 scripts/session/safyre-session %{buildroot}%{_bindir}/safyre-session
install -Dpm 0644 config/session/safyre.desktop %{buildroot}%{_datadir}/wayland-sessions/safyre.desktop
install -Dpm 0644 config/session/safyre-meniscus.desktop %{buildroot}%{_datadir}/wayland-sessions/safyre-meniscus.desktop
install -Dpm 0644 config/niri/config.kdl %{buildroot}%{_datadir}/safyre/niri/config.kdl
install -Dpm 0644 config/fuzzel/fuzzel.ini %{buildroot}%{_datadir}/safyre/fuzzel/fuzzel.ini
install -Dpm 0644 config/mako/config %{buildroot}%{_datadir}/safyre/mako/config
install -Dpm 0644 config/tiny-dfr/config.toml %{buildroot}%{_sysconfdir}/tiny-dfr/config.toml
install -Dpm 0644 config/portals/meniscus-portals.conf %{buildroot}%{_datadir}/xdg-desktop-portal/meniscus-portals.conf
install -Dpm 0644 config/portals/xdpw-meniscus %{buildroot}%{_sysconfdir}/xdg/xdg-desktop-portal-wlr/meniscus

%check
# desktop-file-validate does not know DesktopNames, the key login managers use
# for session files (niri's own session file has it too). Any other message fails.
for f in safyre.desktop safyre-meniscus.desktop; do
  out=$(desktop-file-validate %{buildroot}%{_datadir}/wayland-sessions/$f 2>&1 || :)
  if [ -n "$(printf '%s\n' "$out" | grep -v 'key "DesktopNames"' | grep .)" ]; then
    printf '%s\n' "$out"
    exit 1
  fi
done

%files
%license LICENSE
%{_bindir}/safyre-session
%{_datadir}/wayland-sessions/safyre.desktop
%{_datadir}/wayland-sessions/safyre-meniscus.desktop
%dir %{_datadir}/safyre
%{_datadir}/safyre/niri/
%{_datadir}/safyre/fuzzel/
%{_datadir}/safyre/mako/
# Which portal answers what under meniscus (the picker is Safyre Files').
%{_datadir}/xdg-desktop-portal/meniscus-portals.conf
# Screen sharing under meniscus: which screen is picked in fuzzel.
%config(noreplace) %{_sysconfdir}/xdg/xdg-desktop-portal-wlr/meniscus
# tiny-dfr (the Touch Bar) merges this over its own defaults.
%config(noreplace) %{_sysconfdir}/tiny-dfr/config.toml

%changelog
* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-5
- Both sessions start a polkit agent (KDE's, now required), so apps can
  ask for the password (Safyre Files installing an RPM with pkexec).
  Under meniscus, meniscus itself starts it.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-4
- Portals config for the meniscus session: Open/Save/Choose folder go to
  Safyre Files' picker (GTK's if it isn't installed), screen sharing and
  screenshots to xdg-desktop-portal-wlr, the rest to GTK (now required).
- Screen sharing under meniscus picks the screen in fuzzel
  (/etc/xdg/xdg-desktop-portal-wlr/meniscus).

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-3
- The Touch Bar shows the media buttons (volume, brightness, playback)
  without Fn; F1-F12 are under Fn. Requires playerctl for the media keys.

* Sun Dec 06 2026 Safyre OS contributors - 0.1.0-2
- Add the "Safyre (meniscus preview)" session (safyre-session --meniscus).
  "Safyre" itself still runs niri until meniscus passes on the Mac.

* Sun Dec 06 2026 Safyre OS contributors - 0.1.0-1
- First release: niri session with Safyre config, launcher, notifications.
