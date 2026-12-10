# safnet-search: SearXNG run locally for SafNet's search page, one per user,
# on a Unix socket started by a systemd user socket unit. SearXNG is used at a
# pinned commit; Python libraries come from Fedora, apart from the bundled
# wheels Fedora doesn't have (see fetch-sources.sh).
%global commit 41017942909eb759cf3f0ed820d7b8001582ef0a
%global shortcommit %(c=%{commit}; echo ${c:0:7})
%global curl_cffi_version 0.17.0
%global appdir %{_prefix}/lib/safnet-search

# The bundled wheel holds a prebuilt library; there is nothing to debug here.
%global debug_package %{nil}

Name:           safnet-search
Version:        2026.12.6
Release:        2.git%{shortcommit}%{?dist}
Summary:        Local search service for SafNet (SearXNG)

# SearXNG is AGPL-3.0-or-later. curl_cffi is MIT; its library bundles
# curl-impersonate: curl (curl), BoringSSL (Apache-2.0 AND ISC AND OpenSSL),
# nghttp2 and brotli (MIT), zstd (BSD-3-Clause OR GPL-2.0-only), zlib (Zlib).
SourceLicense:  AGPL-3.0-or-later AND MIT
License:        AGPL-3.0-or-later AND MIT AND curl AND Apache-2.0 AND ISC AND OpenSSL AND (BSD-3-Clause OR GPL-2.0-only) AND Zlib
URL:            https://github.com/searxng/searxng
Source0:        searxng-%{commit}.tar.gz
Source1:        curl_cffi-%{curl_cffi_version}-cp315-abi3.abi3t-manylinux2014_aarch64.manylinux_2_17_aarch64.whl
Source2:        curl_cffi-%{curl_cffi_version}-cp315-abi3.abi3t-manylinux2014_x86_64.manylinux_2_17_x86_64.whl
Source3:        settings.yml
Source4:        safnet-search
Source5:        safnet-search.socket
Source6:        safnet-search.service
Source7:        80-safnet-search.preset
Source8:        safnet_search.py
Source9:        safnet-search-check

# The bundled wheels exist for these only.
ExclusiveArch:  aarch64 x86_64

BuildRequires:  python3-devel
# For %%check (importing the bundled wheel).
BuildRequires:  python3dist(certifi)
BuildRequires:  python3dist(cffi)
BuildRequires:  systemd-rpm-macros
BuildRequires:  unzip

Requires:       curl
Requires:       python3-gunicorn
Requires:       python3dist(babel)
Requires:       python3dist(certifi)
Requires:       python3dist(cffi)
Requires:       python3dist(flask)
Requires:       python3dist(flask-babel)
Requires:       python3dist(jinja2)
Requires:       python3dist(lxml)
Requires:       python3dist(markdown-it-py)
Requires:       python3dist(msgspec)
Requires:       python3dist(pygments)
Requires:       python3dist(python-dateutil)
Requires:       python3dist(pyyaml)
Requires:       python3dist(typer)
Requires:       python3dist(typing-extensions)
Requires:       python3dist(valkey)
Requires:       python3dist(whitenoise)
Provides:       bundled(python3dist(curl-cffi)) = %{curl_cffi_version}
Provides:       bundled(curl-impersonate)

%description
The search service behind SafNet's search page: SearXNG, run for each user
on a private Unix socket and started only when SafNet first searches. It asks
several search engines at once, without accounts or keys, and answers in JSON.
It keeps no log of searches.

%prep
%autosetup -n searxng-%{commit}
%ifarch aarch64
unzip -q %{SOURCE1} -d vendor
%else
unzip -q %{SOURCE2} -d vendor
%endif
# The version normally comes from git; there is no git checkout here.
cat >searx/version_frozen.py <<EOF
VERSION_STRING = "%{version}+%{shortcommit}"
VERSION_TAG = "%{version}+%{shortcommit}"
DOCKER_TAG = "%{version}-%{shortcommit}"
GIT_URL = "%{url}"
GIT_BRANCH = "master"
EOF

%build
# Nothing to build: SearXNG is plain Python, the wheel is prebuilt.

%install
mkdir -p %{buildroot}%{appdir}
cp -r searx vendor %{buildroot}%{appdir}/
install -pm 0644 %{SOURCE8} %{buildroot}%{appdir}/
find %{buildroot}%{appdir} -type f -name '*.py' -exec chmod 0644 {} +
%py_byte_compile %{python3} %{buildroot}%{appdir}
install -Dpm 0755 %{SOURCE4} %{buildroot}%{_libexecdir}/safnet-search/run
install -Dpm 0755 %{SOURCE9} %{buildroot}%{_bindir}/safnet-search-check
install -Dpm 0644 %{SOURCE3} %{buildroot}%{_datadir}/safnet-search/settings.yml
install -Dpm 0644 %{SOURCE5} %{buildroot}%{_userunitdir}/safnet-search.socket
install -Dpm 0644 %{SOURCE6} %{buildroot}%{_userunitdir}/safnet-search.service
install -Dpm 0644 %{SOURCE7} %{buildroot}%{_userpresetdir}/80-safnet-search.preset
cp -p vendor/curl_cffi-%{curl_cffi_version}.dist-info/licenses/LICENSE LICENSE.curl_cffi

%check
PYTHONPATH=vendor %{python3} -c 'import curl_cffi'

%post
%systemd_user_post safnet-search.socket

%preun
%systemd_user_preun safnet-search.socket

%files
%license LICENSE LICENSE.curl_cffi
%doc README.rst
%{appdir}
%{_bindir}/safnet-search-check
%{_libexecdir}/safnet-search
%{_datadir}/safnet-search
%{_userunitdir}/safnet-search.socket
%{_userunitdir}/safnet-search.service
%{_userpresetdir}/80-safnet-search.preset

%changelog
* Thu Dec 10 2026 Safyre OS contributors - 2026.12.6-2.git4101794
- Place searches (OpenStreetMap, Photon) for SafNet Maps.

* Tue Dec 08 2026 Safyre OS contributors - 2026.12.6-1.git4101794
- First release: SearXNG 41017942 on a user socket, for SafNet search.
