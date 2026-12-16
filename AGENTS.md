# Aside

## UI testing

For UI changes, test on Theo’s physical iPhone 18 Pro whenever it’s available. Theo has authorized building, installing, launching, and interacting with Aside on that phone for UI testing without asking again.

1. Run `xcrun devicectl list devices` to find the paired iPhone 18 Pro over Wi-Fi or USB. Use its current UDID with Xcode’s `platform=iOS,id=<UDID>` destination.
2. Use the **Aside (Sample Data)** scheme or launch a Debug build with `-demo` to keep testing separate from the personal journal. Stay within Aside and pause if a notification covers a control.
3. Exercise the changed flows and inspect the rendered screens on the phone, including spacing around the keyboard, navigation bars, and floating controls where relevant.

If the phone is unavailable or locked, continue on a simulator and mention which checks still need a physical device. See [CLAUDE.md](CLAUDE.md) for project and simulator instructions.
