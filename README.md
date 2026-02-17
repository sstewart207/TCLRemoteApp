# TCLMenuRemote

Tiny macOS menu bar app to control a Google TV / Chromecast built-in device on your LAN.

## Build

```sh
cd TCLMenuRemote
xcodegen
xcodebuild -project TCLMenuRemote.xcodeproj -scheme TCLMenuRemote -destination "platform=macOS" build
```

Or build a standalone `.app` into `build/`:

```sh
./scripts/build_app.sh
open ./build/TCLMenuRemote.app
```

## Notes

- Control path is via `pychromecast` (Python) and the Cast protocol.
- The helper lives at `TCLMenuRemoteApp/Resources/tvctl.py` and is bundled into the app.
- Power on/off uses `adb` (Android platform-tools) and requires enabling ADB debugging on the TV.
