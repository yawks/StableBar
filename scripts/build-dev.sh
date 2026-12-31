#!/bin/zsh
set -eu
cd "${0:A:h:h}"
(( $# <= 1 )) || { print -u2 'usage: scripts/build-dev.sh [destination.app]'; exit 1 }
export SIGNING_IDENTITY="${SIGNING_IDENTITY:-StableBar Local Development}"
if [[ "$SIGNING_IDENTITY" == "-" ]]; then
    print -u2 'A Dev build needs a persistent code-signing certificate, not an ad-hoc signature.'
    exit 1
fi
export STABLEBAR_DEV_BUILD=1
export STABLEBAR_RELEASE_BUILD=0
exec ./scripts/build.sh "${1:-dist/StableBarDev.app}"
