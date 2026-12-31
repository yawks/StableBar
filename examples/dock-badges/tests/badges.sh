#!/bin/bash
set -euo pipefail

example=$(cd "$(dirname "$0")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/lsappinfo" <<'MOCK'
#!/bin/bash
app=${!#}
[[ $app != Stopped ]] || exit 0
printf '"CFBundleIdentifier"="test.%s"\n"LSBundlePath"="/Applications/%s.app"\n' "$app" "$app"
case $app in
  Unread) printf '"StatusLabel"={ "label"="12" }\n' ;;
  Zero) printf '"StatusLabel"={ "label"="0" }\n' ;;
  PaddedZero) printf '"StatusLabel"={ "label"="00" }\n' ;;
  Dot) printf '"StatusLabel"={ "label"="•" }\n' ;;
esac
MOCK
chmod +x "$scratch/lsappinfo"
export PATH="$scratch:$PATH"
export APPS="Unread,Zero,PaddedZero,Empty,Dot,Stopped"
unset HIDE_ZERO_BADGES SHOW_COUNTS

baseline=$(bash "$example/badges.sh")
jq -e '
  .fields.total == "12" and
  (.lists.apps | length) == 5 and
  .lists.barApps == .lists.apps and
  .lists.apps[3].badge == "0" and
  .lists.apps[4].badge == "•"
' <<< "$baseline" > /dev/null

for hide in false true; do
  for show in false true; do
    result=$(HIDE_ZERO_BADGES=$hide SHOW_COUNTS=$show bash "$example/badges.sh")
    jq -e --argjson baseline "$baseline" --arg hide "$hide" --arg show "$show" '
      .fields == $baseline.fields and
      .lists.apps == $baseline.lists.apps and
      ([.lists.barApps[].app] == (if $hide == "true" then ["Unread", "Dot"]
        else ["Unread", "Zero", "PaddedZero", "Empty", "Dot"] end)) and
      (if $show == "false" then all(.lists.barApps[]; .badge == "")
        else .lists.barApps[0].badge == "12" and .lists.barApps[-1].badge == "•" end)
    ' <<< "$result" > /dev/null
  done
done

APPS="Zero,Empty,Stopped" HIDE_ZERO_BADGES=true bash "$example/badges.sh" |
  jq -e '.lists.barApps == [] and (.lists.apps | length) == 2 and .fields.total == "0"' > /dev/null
APPS="Stopped" bash "$example/badges.sh" |
  jq -e '.lists.apps == [] and .lists.barApps == [] and .fields.hint == "No watched apps are running."' > /dev/null
echo "Dock badges: defaults, four setting combinations, empty bar and stopped apps passed."
