#!/bin/zsh
set -eu
cd "${0:A:h:h}"
(( $# <= 1 )) || { print -u2 'usage: scripts/build-local.sh [destination.app]'; exit 1 }
export SIGNING_IDENTITY="${SIGNING_IDENTITY:-StableBar Local Development}"
export STABLEBAR_LOCAL_BUILD=1
export STABLEBAR_DEV_BUILD=0
export STABLEBAR_RELEASE_BUILD=0
exec ./scripts/build.sh "${1:-dist/StableBar.app}"
