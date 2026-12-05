#!/bin/bash
# ********************************************************************************
# Copyright (c) 2026 Contributors to the Eclipse Foundation
#
# See the NOTICE file(s) with this work for additional
# information regarding copyright ownership.
#
# This program and the accompanying materials are made
# available under the terms of the Apache Software License 2.0
# which is available at https://www.apache.org/licenses/LICENSE-2.0.
#
# SPDX-License-Identifier: Apache-2.0
# ********************************************************************************
# Production functions are loaded dynamically and consume BUILD_CONFIG by index.
# shellcheck disable=SC1091,SC2034,SC2153

set -euo pipefail

repoDir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
buildScript="${BUILD_SCRIPT:-${repoDir}/sbin/build.sh}"
workDir=$(mktemp -d)
trap 'rm -rf "$workDir"' EXIT

# Load the production functions without starting a JDK build.
# shellcheck source=sbin/common/config_init.sh
source "${repoDir}/sbin/common/config_init.sh"
# shellcheck source=sbin/common/constants.sh
source "${repoDir}/sbin/common/constants.sh"
for functionName in addConfigureArg addConfigureArgIfValueIsNotEmpty getDragonwellVersionOPT getOpenJdkVersion configureVersionStringParameter getJdkArchivePath; do
  functionBody=$(sed -n "/^${functionName}() {/,/^}/p" "$buildScript")
  [ -n "$functionBody" ] || { echo "Missing function: $functionName"; exit 1; }
  eval "$functionBody"
done

# These tests exercise JDK 11, which does not use the JDK 21 LTS suffix.
isFromJdk21LTS() { return 1; }

assertEquals() {
  if [ "$1" != "$2" ]; then
    printf 'FAIL: %s\nExpected: %s\nActual: %s\n' "$3" "$1" "$2" >&2
    exit 1
  fi
}

assertContains() {
  if [[ "$1" != *"$2"* ]]; then
    printf 'FAIL: missing %s in %s\n' "$2" "$1" >&2
    exit 1
  fi
}

configureFixture() {
  local sourceVersion="$1"
  local branch="$2"
  local release="${3:-true}"
  local buildNumber="${4:-}"
  local userArgs="${5:-}"
  local paramIndex
  for paramIndex in "${!CONFIG_PARAMS[@]}"; do
    BUILD_CONFIG[paramIndex]=""
  done
  BUILD_CONFIG[WORKSPACE_DIR]="$workDir"
  BUILD_CONFIG[WORKING_DIR]=.
  BUILD_CONFIG[OPENJDK_SOURCE_DIR]=.
  BUILD_CONFIG[BUILD_VARIANT]=dragonwell
  BUILD_CONFIG[OPENJDK_CORE_VERSION]=jdk11
  BUILD_CONFIG[OPENJDK_FEATURE_NUMBER]=11
  BUILD_CONFIG[BRANCH]="$branch"
  BUILD_CONFIG[RELEASE]="$release"
  BUILD_CONFIG[OPENJDK_BUILD_NUMBER]="$buildNumber"
  BUILD_CONFIG[USER_SUPPLIED_CONFIGURE_ARGS]="$userArgs"
  BUILD_CONFIG[BUILD_REPRODUCIBLE_DATE]='2026-12-01T08:39:00Z'
  printf '%s\n' "$sourceVersion" > "$workDir/version.txt"
  CONFIGURE_ARGS=""
  configureVersionStringParameter > /dev/null
}

configureFixture '11.0.33.1.29+1-GA' dragonwell_standard-11.0.33.1.29+1
assertEquals 'jdk-11.0.33.1.29+1' "$(getOpenJdkVersion)" 'Standard version'
assertEquals 'dragonwell-11.0.33.1.29+1-GA' "$(getJdkArchivePath)" 'Standard archive directory'
assertContains "$CONFIGURE_ARGS" ' --with-version-patch=1 '
assertContains "$CONFIGURE_ARGS" ' --with-version-extra1=29 '
assertContains "$CONFIGURE_ARGS" ' --with-version-build=1 '
assertContains "$CONFIGURE_ARGS" ' --without-version-pre '
assertContains "$CONFIGURE_ARGS" ' --without-version-opt '
assertContains "$CONFIGURE_ARGS" '"(Alibaba Dragonwell Standard Edition)"-11.0.33.1.29+1-GA'

configureFixture '11.0.33.1.30+1-GA' dragonwell_extended-11.0.33.1.30+1
assertEquals 'jdk-11.0.33.1.30+1' "$(getOpenJdkVersion)" 'Extended version'
assertContains "$CONFIGURE_ARGS" ' --with-version-extra1=30 '
assertContains "$CONFIGURE_ARGS" '"(Alibaba Dragonwell Extended Edition)"-11.0.33.1.30+1-GA'

configureFixture '11.0.29.25.9-GA' dragonwell_standard-11.0.29.25
assertEquals 'jdk-11.0.29.25+9' "$(getOpenJdkVersion)" 'Legacy version'
assertEquals 'dragonwell-11.0.29.25+9-GA' "$(getJdkArchivePath)" 'Legacy archive directory'
assertContains "$CONFIGURE_ARGS" ' --with-version-patch=25 '
assertContains "$CONFIGURE_ARGS" ' --with-version-build=9 '
if [[ "$CONFIGURE_ARGS" == *--with-version-extra1=* ]]; then
  echo 'FAIL: legacy versions must not set version-extra1' >&2
  exit 1
fi

configureFixture '11.0.33.1.29+1-GA' dragonwell_standard false
assertContains "$CONFIGURE_ARGS" ' --with-version-extra1=29 '
assertContains "$CONFIGURE_ARGS" ' --with-version-build=1 '
assertContains "$CONFIGURE_ARGS" ' --with-version-pre=beta '
assertContains "$CONFIGURE_ARGS" ' --with-version-opt=202612010839 '
assertContains "$CONFIGURE_ARGS" '11.0.33.1.29+1-202612010839-GA'

configureFixture '11.0.33.1.29+1-GA' dragonwell_standard true 2
assertContains "$CONFIGURE_ARGS" ' --with-version-extra1=29 '
assertContains "$CONFIGURE_ARGS" ' --with-version-build=2 '
assertContains "$CONFIGURE_ARGS" '11.0.33.1.29+2-GA'

configureFixture '11.0.33.1.29+1-GA' dragonwell_standard true '' '--with-version-extra1=31 --with-version-build=3'
if [[ "$CONFIGURE_ARGS" == *--with-version-extra1=* || "$CONFIGURE_ARGS" == *--with-version-build=* ]]; then
  echo 'FAIL: generated configure arguments must respect user overrides' >&2
  exit 1
fi

echo 'PASS: Dragonwell 11 versions, configure arguments and archive directories'
