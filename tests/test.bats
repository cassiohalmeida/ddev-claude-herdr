#!/usr/bin/env bats

# For local tests, install bats-core, bats-assert, bats-file, bats-support
# and run this in the add-on root directory:
#   bats ./tests/test.bats
# To exclude release tests:
#   bats ./tests/test.bats --filter-tags '!release'

setup() {
  set -eu -o pipefail

  export GITHUB_REPO=cassiohalmeida/ddev-claude-herdr

  TEST_BREW_PREFIX="$(brew --prefix 2>/dev/null || true)"
  export BATS_LIB_PATH="${BATS_LIB_PATH}:${TEST_BREW_PREFIX}/lib:/usr/lib/bats"
  bats_load_library bats-assert
  bats_load_library bats-file
  bats_load_library bats-support

  export DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." >/dev/null 2>&1 && pwd)"
  export PROJNAME="test-$(basename "${GITHUB_REPO}")"
  mkdir -p "${HOME}/tmp"
  export TESTDIR="$(mktemp -d "${HOME}/tmp/${PROJNAME}.XXXXXX")"
  export DDEV_NONINTERACTIVE=true
  export DDEV_NO_INSTRUMENTATION=true
  export CI=true
  ddev delete -Oy "${PROJNAME}" >/dev/null 2>&1 || true
  cd "${TESTDIR}"
  run ddev config --project-name="${PROJNAME}" --project-tld=ddev.site
  assert_success
  run ddev start -y
  assert_success
}

health_checks() {
  run ddev help claude
  assert_success
  assert_output --partial "tracked by Herdr when available"

  # Outside Herdr the command must behave exactly like ddev-claude-code's.
  run env -u HERDR_ENV -u HERDR_PANE_ID ddev claude --version
  assert_success
  assert_output --partial "Claude Code"

  # CI has no Herdr, so a stub records the calls a real Herdr would receive.
  # Its process-info never shows `ddev claude`, so the watcher gives up after
  # its startup grace period and must still release the pane.
  local stub="${TESTDIR}/stub-bin"
  mkdir -p "${stub}"
  printf '#!/bin/sh\necho "$*" >> "%s/herdr.log"\n' "${TESTDIR}" > "${stub}/herdr"
  chmod +x "${stub}/herdr"

  HERDR_ENV=1 HERDR_PANE_ID=w1:p1 PATH="${stub}:${PATH}" run ddev claude --version
  assert_success
  assert_output --partial "Claude Code"
  assert_file_contains "${TESTDIR}/herdr.log" "pane report-agent w1:p1 --source ddev-claude-herdr --agent claude --state unknown"

  sleep 15
  assert_file_contains "${TESTDIR}/herdr.log" "pane release-agent w1:p1 --source ddev-claude-herdr --agent claude"
}

teardown() {
  set -eu -o pipefail
  ddev delete -Oy "${PROJNAME}" >/dev/null 2>&1
  # Persist TESTDIR if running inside GitHub Actions. Useful for uploading test result artifacts
  # See example at https://github.com/ddev/github-action-add-on-test#preserving-artifacts
  if [ -n "${GITHUB_ENV:-}" ]; then
    [ -e "${GITHUB_ENV:-}" ] && echo "TESTDIR=${HOME}/tmp/${PROJNAME}" >> "${GITHUB_ENV}"
  else
    [ "${TESTDIR}" != "" ] && rm -rf "${TESTDIR}"
  fi
}

@test "install from directory" {
  set -eu -o pipefail
  echo "# ddev add-on get ${DIR} with project ${PROJNAME} in $(pwd)" >&3
  run ddev add-on get "${DIR}"
  assert_success
  run ddev restart -y
  assert_success
  health_checks
}

# bats test_tags=release
@test "install from release" {
  set -eu -o pipefail
  echo "# ddev add-on get ${GITHUB_REPO} with project ${PROJNAME} in $(pwd)" >&3
  run ddev add-on get "${GITHUB_REPO}"
  assert_success
  run ddev restart -y
  assert_success
  health_checks
}
