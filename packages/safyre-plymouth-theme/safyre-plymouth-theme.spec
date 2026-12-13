Name:           safyre-plymouth-theme
Version:        0.1.0
Release:        14%{?dist}
Summary:        Safyre boot splash: a water drop that ripples

# The theme script and descriptor are MIT; the images are CC BY-SA 4.0.
License:        MIT AND CC-BY-SA-4.0
URL:            https://github.com/JBirkett831/safyre-os
Source0:        %{name}-%{version}.tar.gz

BuildArch:      noarch
BuildRequires:  librsvg2-tools
Requires:       plymouth-plugin-script
# plymouth-set-default-theme, used by Safyre's install.sh to select this theme.
Requires:       plymouth-scripts

%global themedir %{_datadir}/plymouth/themes/safyre

%description
A black, white and grey boot splash for Safyre: one water drop on a white
page, with a ripple that spreads and fades while the system starts. The disk
password prompt shows a bead for each typed character.

Installing this package does not change the active boot splash. Safyre's
install.sh selects it with plymouth-set-default-theme.

%prep
%autosetup

%build
rsvg-convert -w 512 -o drop.png art/drop.svg
rsvg-convert -w 512 -h 512 -o ring.png art/ring.svg
rsvg-convert -w 64 -h 64 -o bead.png art/bead.svg

%install
install -Dpm 0644 config/plymouth/safyre/safyre.plymouth %{buildroot}%{themedir}/safyre.plymouth
install -Dpm 0644 config/plymouth/safyre/safyre.script %{buildroot}%{themedir}/safyre.script
install -pm 0644 drop.png ring.png bead.png %{buildroot}%{themedir}/

%files
%license LICENSE LICENSE-art
%{themedir}/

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
- First release: drop, ripple, password beads, messages.
