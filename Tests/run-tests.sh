#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
mkdir -p build/tests
swiftc -O -swift-version 5 \
  -o build/tests/HeatGuardTests \
  Sources/Settings.swift \
  Sources/SafetyLogic.swift \
  Sources/PowerControl.swift \
  Sources/SelfTests.swift \
  Tests/TestMain.swift
build/tests/HeatGuardTests
