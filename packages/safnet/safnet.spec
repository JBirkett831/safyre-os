# safnet: Safyre's private web browser, built from a pinned commit. Rust
# libraries are bundled (see fetch-sources.sh).
%global commit 9ff6e0c9fc149d8746f2a3c90378c5d7217b6fe2
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           safnet
Version:        0.1.0
Release:        0.11.20261213git%{shortcommit}%{?dist}
Summary:        SafNet: private web browser
# Listed in Saf Store.
Provides:       safyre-app = 1

# safnet itself is MIT. The rest comes from the bundled Rust libraries
# (from %%cargo_license_summary; per-library list in LICENSE.dependencies).
SourceLicense:  MIT
License:        MIT AND Apache-2.0 AND BSD-3-Clause AND CDLA-Permissive-2.0 AND ISC AND MPL-2.0 AND Unicode-3.0 AND Zlib AND (0BSD OR MIT OR Apache-2.0) AND (Apache-2.0 OR MIT) AND (Apache-2.0 OR ISC OR MIT) AND (Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT) AND (MIT OR Apache-2.0 OR Zlib) AND (Unlicense OR MIT) AND OFL-1.1
URL:            https://github.com/JBirkett831/safnet
Source0:        %{name}-%{commit}.tar.gz
Source1:        %{name}-%{commit}-vendor.tar.xz

BuildRequires:  cargo-rpm-macros >= 26
BuildRequires:  desktop-file-utils
BuildRequires:  gcc
BuildRequires:  pkgconfig(gtk4)
BuildRequires:  pkgconfig(webkitgtk-6.0)

Requires:       webkitgtk6.0
# WebRTC calls (Discord, Meet…): webrtcbin and its ICE transport.
Requires:       gstreamer1-plugins-bad-free
Requires:       libnice-gstreamer1
Requires:       gtk4
Requires:       glib2
# xdg-settings, for "make default browser".
Requires:       xdg-utils
# SafNet search (the default search) runs on this local service.
Requires:       safnet-search >= 2026.12.6-2
Recommends:     meniscus
# The save picker.
Recommends:     safyre-files
Provides:       bundled(crate(safnet)) = %{version}

%description
SafNet is Safyre's web browser, private by default: trackers are blocked,
sites you aren't signed into are forgotten when you close them, and nothing
is sent anywhere. It is shaped for the meniscus drop desktop.

%prep
%autosetup -n %{name}-%{commit} -a1
%cargo_prep -v vendor

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
install -Dpm 0755 target/rpm/safnet %{buildroot}%{_bindir}/safnet
desktop-file-install --dir=%{buildroot}%{_datadir}/applications safnet.desktop
install -Dpm 0644 data/safnet.svg %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/safnet.svg

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/safnet.desktop
# Unit tests only; drawing needs a screen.
%cargo_test -- --lib

%files
%license LICENSE LICENSE.dependencies cargo-vendor.txt data/maps/LICENSE.maplibre.txt data/maps/LICENSE.noto.txt
%doc README.md
%{_bindir}/safnet
%{_datadir}/applications/safnet.desktop
%{_datadir}/icons/hicolor/scalable/apps/safnet.svg

%changelog
* Sun Dec 13 2026 Safyre OS contributors - 0.1.0-0.11.20261213git9ff6e0c
- Voice and video calls work: pull in the libnice GStreamer plugin WebRTC needs.

* Sun Dec 13 2026 Safyre OS contributors - 0.1.0-0.10.20261213git9ff6e0c
- Keeps running if the session bus goes away (no more losing every tab).
- Brings tabs back after a crash; background tabs sleep after 10 minutes.
- Super+A/C/X/V select all, copy, cut and paste.

* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.9.20261212git9f6a23f
- Listed in Saf Store (safyre-app tag, store summary).

* Thu Dec 10 2026 Safyre OS contributors - 0.1.0-0.8.20261210git9f6a23f
- Shopping tab removed from SafNet search (no reliable prices).

* Thu Dec 10 2026 Safyre OS contributors - 0.1.0-0.7.20261210git0158104
- Maps tab in SafNet search: Paper map, place search, place drops that rise
  from the map, save a region for offline use.

* Thu Dec 10 2026 Safyre OS contributors - 0.1.0-0.6.20261210gitc1cf152
- Block list trailing dots, IPv6 addresses, typed-only sign-in, file-share
  links refused, held picker downloads, screen share refused, mic mark count.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-0.5.20261209gitceaeecb
- Microphone per site: "Allow microphone" in the dot's panel; sites that
  ask without it are refused and the dot shows "mic".

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-0.4.20261209git03c6e8d
- Ctrl+H hides the bar too, so only the page shows.
- The dot by the bar shows on every page (Search engine… from a new tab).
- No flash when a new tab opens: a stand-in page fades out once it has drawn.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-0.3.20261209git570e41c
- SafNet search: its own drop-styled results page (Pages, Images, Videos),
  run on the local safnet-search service; now the default search.

* Tue Dec 08 2026 Safyre OS contributors - 0.1.0-0.2.20261208git206939d
- Block sites: links, redirects, popups and frames to them never load.

* Tue Dec 08 2026 Safyre OS contributors - 0.1.0-0.1.20261208git4f3a73a
- First release.
