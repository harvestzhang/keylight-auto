# keylight-auto

Turns an Elgato Key Light Air on when the desk webcam (Logitech C920) starts being used, and off again when it stops. Works for any call app (Meet, Zoom, Slack, FaceTime) because it watches the camera, not the app.

- Only the cameras named in `KEYLIGHT_CAMERAS` count, so a call on the MacBook's built-in camera elsewhere in the house leaves the light alone.
- If the light isn't reachable (not on the home network), it does nothing.
- It only turns the light off if it was the one that turned it on, so manual control keeps working.

## Install

```bash
mkdir -p ~/Library/Application\ Support/KeylightAuto
cp keylight-auto.swift ~/Library/Application\ Support/KeylightAuto/
cd ~/Library/Application\ Support/KeylightAuto && swiftc -O keylight-auto.swift -o keylight-auto
```

Edit `local.keylight-auto.plist` first if your username, light address or camera differ. Give the light a fixed IP (a DHCP reservation in your router) and use that: its `.local` hostname is unreliable. To find the light, run `dns-sd -B _elg._tcp`, then `dns-sd -L "<name>" _elg._tcp`.

```bash
cp local.keylight-auto.plist ~/Library/LaunchAgents/
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local.keylight-auto.plist
```

## Use

```bash
~/Library/Application\ Support/KeylightAuto/keylight-auto --status
```

Log: `~/Library/Logs/keylight-auto.log`

After editing the source, rebuild and restart:

```bash
cd ~/Library/Application\ Support/KeylightAuto && swiftc -O keylight-auto.swift -o keylight-auto && launchctl kickstart -k gui/$(id -u)/local.keylight-auto
```

After editing the plist, reload it:

```bash
launchctl bootout gui/$(id -u)/local.keylight-auto; launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local.keylight-auto.plist
```

## Uninstall

```bash
launchctl bootout gui/$(id -u)/local.keylight-auto && rm ~/Library/LaunchAgents/local.keylight-auto.plist
```
