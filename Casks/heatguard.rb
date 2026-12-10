# Homebrew cask TEMPLATE for HeatGuard (合蓋不睡).
#
# This file is not an official homebrew-cask entry. Official homebrew-cask does
# not accept unnotarized, ad-hoc signed apps, so the intended use is an own tap:
#   IaMuSC/homebrew-tap  ->  Casks/heatguard.rb
#
# `release.sh` writes dist/heatguard.rb with the real SHA-256 of the release ZIP
# in place of the placeholder below. Copy that generated file into the tap; do
# not edit the placeholder by hand.
#
# Replace OWNER in the URL and homepage with the GitHub account that hosts the
# HeatGuard release assets before publishing the tap.
cask "heatguard" do
  version "1.1.2"
  sha256 "REPLACE_WITH_SHA256_FROM_RELEASE_SH"

  url "https://github.com/OWNER/HeatGuard/releases/download/v#{version}/HeatGuard-#{version}.zip"
  name "HeatGuard"
  name "合蓋不睡"
  desc "Menu-bar app that keeps a Mac awake with the lid closed, with safety cutoffs"
  homepage "https://github.com/OWNER/HeatGuard"

  depends_on macos: ">= :ventura"

  app "HeatGuard.app"

  caveats <<~EOS
    HeatGuard is ad-hoc signed and not notarized. The first launch may be blocked
    by Gatekeeper. Right-click HeatGuard.app in Applications and choose Open, or
    see the README for the Privacy & Security steps.
  EOS
end
