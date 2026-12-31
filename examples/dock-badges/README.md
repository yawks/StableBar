# Dock badges

Shows watched running apps with their Dock badges. Requires `jq`.

For settings in StableBar's interface, use the installable
[Dock badges package](../packages/dock-badges/README.md), which also offers a choice
between opening the popup and activating the clicked app.

In `config.json`, the widget's `environment` controls the bar:

- `APPS`: comma-separated app names.
- `HIDE_ZERO_BADGES`: set to `"true"` to hide apps with no badge or a numeric zero badge.
  Nonnumeric badges, such as Slack's dot, stay visible. Defaults to `"false"`.
- `SHOW_COUNTS`: set to `"false"` to show only app icons. Defaults to `"true"`.

The options are independent. The popup keeps every watched running app and its badge,
and the total counts numeric badges only. Apps that are not running are omitted.

Run the script tests without starting StableBar:

```sh
bash examples/dock-badges/tests/badges.sh
```
