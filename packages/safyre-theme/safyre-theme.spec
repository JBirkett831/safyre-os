Name:           safyre-theme
Version:        0.1.0
Release:        14%{?dist}
Summary:        Monochrome GTK, Qt, cursor and font settings for the Safyre session

License:        MIT
URL:            https://github.com/JBirkett831/safyre-os
Source0:        %{name}-%{version}.tar.gz

BuildArch:      noarch
Requires:       dconf
# Qt's GTK 3 platform theme plugin (libqgtk3.so) ships in qt6-qtbase-gui.
Requires:       qt6-qtbase-gui
Requires:       adwaita-icon-theme
Requires:       adwaita-cursor-theme
Requires:       ibm-plex-serif-fonts
Requires:       ibm-plex-mono-fonts
Requires(post): dconf
Requires(postun): dconf

%description
Black, white and grey theme settings for the Safyre session: Adwaita in its
light style with a slate accent, Adwaita icons and cursor, IBM Plex Serif for
content and IBM Plex Mono for system text.

The settings apply only inside the Safyre session (through the environment
file the session reads). Nothing is written to users' home folders, and other
sessions such as Plasma keep their own look.

%prep
%autosetup

%build
# Nothing to build: configuration files only.

%install
install -Dpm 0644 config/theme/session.env %{buildroot}%{_datadir}/safyre/session.env
install -Dpm 0644 config/theme/xdg/gtk-3.0/settings.ini %{buildroot}%{_datadir}/safyre/xdg/gtk-3.0/settings.ini
install -Dpm 0644 config/theme/xdg/gtk-4.0/settings.ini %{buildroot}%{_datadir}/safyre/xdg/gtk-4.0/settings.ini
install -Dpm 0644 config/theme/dconf/profile-safyre %{buildroot}%{_sysconfdir}/dconf/profile/safyre
install -Dpm 0644 config/theme/dconf/00-safyre %{buildroot}%{_sysconfdir}/dconf/db/safyre.d/00-safyre
# The compiled database is made by "dconf update" in %%post; listed as %%ghost
# so it is removed together with the package.
touch %{buildroot}%{_sysconfdir}/dconf/db/safyre

%post
dconf update || :

%postun
dconf update || :

%files
%license LICENSE
%dir %{_datadir}/safyre
%{_datadir}/safyre/session.env
%{_datadir}/safyre/xdg/
%config(noreplace) %{_sysconfdir}/dconf/profile/safyre
%dir %{_sysconfdir}/dconf/db/safyre.d
%config(noreplace) %{_sysconfdir}/dconf/db/safyre.d/00-safyre
%ghost %{_sysconfdir}/dconf/db/safyre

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
- First release: session-scoped GTK, Qt, dconf, cursor and font settings.
