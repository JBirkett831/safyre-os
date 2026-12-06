#!/usr/bin/env bats
# regreet: ReGreet built by Safyre from the upstream release.

setup() {
  load ../helpers/package
}

@test "regreet runs and takes config and style paths" {
  run regreet --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--config <PATH>"* ]]
  [[ "$output" == *"--style <PATH>"* ]]
}

@test "state and log folders belong to the greetd user" {
  [ "$(stat -c %U /var/lib/regreet)" = greetd ]
  [ "$(stat -c %U /var/log/regreet)" = greetd ]
}

@test "AccountsService is installed (ReGreet lists users through it)" {
  rpm -q accountsservice
}

@test "bundled library licenses are shipped" {
  [ -s /usr/share/licenses/regreet/LICENSE.dependencies ]
  [ -s /usr/share/licenses/regreet/cargo-vendor.txt ]
}

@test "no file owned by another package" {
  assert_only_owned_by regreet
}
