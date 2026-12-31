#!/bin/bash
set -euo pipefail

package=$(cd "$(dirname "$0")/.." && pwd)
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
unset HIDE_ZERO_BADGES SHOW_COUNTS CLICK_ACTION

baseline=$(bash "$package/scripts/badges.sh")
jq -e '
  .fields.total == "12" and
  (.lists.apps | length) == 5 and
  .lists.barApps == .lists.apps and
  .lists.apps[3].badge == "0" and
  .lists.apps[4].badge == "•"
' <<< "$baseline" > /dev/null

for hide in false true No Yes; do
  for show in false true No Yes; do
    for action in "Show badge counts" "Activate app"; do
      result=$(HIDE_ZERO_BADGES=$hide SHOW_COUNTS=$show CLICK_ACTION="$action" bash "$package/scripts/badges.sh")
      jq -e --argjson baseline "$baseline" --arg hide "$hide" --arg show "$show" --arg action "$action" '
        .fields == $baseline.fields and
        .lists.apps == $baseline.lists.apps and
        ([.lists.barApps[].app] == (if $hide == "true" or $hide == "Yes" then ["Unread", "Dot"]
          else ["Unread", "Zero", "PaddedZero", "Empty", "Dot"] end)) and
        (if $show == "false" or $show == "No" then all(.lists.barApps[]; .badge == "")
          else .lists.barApps[0].badge == "12" and .lists.barApps[-1].badge == "•" end) and
        (if $action == "Activate app" then all(.lists.barApps[]; .openBundle == .bundle)
          else all(.lists.barApps[]; has("openBundle") | not) end)
      ' <<< "$result" > /dev/null
    done
  done
done

APPS="Zero,Empty,Stopped" HIDE_ZERO_BADGES=true bash "$package/scripts/badges.sh" |
  jq -e '.lists.barApps == [] and (.lists.apps | length) == 2 and .fields.total == "0"' > /dev/null
APPS="Stopped" bash "$package/scripts/badges.sh" |
  jq -e '.lists.apps == [] and .lists.barApps == [] and .fields.hint == "No watched apps are running."' > /dev/null
jq -e 'all(.states[].outputs["dock-badges"]; .lists.barApps == .lists.apps)' "$package/sample.json" > /dev/null
jq -e '
  .widgets[0].layout.source == "barApps" and
  .widgets[0].layout.row.openField == "openBundle" and
  .widgets[0].popup.layout.children[-1].source == "apps" and
  .widgets[0].popup.layout.children[-1].row.openField == "bundle"
' "$package/config.json" > /dev/null
echo "Dock badges: defaults, 32 setting combinations, popup, empty bar and stopped apps passed."
