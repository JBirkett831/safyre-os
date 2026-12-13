Name:           safyre-session
Version:        0.1.0
Release:        14%{?dist}
Summary:        The Safyre desktop sessions (meniscus, and niri as fallback)

License:        MIT
URL:            https://github.com/JBirkett831/safyre-os
Source0:        %{name}-%{version}.tar.gz

BuildArch:      noarch
BuildRequires:  desktop-file-utils
BuildRequires:  systemd-rpm-macros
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
# The password window for pkexec: Safyre's own (in safyre-settings), in both
# sessions.
Requires:       safyre-settings >= 0.1.0-0.4
# Power profiles, used by the battery gadget and settings.
Requires:       ppd-service
# Qt apps (Safyre Settings and others) need the Wayland platform plugin.
Requires:       qt6-qtwayland
# Creates Documents, Pictures, ... on first login (Safyre Files, screenshots).
Requires:       xdg-user-dirs
# The Safyre session: the compositor and what it starts.
Requires:       meniscus
Requires:       xwayland-satellite
Requires:       swaylock
Requires:       swayidle
Requires:       xdg-desktop-portal-wlr
# meniscus-portals.conf: everything but FileChooser and screen capture.
Requires:       xdg-desktop-portal-gtk
# Saved passwords (Secret Service), unlocked by the login password through
# greetd's PAM file.
Requires:       gnome-keyring
Requires:       gnome-keyring-pam
Requires:       safyre-theme = %{version}-%{release}
Requires:       safyre-branding = %{version}-%{release}
# %%post renames the login screen's remembered session.
Requires(post): sed

%description
Adds "Safyre" to the list of sessions on the login screen. It runs Safyre's
own compositor, meniscus: the drop desktop.

It also adds "Safyre (Niri)" as a fallback: the niri compositor with Safyre's
own configuration (the Safyre wallpaper, a black-and-white launcher (fuzzel)
and notifications (mako), rounded windows, no bar along any screen edge).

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
install -Dpm 0644 config/session/safyre-niri.desktop %{buildroot}%{_datadir}/wayland-sessions/safyre-niri.desktop
install -Dpm 0644 config/niri/config.kdl %{buildroot}%{_datadir}/safyre/niri/config.kdl
install -Dpm 0644 config/fuzzel/fuzzel.ini %{buildroot}%{_datadir}/safyre/fuzzel/fuzzel.ini
install -Dpm 0644 config/mako/config %{buildroot}%{_datadir}/safyre/mako/config
install -Dpm 0644 config/tiny-dfr/config.toml %{buildroot}%{_sysconfdir}/tiny-dfr/config.toml
install -Dpm 0644 config/tiny-dfr/screenshot.svg %{buildroot}%{_datadir}/tiny-dfr/screenshot.svg
install -Dpm 0644 config/portals/meniscus-portals.conf %{buildroot}%{_datadir}/xdg-desktop-portal/meniscus-portals.conf
install -Dpm 0644 config/portals/xdpw-meniscus %{buildroot}%{_sysconfdir}/xdg/xdg-desktop-portal-wlr/meniscus

install -dm 0755 '%{buildroot}%{_userunitdir}/app-geoclue\x2ddemo\x2dagent@autostart.service.d'
install -pm 0644 config/session/geoclue-agent-safyre.conf '%{buildroot}%{_userunitdir}/app-geoclue\x2ddemo\x2dagent@autostart.service.d/safyre.conf'
install -dm 0755 '%{buildroot}%{_userunitdir}/app-gnome\x2dkeyring\x2dsecrets@autostart.service.d'
install -pm 0644 config/session/gnome-keyring-secrets-safyre.conf '%{buildroot}%{_userunitdir}/app-gnome\x2dkeyring\x2dsecrets@autostart.service.d/safyre.conf'

%check
# desktop-file-validate does not know DesktopNames, the key login managers use
# for session files (niri's own session file has it too). Any other message fails.
for f in safyre.desktop safyre-niri.desktop; do
  out=$(desktop-file-validate %{buildroot}%{_datadir}/wayland-sessions/$f 2>&1 || :)
  if [ -n "$(printf '%s\n' "$out" | grep -v 'key "DesktopNames"' | grep .)" ]; then
    printf '%s\n' "$out"
    exit 1
  fi
done

%post
# The "meniscus preview" session became "Safyre". If the login screen
# (ReGreet) remembers the old name, point it at the new one, so the next
# login doesn't fall back to another session.
state=/var/lib/regreet/state.toml
if [ -f "$state" ]; then
  sed -i 's/= "Safyre (meniscus preview)"$/= "Safyre"/' "$state" || :
fi

%files
%license LICENSE
%{_bindir}/safyre-session
%{_datadir}/wayland-sessions/safyre.desktop
%{_datadir}/wayland-sessions/safyre-niri.desktop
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
%{_datadir}/tiny-dfr/screenshot.svg
# Keeps the geoclue demo agent from starting under meniscus.
%{_userunitdir}/app-geoclue*demo*agent@autostart.service.d/
# Hands the login-unlocked keyring to apps under meniscus and niri.
%{_userunitdir}/app-gnome*keyring*secrets@autostart.service.d/

%changelog
* Sun Dec 13 2026 Safyre OS contributors - 0.1.0-14
- The keyring your login password unlocks now reaches apps: no second
  "unlock your login keyring" prompt after logging in.

* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-13
- Lockstep 0.1.0-13.

* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-12
- Lockstep 0.1.0-12.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-11
- Rebuilt in step with safyre-desktop (Plasma removal groundwork).
- The password prompt is Safyre's in niri too; polkit-kde is no longer needed.
  The geoclue demo agent no longer starts under meniscus.
- Requires what Safyre used to get from Plasma: ppd-service, qt6-qtwayland, xdg-user-dirs.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-10
- Rebuilt in step with safyre-greeter (meniscus login screen).

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-9
- Touch Bar: a screenshot button (it sends Print).

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-8
- Under meniscus, the password prompt is Safyre's own (safyre-polkit-agent
  from safyre-settings, now required). KDE's stays as the fallback.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-7
- Apps can save passwords: gnome-keyring, unlocked when you log in.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-6
- "Safyre" now runs meniscus, the drop desktop (it passed a day's use on
  the Mac). The niri session is kept as "Safyre (Niri)"; the
  "Safyre (meniscus preview)" session is gone, and a login screen that
  remembered it now picks "Safyre".
- safyre-session runs meniscus by default; --niri runs niri.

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
