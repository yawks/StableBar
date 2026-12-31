# Dock badges

Shows each running app's icon and Dock badge side by side. Set **App names** to a comma-separated
list, such as `Mail,Slack,Messages,Microsoft Teams`. Click the widget for the total and app list,
then click a popup row to open that app.

Requires StableBar `0.10.0-beta.20261102092627.570` or later and `jq`.
No tokens, network requests or macOS permissions are needed.

Nonnumeric badges such as Slack's dot appear alongside the icons and in the popup, but do not count toward
the total. Apps without a badge show `0`; apps that are not running are omitted.
Counts depend on each app's Dock badge settings and update every ten seconds.

## Settings

Open **Settings → Store → Dock badges → Settings**:

- **Hide apps without badges in the bar** (**No** by default): choose **Yes** to hide icons with an absent or numeric zero
  badge. Nonnumeric badges, such as Slack's dot, stay visible.
- **Show badge counts in the bar** (**Yes** by default): choose **No** to keep only app icons.
- **Click on an app icon**: **Show badge counts** opens the popup (default);
  **Activate app** brings the clicked app forward. This choice applies to every icon in the bar.

The popup always keeps the complete watched running app list, badges and numeric total.
Its rows always activate their app, independently of the bar's click setting.

This is a local extension of the installed Dock badges 1.1.2 package.
Install it with `--install-package examples/packages/dock-badges`, then enable version
`1.2.0-local.1`. Run `bash examples/packages/dock-badges/tests/badges.sh` to test without
starting StableBar.
