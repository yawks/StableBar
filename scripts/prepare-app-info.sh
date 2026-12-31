#!/bin/zsh
set -eu
cd "${0:A:h:h}"
(( $# == 1 )) || { print -u2 'usage: scripts/prepare-app-info.sh <destination Info.plist>'; exit 1 }
if [[ "${STABLEBAR_DEV_BUILD:-0}" == 1 && "${STABLEBAR_RELEASE_BUILD:-0}" == 1 ]]; then
    print -u2 'A Dev build cannot be a release build.'
    exit 1
fi
plist=$1
cp Resources/Info.plist "$plist"
if [[ "${STABLEBAR_DEV_BUILD:-0}" == 1 ]]; then
    /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier org.stablebar.app.dev' \
        -c 'Set :CFBundleName StableBar Dev' \
        -c 'Add :CFBundleDisplayName string StableBar Dev' "$plist"
fi
# Only Developer ID-signed releases keep the update feed: with the EdDSA key, Sparkle would also install
# a release over an ad-hoc or local build.
if [[ "${STABLEBAR_RELEASE_BUILD:-0}" != 1 || -z "${SIGNING_IDENTITY:-}" ]]; then
    /usr/libexec/PlistBuddy -c 'Delete :SUFeedURL' "$plist"
fi
# Release jobs stamp the source plist before packaging. Local builds need their own identity:
# even a beta tag's source plist still contains the last stable version.
if [[ "${STABLEBAR_RELEASE_BUILD:-0}" == 1 ]]; then
    exit 0
fi
version=0.0.0-dev
if revision=$(git describe --tags --match 'v[0-9]*' --long --always 2>/dev/null); then
    if [[ $revision == v* ]]; then
        version=${revision#v}
    else
        version="0.0.0-dev.$revision"
    fi
    if [[ -n "$(git status --porcelain --untracked-files=normal)" ]]; then
        version+="-dirty"
    fi
fi
# Keep the release version for package minimumVersion comparisons; About uses the source identity.
/usr/libexec/PlistBuddy -c 'Add :StableBarDevelopmentBuild bool true' \
    -c "Add :StableBarSourceRevision string $version" "$plist"
