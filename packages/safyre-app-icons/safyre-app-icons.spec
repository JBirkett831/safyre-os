Name:           safyre-app-icons
Version:        0.1.0
Release:        4%{?dist}
Summary:        Icons of the Safyre apps, for Saf Store

# SafNet, Safyre Code, Safyre Terminal and Safyre Voice icons come from those
# apps (MIT); the rest are Safyre art (CC BY-SA 4.0).
License:        MIT AND CC-BY-SA-4.0
URL:            https://github.com/JBirkett831/safyre-os
Source0:        %{name}-%{version}.tar.gz

BuildArch:      noarch

%description
One icon per Safyre app, named after its package, so Saf Store can show an
app's own icon before the app is installed.

%prep
%autosetup

%build
# Nothing to build: the SVGs are installed as they are.

%install
install -d %{buildroot}%{_datadir}/saf-store/icons
install -pm 0644 art/apps/*.svg %{buildroot}%{_datadir}/saf-store/icons/

%files
%license LICENSE LICENSE-art
%dir %{_datadir}/saf-store
%{_datadir}/saf-store/icons/

%changelog
* Sun Dec 13 2026 Safyre OS contributors - 0.1.0-4
- Safyre Code icon.

* Sun Dec 13 2026 Safyre OS contributors - 0.1.0-3
- Safyre Notes icon.

* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-2
- Round glass drops, like SafNet's, for Saf Store, Saf3D, Battery, Files,
  Image and Settings.

* Sat Dec 12 2026 Safyre OS contributors - 0.1.0-1
- First icons: Saf Store, Saf3D, SafNet, Safyre Battery, Files, Image,
  Settings, Terminal and Voice.
