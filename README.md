# keylight-auto

Turns an Elgato Key Light Air on when the desk webcam (Logitech C920) starts being used, and off again when it stops. Works for any call app (Meet, Zoom, Slack, FaceTime) because it watches the camera, not the app.

- Only the cameras named in `KEYLIGHT_CAMERAS` count, so a call on the MacBook's built-in camera elsewhere in the house leaves the light alone.
- If the light isn't reachable (not on the home network), it does nothing.
- When the camera stops, the light goes off, even if you turned it on by hand. Outside calls, manual control works as usual.

## Install

```bash
./install.sh
```

It builds the binary into `~/Library/Application Support/KeylightAuto/`, fills in `local.keylight-auto.plist` (a template) for the current user, and loads it as a LaunchAgent. The light address and cameras default to `10.7.7.33` and `C920`; override them at install time:

```bash
KEYLIGHT_HOST=10.0.0.50 KEYLIGHT_CAMERAS="C920,Brio" ./install.sh
```

Give the light a fixed IP (a DHCP reservation in your router) and use that: its `.local` hostname is unreliable. To find the light, run `dns-sd -B _elg._tcp`, then `dns-sd -L "<name>" _elg._tcp`.

Re-run `./install.sh` after editing the source or the plist template; it rebuilds and reloads.

## Use

```bash
~/Library/Application\ Support/KeylightAuto/keylight-auto --status
```

Log: `~/Library/Logs/keylight-auto.log`

## Uninstall

```bash
launchctl bootout gui/$(id -u)/local.keylight-auto && rm ~/Library/LaunchAgents/local.keylight-auto.plist
```
