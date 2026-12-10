# A do-nothing package for tests/identity: built as version 1 (base repo) and
# version 2 (fake Asahi bump repo) to prove that other updates still install.
Name:           safyre-test-dummy
Version:        %{dummy_version}
Release:        1
Summary:        Test package for the identity upgrade tests
License:        MIT
BuildArch:      noarch

%description
Test package for the Safyre identity upgrade tests. Installs nothing.

%files

%changelog
* Thu Dec 10 2026 Safyre OS contributors - 1-1
- Test package
