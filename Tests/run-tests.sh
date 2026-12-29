#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
mkdir -p build/tests
swiftc -O -swift-version 5 \
  -module-cache-path build/tests/ModuleCache \
  -o build/tests/HeatGuardTests \
  Sources/Localization.swift \
  Sources/LocalizationJaKo.swift \
  Sources/Settings.swift \
  Sources/PowerModels.swift \
  Sources/PowerBackend.swift \
  Sources/ProcessRunner.swift \
  Sources/DisplayAwake.swift \
  Sources/OwnershipStore.swift \
  Sources/ScriptEscaping.swift \
  Sources/SudoersInstaller.swift \
  Sources/Sampler.swift \
  Sources/TopCPU.swift \
  Sources/SafetyPolicy.swift \
  Sources/PowerController.swift \
  Sources/SponsorLink.swift \
  Sources/AutoTrigger.swift \
  Sources/MenuUpdatePolicy.swift \
  Sources/SafetyRulePolicy.swift \
  Sources/SampleGate.swift \
  Sources/TerminationPolicy.swift \
  Sources/UpdateChecker.swift \
  Sources/UpdateInstaller.swift \
  Sources/StatusIcon.swift \
  Sources/CapybaraModel.swift \
  Sources/Selftest.swift \
  Tests/TestMain.swift \
  -framework IOKit -framework LocalAuthentication
build/tests/HeatGuardTests