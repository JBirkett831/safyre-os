Name:           safyre-branding
Version:        0.1.0
Release:        14%{?dist}
Summary:        Safyre OS wallpaper, logo and fastfetch branding

# Config files are MIT; the logo and wallpaper are CC BY-SA 4.0.
License:        MIT AND CC-BY-SA-4.0
URL:            https://github.com/JBirkett831/safyre-os
Source0:        %{name}-%{version}.tar.gz

BuildArch:      noarch
BuildRequires:  librsvg2-tools
Requires:       fastfetch

%description
Safyre's own art and branding: the near-white wallpaper, the water-drop logo,
and a fastfetch configuration that introduces the system as Safyre.
Everything is installed under /usr/share/safyre and nothing else is changed.

%prep
%autosetup

%build
# Render the wallpaper at 3840x2400 so it stays sharp on large screens.
rsvg-convert -w 3840 -h 2400 -o wallpaper.png art/wallpaper.svg

%install
install -Dpm 0644 wallpaper.png %{buildroot}%{_datadir}/safyre/wallpaper.png
install -Dpm 0644 art/logo.svg %{buildroot}%{_datadir}/safyre/logo.svg
install -Dpm 0644 config/fastfetch/config.jsonc %{buildroot}%{_datadir}/safyre/fastfetch/config.jsonc
install -Dpm 0644 config/fastfetch/logo.txt %{buildroot}%{_datadir}/safyre/fastfetch/logo.txt

%files
%license LICENSE LICENSE-art
%dir %{_datadir}/safyre
%{_datadir}/safyre/wallpaper.png
%{_datadir}/safyre/logo.svg
%{_datadir}/safyre/fastfetch/

%changelog
* Sun Dec 13 2026 Safyre OS contributors - 0.1.0-14
- Lockstep 0.1.0-14.

* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-13
- Lockstep 0.1.0-13.

* Fri Dec 11 2026 Safyre OS contributors - 0.1.0-12
- Lockstep 0.1.0-12.

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-11
- Rebuilt in step with safyre-desktop (Plasma removal groundwork).

* Wed Dec 09 2026 Safyre OS contributors - 0.1.0-10
- Rebuilt in step with safyre-greeter (meniscus login screen).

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
- First release: wallpaper, logo, fastfetch config.
