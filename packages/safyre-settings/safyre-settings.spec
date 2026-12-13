# safyre-settings: Safyre's settings app (replaces Plasma's System Settings on
# meniscus), built from a pinned commit. Rust libraries are bundled (see
# fetch-sources.sh).
%global commit c21b13ce218743b408055c6c936c99a60762d0b7
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           safyre-settings
Version:        0.1.0
Release:        0.11.20261213git%{shortcommit}%{?dist}
Summary:        Safyre Settings: change how Safyre looks and works
# Listed in Saf Store.
Provides:       safyre-app = 1

# safyre-settings itself is MIT. The rest comes from the bundled Rust libraries
# (from %%cargo_license_summary; per-library list in LICENSE.dependencies).
SourceLicense:  MIT
License:        MIT AND Apache-2.0 AND BSD-2-Clause AND BSD-3-Clause AND ISC AND Zlib AND Unicode-3.0 AND (0BSD OR MIT OR Apache-2.0) AND (Apache-2.0 OR MIT) AND (Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT) AND (BSD-2-Clause OR Apache-2.0 OR MIT) AND (MIT OR Apache-2.0 OR Zlib) AND (Unlicense OR MIT)
URL:            https://github.com/JBirkett831/safyre-settings
Source0:        %{name}-%{commit}.tar.gz
Source1:        %{name}-%{commit}-vendor.tar.xz
Source2:        safyre-updates@.service
Source3:        safyre-updates.timer
Source4:        80-safyre-updates.preset
Source5:        org.safyre.install.policy

BuildRequires:  cargo-rpm-macros >= 26
BuildRequires:  desktop-file-utils
BuildRequires:  systemd-rpm-macros
BuildRequires:  pkgconfig(egl)
BuildRequires:  pkgconfig(xkbcommon)
BuildRequires:  pkgconfig(wayland-client)

# The font everything is written in (as in Safyre's notifications).
Requires:       ibm-plex-mono-fonts
# winit loads these at run time.
Requires:       libxkbcommon
Requires:       libwayland-client
Requires:       libwayland-egl
# The tools and services the pages talk to.
Requires:       NetworkManager
Requires:       bluez
Requires:       wireplumber
Requires:       pulseaudio-utils
Requires:       brightnessctl
Requires:       upower
Requires:       accountsservice
# The password prompt talks to polkit 127's agent helper.
Requires:       polkit >= 127
Requires:       xdg-utils
Requires:       glib2
Requires:       systemd
# Updates: PackageKit for system packages (offline, at restart),
# Flatpak live; notify-send for the notice; curl for the new-version check.
Requires:       PackageKit
Requires:       libnotify
Requires:       curl
Recommends:     flatpak
Recommends:     cups-client
Recommends:     mako
# Screens, keyboard, touchpad and wallpaper are applied by meniscus.
Recommends:     meniscus
Provides:       bundled(crate(safyre-settings)) = %{version}

%description
Safyre Settings is the settings app for the meniscus drop desktop: Wi-Fi,
Bluetooth, sound, screens, battery and power, keyboard, touchpad and mouse,
wallpaper, notifications, users, date and time, language, default and
startup apps, printers, updates and about. Its pages sit round a ring of beads; type
anywhere to search.

%package -n safyre-install
Summary:        Safyre's Install drop (live ISO)
Requires:       %{name}%{?_isa} = %{version}-%{release}
# Written in Inter, like the setup drop.
Requires:       rsms-inter-fonts
Requires:       polkit
Requires:       systemd
Requires:       util-linux
Requires:       xdg-utils
# The installer behind the drop: Anaconda runs without a screen, from a
# kickstart the helper writes. Missing rsync is a late install failure.
Requires:       anaconda-core
Requires:       anaconda-tui
Requires:       rsync

%description -n safyre-install
The Install drop for the Safyre OS live ISO, and the root helper it asks (through
polkit) to put Safyre on one whole disk with Anaconda. Installed systems do not
have it: the installer removes it when it is done.

%prep
%autosetup -n %{name}-%{commit} -a1
%cargo_prep -v vendor

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
install -Dpm 0755 target/rpm/safyre-settings %{buildroot}%{_bindir}/safyre-settings
# The password prompt (polkit agent); meniscus starts it.
install -Dpm 0755 target/rpm/safyre-polkit-agent %{buildroot}%{_libexecdir}/safyre-polkit-agent
# The updater: Settings runs it; a daily user timer looks for updates.
install -Dpm 0755 target/rpm/safyre-updates %{buildroot}%{_libexecdir}/safyre-updates
install -Dpm 0644 %{SOURCE2} %{buildroot}%{_userunitdir}/safyre-updates@.service
install -Dpm 0644 %{SOURCE3} %{buildroot}%{_userunitdir}/safyre-updates.timer
install -Dpm 0644 %{SOURCE4} %{buildroot}%{_userpresetdir}/80-safyre-updates.preset
desktop-file-install --dir=%{buildroot}%{_datadir}/applications safyre-settings.desktop
# The Install drop (live ISO): the drop, its root helper, its polkit action and
# the shim that keeps Anaconda from rebooting the live system.
install -Dpm 0755 target/rpm/safyre-install %{buildroot}%{_bindir}/safyre-install
install -Dpm 0755 target/rpm/safyre-install-helper %{buildroot}%{_libexecdir}/safyre-install-helper
install -Dpm 0755 data/install/systemctl %{buildroot}%{_libexecdir}/safyre-install/bin/systemctl
install -Dpm 0644 %{SOURCE5} %{buildroot}%{_datadir}/polkit-1/actions/org.safyre.install.policy
desktop-file-install --dir=%{buildroot}%{_datadir}/applications safyre-install.desktop

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/safyre-settings.desktop
desktop-file-validate %{buildroot}%{_datadir}/applications/safyre-install.desktop
# Page and settings tests (fake system); drawing needs a screen.
%cargo_test -- --lib

%post
%systemd_user_post safyre-updates.timer

# %%systemd_user_post only presets on a first install; enable the timer on
# upgrade from the releases before it existed.
%triggerpostun -- safyre-settings < 0.1.0-0.5
systemctl --no-reload --global preset safyre-updates.timer >/dev/null 2>&1 || :

%preun
%systemd_user_preun safyre-updates.timer

%files
%license LICENSE LICENSE.dependencies cargo-vendor.txt
%doc README.md
%{_bindir}/safyre-settings
%{_libexecdir}/safyre-polkit-agent
%{_datadir}/applications/safyre-settings.desktop
%{_libexecdir}/safyre-updates
%{_userunitdir}/safyre-updates@.service
%{_userunitdir}/safyre-updates.timer
%{_userpresetdir}/80-safyre-updates.preset

%files -n safyre-install
%{_bindir}/safyre-install
%{_libexecdir}/safyre-install-helper
%dir %{_libexecdir}/safyre-install
%dir %{_libexecdir}/safyre-install/bin
%{_libexecdir}/safyre-install/bin/systemctl
%{_datadir}/applications/safyre-install.desktop
%{_datadir}/polkit-1/actions/org.safyre.install.policy

%changelog
* Sun Dec 13 2026 Safyre OS contributors - 0.1.0-0.11.20261213gitc21b13c
- Install drop is written in Inter, like the setup drop (was IBM Plex Mono).

* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.10.20261212git06614af
- Listed in Saf Store (safyre-app tag, store summary).

* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.9.20261212git06614af
- Look page says "color", not "colour".

* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.8.20261212git8bcd5e4
- New safyre-install subpackage: the Install drop for Safyre live ISOs.

* Thu Dec 10 2026 Safyre OS contributors - 0.1.0-0.7.20261210git8fe416b
- Updates: "A new Safyre OS version is available" (no Fedora number).

* Thu Dec 10 2026 Safyre OS contributors - 0.1.0-0.6.20261210git89a2f59
- Updates: Update now installs live; no false new-release notice.
- Keyboard and Display can copy settings to the login screen.
- One Settings even when started twice at once; clock read off the UI thread.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-0.5.20261209git7768af5
- Adds Updates: a page listing system and app updates with Update now and
  Restart and update, and a once-a-day check that downloads them and says
  when they are ready. A second Settings start opens the page in the window
  already open.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-0.4.20261209git773e4f9
- Adds safyre-polkit-agent, Safyre's password prompt: one round drop
  with the request, your name and the password as beads; a wrong
  password ripples, Esc cancels.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-0.3.20261209gitaa46162
- Joining a locked Wi-Fi network focuses the password field; 802.1X networks ask for a user name too.

* Tue Dec 08 2026 Safyre OS contributors - 0.1.0-0.2.20261208git9e1ae67
- The home screen shows the time in place of "Settings".

* Tue Dec 08 2026 Safyre OS contributors - 0.1.0-0.1.20261208git2c1187e
- First release: fifteen settings pages on a ring of drops.
