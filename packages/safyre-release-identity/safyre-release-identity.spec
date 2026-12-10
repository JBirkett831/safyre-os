# safyre-release-identity: makes the system call itself "Safyre OS" in
# /usr/lib/os-release. The os-release is made from Asahi's own by
# fetch-sources.sh; the version of Asahi's package is read from upstream-vr.
%{lua:
local f = io.open(rpm.expand("%{_sourcedir}") .. "/upstream-vr")
local vr = f and f:read("*l")
if f then f:close() end
if (not vr or vr == "") and os.getenv("SAFYRE_SPEC_LINT") then
  vr = "0-0"  -- `make lint` reads the spec without fetched sources
end
if not vr or vr == "" then
  error("upstream-vr missing or empty in %{_sourcedir}; run fetch-sources.sh")
end
rpm.define("upstream_vr " .. vr)
local v, r = vr:match("^([^-]+)-(.+)$")
if not v then error("upstream-vr is not VERSION-RELEASE: " .. vr) end
rpm.define("upstream_v " .. v)
rpm.define("upstream_r " .. r)
}
%global safyre_rev 1

Name:           safyre-release-identity
Version:        %{upstream_v}
Release:        %{upstream_r}.s%{safyre_rev}
Summary:        Names the system Safyre OS
License:        MIT
URL:            https://github.com/JBirkett831/safyre-os
Source0:        os-release
Source1:        safyre-logo-icon.svg
Source2:        upstream-vr
Source3:        LICENSE
Source4:        safyre-boot-name
BuildArch:      noarch

Provides:       fedora-asahi-remix-release-identity = %{upstream_vr}
Provides:       fedora-release-release-identity = 1:%{upstream_vr}
Obsoletes:      fedora-asahi-remix-release-identity-basic

%description
Makes the system call itself Safyre OS in /usr/lib/os-release. It replaces
Asahi's plain identity package and provides the same identity, so the rest
of the system keeps working.

%prep
cp -p %{SOURCE3} LICENSE

%build

%install
install -Dpm 0644 %{SOURCE0} %{buildroot}%{_prefix}/lib/os-release
install -Dpm 0644 %{SOURCE1} %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/safyre-logo-icon.svg
install -Dpm 0755 %{SOURCE4} %{buildroot}%{_libexecdir}/safyre-boot-name

%posttrans
%{_libexecdir}/safyre-boot-name set || :

%preun
if [ $1 -eq 0 ]; then
  %{_libexecdir}/safyre-boot-name restore || :
fi

%files
%license LICENSE
%{_prefix}/lib/os-release
%{_libexecdir}/safyre-boot-name
%{_datadir}/icons/hicolor/scalable/apps/safyre-logo-icon.svg

%changelog
* Thu Dec 10 2026 Safyre OS contributors - 45-0.17.s1
- Initial package
