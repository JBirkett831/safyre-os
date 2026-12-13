# safyre-voice: Safyre's live voice changer (a virtual "Safyre Voice"
# microphone in PipeWire), built from a pinned commit. Rust libraries are
# bundled (see fetch-sources.sh). The neural voice model is not shipped: the
# app downloads it on request into ~/.local/share/safyre-voice/models.
%global commit a89b605a8fe695ff08bfc211a127e8cde8af29be
%global shortcommit %(c=%{commit}; echo ${c:0:7})

Name:           safyre-voice
Version:        0.2.0
Release:        0.1.20261212git%{shortcommit}%{?dist}
Summary:        Safyre Voice: change your voice live
# Listed in Saf Store.
Provides:       safyre-app = 1

# safyre-voice itself is MIT. The rest comes from the bundled Rust libraries
# (from %%cargo_license_summary; per-library list in LICENSE.dependencies).
SourceLicense:  MIT
License:        MIT AND Apache-2.0 AND BSL-1.0 AND ISC AND Zlib AND Unicode-3.0 AND OFL-1.1 AND Ubuntu-font-1.0 AND (0BSD OR MIT OR Apache-2.0) AND (Apache-2.0 OR MIT) AND (Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT) AND (BSD-2-Clause OR Apache-2.0 OR MIT) AND (BSD-3-Clause OR Apache-2.0) AND (BSD-3-Clause OR MIT OR Apache-2.0) AND (MIT OR Apache-2.0 OR LGPL-2.1-or-later) AND (MIT OR Apache-2.0 OR Zlib) AND (Unlicense OR MIT)
URL:            https://github.com/JBirkett831/safyre-voice
Source0:        %{name}-%{commit}.tar.gz
Source1:        %{name}-%{commit}-vendor.tar.xz

BuildRequires:  cargo-rpm-macros >= 26
BuildRequires:  desktop-file-utils

# Loaded at run time (libpipewire-0.3.so.0).
Requires:       pipewire-libs
Requires:       pipewire
# pactl: switches a Bluetooth headset to its microphone profile.
Requires:       pulseaudio-utils
# curl downloads the neural model; busctl asks rtkit for real-time priority.
Requires:       curl
Requires:       systemd
# winit/glutin load these at run time.
Requires:       libxkbcommon
Requires:       libwayland-client
Requires:       libwayland-egl
Requires:       libglvnd-egl
Requires:       hicolor-icon-theme
Provides:       bundled(crate(safyre-voice)) = %{version}

%description
Safyre Voice changes your voice live, feminine or masculine. It adds a
microphone called "Safyre Voice" that Discord, OBS, browsers and any other
app can pick. The Natural engine is pure signal processing (about 12 ms);
the optional neural voice (the LLVC model, downloaded on request; feminine
only) takes about 28 ms. Tune it to your voice in six seconds, pick a
preset, or adjust pitch, formants, intonation, breath and brightness.

%prep
%autosetup -n %{name}-%{commit} -a1
%cargo_prep -v vendor

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
install -Dpm 0755 target/rpm/safyre-voice %{buildroot}%{_bindir}/safyre-voice
install -Dpm 0644 data/safyre-voice.svg \
  %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/safyre-voice.svg
desktop-file-install --dir=%{buildroot}%{_datadir}/applications \
  data/safyre-voice.desktop

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/safyre-voice.desktop
# The signal-processing and model unit tests; the live engine needs PipeWire.
%cargo_test -- --lib

%files
%license LICENSE LICENSE.dependencies cargo-vendor.txt
%doc README.md docs/design.md docs/results.md
%{_bindir}/safyre-voice
%{_datadir}/applications/safyre-voice.desktop
%{_datadir}/icons/hicolor/scalable/apps/safyre-voice.svg

%changelog
* Sat Dec 12 2026 Safyre OS contributors - 0.2.0-0.1.20261212gita89b605
- Masculine mode: Feminine | Masculine choice, masculine presets (Natural,
  Deep, Soft, Subtle), Tune to my voice both ways; lowering past an octave.

* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-0.2.20261212gitbf047a1
- Listed in Saf Store (safyre-app tag, store summary).

* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-0.1.20261211gitbf047a1
- First package: Natural (DSP) and neural voices, tune-to-my-voice, presets,
  call fixes, and automatic headset-mic switching for Bluetooth headsets.
