#!/bin/bash
# Selects the Xcode for a CI job: $XCODE_APP if set, otherwise the newest stable
# /Applications/Xcode_<version>.app of the runner image. Fails if its version is older than
# $MIN_XCODE_VERSION (default 26.4, the macOS SDK the code needs).
set -euo pipefail
MIN_XCODE_VERSION=${MIN_XCODE_VERSION:-26.4}

app=${XCODE_APP:-}
if [[ -z "$app" ]]; then
  app=$(
    for candidate in /Applications/Xcode_[0-9]*.app; do
      [[ -d "$candidate" ]] || continue
      version=${candidate#/Applications/Xcode_}
      version=${version%.app}
      # Stable versions only: skip betas and release candidates (Xcode_26.5_beta_2.app, …).
      [[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]] || continue
      echo "$version $candidate"
    done | sort -V | tail -n 1 | cut -d' ' -f2-
  )
fi

if [[ -z "$app" || ! -d "$app" ]]; then
  echo "::warning::No /Applications/Xcode_<version>.app found; keeping the runner's default Xcode"
else
  sudo xcode-select --switch "$app/Contents/Developer"
fi

xcodebuild -version
version=$(xcodebuild -version | awk 'NR == 1 { print $2 }')
lowest=$(printf '%s\n%s\n' "$MIN_XCODE_VERSION" "$version" | sort -V | head -n 1)
if [[ "$lowest" != "$MIN_XCODE_VERSION" ]]; then
  echo "::error::Xcode $version is older than the required $MIN_XCODE_VERSION (macOS 26.4 SDK). Set the repository variable XCODE_APP or use a newer runner image."
  exit 1
fi
swift --version
