# meniscus: Safyre's own Wayland compositor (the drop desktop), built from a
# pinned commit. Rust libraries are bundled (see fetch-sources.sh).
%global commit 7b54a37b648fb77dea7c7a9eb0c12d1855af44de
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           meniscus
Version:        0.1.0
Release:        0.38.20261212git%{shortcommit}%{?dist}
Summary:        The drop desktop: Safyre's Wayland compositor

# meniscus itself is MIT. The rest comes from the bundled Rust libraries
# (from %%cargo_license_summary; per-library list in LICENSE.dependencies).
SourceLicense:  MIT
License:        MIT AND Apache-2.0 AND ISC AND Zlib AND Unicode-3.0 AND (0BSD OR MIT OR Apache-2.0) AND (Apache-2.0 OR MIT) AND (Apache-2.0 OR MIT OR Unlicense) AND (Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT) AND (BSD-2-Clause OR Apache-2.0 OR MIT) AND (MIT OR Apache-2.0 OR Zlib) AND (BSD-3-Clause OR Apache-2.0) AND (Unlicense OR MIT)
URL:            https://github.com/JBirkett831/meniscus
Source0:        %{name}-%{commit}.tar.gz
Source1:        %{name}-%{commit}-vendor.tar.xz

BuildRequires:  cargo-rpm-macros >= 26
BuildRequires:  pkgconfig(libseat)
BuildRequires:  pkgconfig(libinput)
BuildRequires:  pkgconfig(libudev)
BuildRequires:  pkgconfig(gbm)
BuildRequires:  pkgconfig(egl)
BuildRequires:  pkgconfig(xkbcommon)

# Fonts and cursors meniscus draws with.
Requires:       rsms-inter-fonts
Requires:       adwaita-cursor-theme
# notify-send: the "Screenshot saved" notice.
Requires:       libnotify
# The lock screen checks the password with libpam (opened at run time);
# swaylock locks instead if meniscus can't.
Requires:       pam-libs
Requires:       swaylock
# The water drop battery gauge, a meniscus gadget (opened from the wheel).
Recommends:     safyre-battery
Recommends:     safyre-settings
# Safyre's terminal (Super+Enter opens it when installed, else plain kitty).
Recommends:     safyre-terminal
# Safyre's image editor.
Recommends:     safyre-image
# Safyre's 3D designer.
Recommends:     saf3d
# Safyre's live voice changer.
Recommends:     safyre-voice
# Saf Store: get Safyre apps back, and new ones.
Recommends:     saf-store
# Safyre Notes: write things down.
Recommends:     safyre-notes
# Safyre Code: write code, here or on a server.
Recommends:     safyre-code
Provides:       bundled(crate(meniscus)) = %{version}

%description
meniscus is the Safyre desktop's Wayland compositor. Every app sits in a water
drop on a white page; drops are resized by scrolling on their water ring, from
tiny droplets to near-full-screen puddles. Related drops are joined by wires,
apps put away become beads, and a half-ring in the corner launches apps.

%prep
%autosetup -n %{name}-%{commit} -a1
%cargo_prep -v vendor

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
install -Dpm 0755 target/rpm/meniscus %{buildroot}%{_bindir}/meniscus
# The root helper for first-start setup; safyre-greeter's socket starts it.
install -Dpm 0755 target/rpm/safyre-setup-helper %{buildroot}%{_libexecdir}/safyre-setup-helper

%check
# The model and shell unit tests; the GPU and Wayland tests need a screen.
%cargo_test -- --lib

%files
%license LICENSE LICENSE.dependencies cargo-vendor.txt
%doc README.md
%{_bindir}/meniscus
%{_libexecdir}/safyre-setup-helper

%changelog
* Sun Dec 13 2026 Safyre OS contributors - 0.1.0-0.38.20261212git7b54a37
- Recommends safyre-code (Safyre Code).

* Sun Dec 13 2026 Safyre OS contributors - 0.1.0-0.37.20261212git7b54a37
- Recommends safyre-notes (Safyre Notes).

* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.36.20261212git7b54a37
- Recommends saf-store (Saf Store).

* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.35.20261212git7b54a37
- Super+A selects all (like Super+C/V).
- Beads sit behind drops unless the drop they hang from is in front.
- Waits for an app's GPU to finish a frame before showing it (SafNet
  GIFs flashed white between frames).

* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-0.34.20261211gitd694346
- First-start setup: a fresh Safyre with no accounts shows one drop (Wi-Fi
  only if offline, then name and password) and logs straight in; the
  safyre-setup-helper root helper; the keyboard follows the system layout.

* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-0.33.20261210git364e0d8
- Recommends safyre-voice, Safyre's live voice changer.

* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-0.32.20261210git364e0d8
- Recommends saf3d, Safyre's 3D designer.

* Thu Dec 10 2026 Safyre OS contributors - 0.1.0-0.31.20261210git364e0d8
- Recommends safyre-image, Safyre's image editor.

* Thu Dec 10 2026 Safyre OS contributors - 0.1.0-0.30.20261210git364e0d8
- Rise motion: an app's new window can grow out of a point in its opener.
- A window that asks for a fixed small size gets a small drop.

* Thu Dec 10 2026 Safyre OS contributors - 0.1.0-0.29.20261210gitdc68687
- Login screen: no longer falls back to ReGreet when nobody touches a key or
  the trackpad in the first 20 s after boot (input devices were only handed
  over on the first input).

* Thu Dec 10 2026 Safyre OS contributors - 0.1.0-0.28.20261210gitae6c5fa
- Settings put away from a second monitor goes into the one corner bead.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-0.27.20261209gitf584334
- Recommends safyre-terminal, so dnf upgrade installs Safyre Terminal
  system-wide.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-0.26.20261209gitf584334
- The lock screen (idle, before sleep) is the login screen's look, drawn by
  meniscus over the running session, instead of swaylock's black screen.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-0.25.20261209git7be1720
- A login screen mode (--greeter) run by greetd: one drop with your name and a
  bead password field, the clock above, sessions bottom-left, sleep / restart /
  shut down bottom-right.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-0.24.20261209gitaf71974
- Print saves a screenshot of the screen under the pointer, Alt+Print one of the
  focused drop (Super+Shift+3 / Super+Shift+4 on a Mac keyboard), in
  ~/Pictures/Screenshots, also copied to the clipboard.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-0.23.20261209gitec9958e
- Starts Safyre's own password prompt (safyre-polkit-agent) instead of
  KDE's, restarts it if it stops, and falls back to KDE's after repeated
  failures.
- Password prompts open round in the middle of the screen, stay above
  every drop, and are never wired, put away, remembered or spread to
  full screen.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-0.22.20261209gitfcb9889
- A put-away bead's hover name is plain white text with a thin black
  border.

* Tue Dec 08 2026 Safyre OS contributors - 0.1.0-0.21.20261208gitb09aad9
- Apps can ask for their drop's visible outline on the motion socket
  (SafNet keeps its bar and tab beads inside the drop with it).

* Tue Dec 08 2026 Safyre OS contributors - 0.1.0-0.20.20261208git7fe627d
- Settings slips beneath its corner bead when it shrinks away, instead of
  lingering on top of it.
- Hovering a put-away bead shows its app's name above it.

* Tue Dec 08 2026 Safyre OS contributors - 0.1.0-0.19.20261208git7f489c7
- A larger glass bead in the bottom-right corner (or Super+,) opens Safyre
  Settings, which swells out of it and shrinks back into it; parked beads
  now line up to its left.
- Plasma's invisible xwaylandvideobridge window no longer shows as a black
  drop.
- A full screen app's corners take clicks.

* Tue Dec 08 2026 Safyre OS contributors - 0.1.0-0.18.20261208gitcf91ca9
- Live settings from ~/.config/safyre/settings.toml (Safyre Settings):
  keyboard, touchpad and mouse, screens, wallpaper, cursor size, lock and
  sleep times; outputs.json; --list-bindings; login apps start; mako uses
  the user's config; language and formats from ~/.config/locale.conf.

* Tue Dec 08 2026 Safyre OS contributors - 0.1.0-0.17.20261208git1783d89
- Gadgets (Safyre Battery): always a round drop, never wired, opens
  top-left at its own size, one at a time, moves on a plain drag, and is
  told how its drop moves (motion socket).

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.16.20261207git0833d53
- Super+Shift+T reopens the most recently closed drop.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.15.20261207git3268491
- Super+Enter and terminal apps from the half-ring open in Safyre
  Terminal when it is installed (else kitty).

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.14.20261207git921d1ea
- The session starts graphical-session.target, so the portals run and
  apps use the Safyre Files picker instead of their own dialogs.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.13.20261207git03ab534
- The session starts the polkit agent (polkit-kde), so pkexec can ask
  for a password (Safyre Files installing an RPM).

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.12.20261207git37f26f7
- The session restarts already-running portals so they pick up the
  meniscus portal config.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.11.20261207git4f10d68
- Drops show the whole app at any size: shrinking a drop scales the
  page down instead of narrowing the view.
- Safyre Terminal counts as a terminal for Mod+C / Mod+V.
- The glass ring no longer shows a ghost of the app's opposite edge.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.10.20261207gita7e4f66
- An app going full screen (YouTube, F11) fills its drop at the
  drop's size; Mod+F makes the drop fill the screen.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.9.20261207git4b67f7b
- Apps can go full screen (YouTube's button, F11, --fullscreen).
- Clipboard tools (wl-copy) no longer show up as a drop.
- Resizing with the scroll keeps to the drop it started on.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.8.20261207git92a244a
- Mod+C / Mod+V copy and paste, like on a Mac (terminals get
  Ctrl+Shift+C / Ctrl+Shift+V).

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.7.20261207gite32512e
- Media keys work: volume, mute, mic, brightness, keyboard light and
  playback (also the Touch Bar's buttons), even on the lock screen.
- Mod+F steps drop -> puddle -> full screen (edge to edge) -> drop.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.6.20261207git8ece440
- Touchpad scrolling is no longer "natural": fingers down scroll down
  the page. Resizing a drop still follows the fingers.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.5.20261207gitede2a4b
- Scrolling to resize a drop follows the fingers (up grows, down shrinks).
  Apps such as Firefox no longer get stuck scrolling on the real screen.

* Mon Dec 07 2026 Safyre OS contributors - 0.1.0-0.4.20261207gita4ec0b0
- Frosted glass: drop rings and beads blur the page under them; wires
  tuck under the drops. Apps opened from the half-ring hang from it and
  arrive along a wire; shortcuts on the corner act on all its drops;
  Shift+Super+drag draws a wire from anywhere in a drop.

* Sun Dec 06 2026 Safyre OS contributors - 0.1.0-0.3.20261206gitfde80fd
- Thinner water ring; the app's own edge shows through it as glass.

* Sun Dec 06 2026 Safyre OS contributors - 0.1.0-0.2.20261206git6964217
- Runs on the Mac from the login screen; every monitor gets its own page;
  the power key sleeps; the lock screen shows its ring.

* Sun Dec 06 2026 Safyre OS contributors - 0.1.0-0.1.20261206git43cbe0e
- First package: the drop desktop through milestone 5's hardware backend.
