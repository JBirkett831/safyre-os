# ReGreet: built by Safyre from the official upstream release, because Fedora
# does not package it. Rust libraries are bundled (see fetch-sources.sh).

Name:           regreet
Version:        0.5.0
Release:        2%{?dist}
Summary:        Clean and customizable GTK4 greeter for greetd

# ReGreet itself is GPL-3.0-or-later. The rest comes from the bundled Rust
# libraries (from %%cargo_license_summary; per-library list in LICENSE.dependencies).
SourceLicense:  GPL-3.0-or-later
License:        GPL-3.0-or-later AND GPL-3.0-only AND Apache-2.0 AND ISC AND MIT AND MPL-2.0 AND Zlib AND Unicode-3.0 AND (0BSD OR MIT OR Apache-2.0) AND (Apache-2.0 OR MIT) AND (Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT) AND (BSD-2-Clause OR Apache-2.0 OR MIT) AND (MIT OR Apache-2.0) AND (MIT OR Apache-2.0 OR LGPL-2.1-or-later) AND (MIT OR Zlib OR Apache-2.0) AND (MPL-2.0 OR LGPL-2.1-or-later) AND (Unlicense OR MIT) AND (Zlib OR Apache-2.0 OR MIT)
URL:            https://github.com/rharish101/ReGreet
Source0:        %{url}/archive/refs/tags/%{version}.tar.gz#/%{name}-%{version}.tar.gz
Source1:        %{name}-%{version}-vendor.tar.xz
Source2:        regreet-tmpfiles.conf
# SELinux labels for the state and log folders (see the file for why).
Source3:        regreet.cil

BuildRequires:  cargo-rpm-macros >= 26
BuildRequires:  systemd-rpm-macros
BuildRequires:  pkgconfig(gtk4)
BuildRequires:  pkgconfig(glib-2.0)
BuildRequires:  pkgconfig(libseccomp)
BuildRequires:  pkgconfig(lcms2)
BuildRequires:  pkgconfig(fontconfig)

Requires:       greetd
Requires:       glycin-loaders
# ReGreet reads the list of users from AccountsService over the system D-Bus.
Requires:       accountsservice
Provides:       bundled(crate(regreet)) = %{version}
Requires(post): policycoreutils
Requires(postun): policycoreutils

%description
ReGreet is a clean and customizable greeter (login screen) for greetd,
written in GTK4. It is configured with a TOML file and styled with CSS.

%prep
%autosetup -n ReGreet-%{version} -a1
%cargo_prep -v vendor

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
install -Dpm 0755 target/rpm/regreet %{buildroot}%{_bindir}/regreet
install -Dpm 0644 %{SOURCE2} %{buildroot}%{_tmpfilesdir}/regreet.conf
install -Dpm 0644 %{SOURCE3} %{buildroot}%{_datadir}/selinux/packages/targeted/regreet.cil
install -d %{buildroot}%{_localstatedir}/lib/regreet %{buildroot}%{_localstatedir}/log/regreet

%post
# Install the label rules first, so the folders are created with them.
if [ -x %{_sbindir}/semodule ]; then
  %{_sbindir}/semodule -n -X 200 -i %{_datadir}/selinux/packages/targeted/regreet.cil || :
  if %{_sbindir}/selinuxenabled; then %{_sbindir}/load_policy || :; fi
fi
%tmpfiles_create %{_tmpfilesdir}/regreet.conf
%{_sbindir}/restorecon -R %{_localstatedir}/lib/regreet %{_localstatedir}/log/regreet || :

%postun
if [ "$1" -eq 0 ] && [ -x %{_sbindir}/semodule ]; then
  %{_sbindir}/semodule -n -X 200 -r regreet || :
  if %{_sbindir}/selinuxenabled; then %{_sbindir}/load_policy || :; fi
fi

%files
%license LICENSE LICENSES/ LICENSE.dependencies cargo-vendor.txt
%doc README.md regreet.sample.toml
%{_bindir}/regreet
%{_tmpfilesdir}/regreet.conf
%{_datadir}/selinux/packages/targeted/regreet.cil
%dir %attr(0755, greetd, greetd) %{_localstatedir}/lib/regreet
%dir %attr(0755, greetd, greetd) %{_localstatedir}/log/regreet

%changelog
* Sun Dec 06 2026 Safyre OS contributors - 0.5.0-2
- Label /var/lib/regreet and /var/log/regreet for the login screen domain, so
  ReGreet can save its last-used session and write its log under SELinux.

* Sun Dec 06 2026 Safyre OS contributors - 0.5.0-1
- First Safyre build of the upstream 0.5.0 release.
