<p align="center"><img src="Assets/AppIcon.svg" width="128" alt="DroidMirror icon"></p>

# DroidMirror

Mirror and control an Android phone from your Mac, in a native window. DroidMirror is aimed at developers and testers. It connects over `adb` and runs [`scrcpy-server`](https://github.com/Genymobile/scrcpy) 5.2 on the phone, so there is no Android app to install and no root required.

> **Status:** early prototype (0.1).

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [Quick start](#quick-start)
- [Step 1: Prepare the phone](#step-1-prepare-the-phone)
- [Step 2: Install the app](#step-2-install-the-app)
- [Step 3: Mirror your phone](#step-3-mirror-your-phone)
- [Using DroidMirror](#using-droidmirror)
- [Connecting over Wi-Fi](#connecting-over-wi-fi)
- [Troubleshooting](#troubleshooting)
- [Known limitations](#known-limitations)
- [Development](#development)
- [Uninstalling](#uninstalling)
- [License and credits](#license-and-credits)

## Features

- Live phone screen in a resizable Mac window
- Tap, swipe, scroll and type with the Mac's mouse, trackpad and keyboard
- Clipboard shared in both directions
- Drag and drop to install APKs
- One-click screenshots saved to the Desktop
- Any Android app in its own Mac window, on a separate virtual display
- Several devices open at the same time

## Requirements

| | |
|---|---|
| Mac | macOS 13 or later |
| Build tools | Xcode 15 or later |
| adb | Android platform-tools |
| Phone | Android 5.0 or later with USB debugging on; Android 10 or later to open an app in its own window |
| Cable | A USB **data** cable (charge-only cables do not work) |

## Quick start

With USB debugging already on and the phone plugged in:

```sh
brew install android-platform-tools   # skip if you already have adb
cd ~/DroidMirror                      # wherever you keep this project
sh scripts/make-app.sh
```

DroidMirror opens when the build finishes. Click **Mirror** next to your phone.

## Step 1: Prepare the phone

1. Open **Settings > About phone** and tap **Build number** seven times. Enter your PIN if asked.
2. Open **Developer options** and turn on **USB debugging**. Its location varies by brand:

   | Brand | Usual location of Developer options |
   |---|---|
   | Honor (MagicOS) | Settings > System & updates > Developer options |
   | Google Pixel | Settings > System > Developer options |
   | Samsung | Settings > Developer options, at the bottom |
   | Xiaomi | Settings > Additional settings > Developer options |

   If you can't find it, search for "developer" in Settings.
3. Unlock the phone and connect it to the Mac. If asked for a USB mode, choose **File transfer**.
4. On the **Allow USB debugging?** prompt, select **Always allow from this computer** and tap **Allow**.
5. Check the connection:

   ```sh
   adb devices
   ```

   Your phone should be listed with the state `device`.

> **Security:** USB debugging gives an authorized computer broad control of the phone. Authorize only computers you trust, and turn it off when you don't need it.

## Step 2: Install the app

```sh
sh scripts/make-app.sh
```

The script:

1. downloads `scrcpy-server` if it is missing and verifies its SHA-256 checksum;
2. builds a release version and packages it as `DroidMirror.app`;
3. installs it in `/Applications` (or `~/Applications` if that folder is not writable) and opens it.

After that, open DroidMirror from Spotlight or Launchpad like any other app. You no longer need the source code to run it, but `adb` must stay installed.

**To update after changing the code,** quit DroidMirror and run the script again.

## Step 3: Mirror your phone

1. Open DroidMirror. Connected devices appear in the list, which refreshes every two seconds.
2. Click **Mirror** next to the phone.
3. The window shows **Connecting…**, then the phone's screen.

Close the mirror window to disconnect. Closing the last DroidMirror window quits the app.

## Using DroidMirror

### Mouse and trackpad

| On the Mac | On the phone |
|---|---|
| Click | Tap |
| Click and hold | Long press |
| Click and drag | Swipe or drag |
| Scroll | Scroll |
| Right-click | Back, or turn the screen on if it is off |

### Keyboard

Click the phone screen once so that it receives your typing.

| On the Mac | On the phone |
|---|---|
| Letters, numbers, symbols | Typed into the active field |
| Return, Tab, Delete, arrow keys | Same key |
| Home, End, Page Up, Page Down | Same key |
| Esc | Escape key (not Back) |
| Cmd+V | Pastes the Mac's clipboard text |

Accented letters and other non-ASCII characters are pasted through the phone's clipboard, which replaces its contents.

### Toolbar

The buttons at the bottom of the window, from left to right:

| Button | Action |
|---|---|
| Left chevron | Back |
| Circle | Home |
| Two squares | Recent apps |
| Rotating arrow | Rotate the screen |
| Moon | Turn off the phone's own screen while mirroring continues |
| Camera | Save a screenshot to the Desktop |

After using the moon button, press the phone's power button to turn its screen back on.

### Clipboard

- **Phone to Mac:** text copied on the phone is placed on the Mac's clipboard automatically, **replacing what was there**.
- **Mac to phone:** press Cmd+V in the mirror window.

Only text is supported.

### Install an APK

Drag one or more `.apk` files from Finder onto the phone screen in the mirror window. An app that is already installed is updated and keeps its data. The result appears at the bottom of the window.

### Take a screenshot

Click the camera button. The image is saved to the Desktop as `Android <date> <time>.png` at the phone's full resolution. The first time, macOS may ask for access to the Desktop folder; click **Allow**.

### Open an app in its own window

This runs an app on a separate virtual display, so it does not take over the phone's main screen.

1. Find the app's package name:

   ```sh
   adb shell pm list packages | grep -i settings
   ```

2. Enter it in the text field below the device list, without the `package:` prefix. For example: `com.android.settings`.
3. Click **Open App** next to the phone.

DroidMirror remembers the last package name. Some apps do not support virtual displays and may open on the phone instead or fail to start.

## Connecting over Wi-Fi

DroidMirror has no pairing screen yet, but it lists any device that `adb` is connected to. The Mac and phone must be on the same network.

**Android 11 or later**

1. In Developer options, open **Wireless debugging** and turn it on.
2. Tap **Pair device with pairing code** and use the address and port shown there:

   ```sh
   adb pair 192.168.1.20:37123
   ```

3. Enter the pairing code when asked.
4. Connect using the address on the main Wireless debugging screen. **Its port is different from the pairing port:**

   ```sh
   adb connect 192.168.1.20:41234
   ```

**Android 10 or earlier**

With the phone connected by USB:

```sh
adb tcpip 5555
adb connect 192.168.1.20:5555
```

Then unplug the cable. Replace the example addresses with your phone's own. You may need to reconnect after restarting the phone or changing networks. Use Wi-Fi debugging only on networks you trust.

## Troubleshooting

| Problem | What to do |
|---|---|
| "adb not found" | Run `brew install android-platform-tools`. |
| "scrcpy-server is missing" | Run `sh scripts/setup.sh`, or reinstall with `sh scripts/make-app.sh`. |
| "No devices" | Try another cable or port, choose File transfer mode, and check `adb devices`. |
| Device shows `unauthorized` | Unlock the phone and accept the prompt. If it doesn't appear, tap **Revoke USB debugging authorizations** in Developer options and reconnect. |
| Device shows `offline` | Reconnect the cable, then run `adb kill-server` and `adb devices`. |
| The screen appears, but clicks and typing do nothing | On some phones, especially Xiaomi, also turn on **USB debugging (Security settings)**, then restart the phone. |
| Part of the screen is black | Banking apps, password screens and protected video block screen capture. This is enforced by Android. |
| "The server on the phone exited" | Read the log shown below the message in the window. |
| "DroidMirror is running" when running `make-app.sh` | Quit DroidMirror and run the script again. |
| The Dock shows an old icon | Run `killall Dock`. |

To see the full `scrcpy-server` log, run the app from Terminal:

```sh
swift run DroidMirror 2>&1 | tee run.log
```

## Known limitations

- No audio; sound keeps playing on the phone.
- No pinch-to-zoom or other multi-touch gestures.
- No Wi-Fi pairing inside the app.
- macOS input methods that compose text, such as the built-in Vietnamese, Chinese and Japanese ones, are not supported.
- Ctrl+letter shortcuts are not sent to the phone.
- Screenshots always capture the phone's main screen, even from an app's own window.
- Video settings can only be changed in code.

## Development

```sh
sh scripts/setup.sh      # download and verify scrcpy-server
swift build
swift test
swift run DroidMirror
```

You can also open `Package.swift` in Xcode. Run `setup.sh` first, or mirroring will fail.

### Project layout

| Path | Contents |
|---|---|
| `Sources/ScrcpyKit` | adb, sockets, the scrcpy protocol and H.264 parsing. No UI code. |
| `Sources/DroidMirror` | Windows, video display, mouse and keyboard input |
| `Tests/ScrcpyKitTests` | Protocol and parsing tests |
| `scripts/setup.sh` | Downloads `scrcpy-server` into `Vendor/` |
| `scripts/make-app.sh` | Builds and installs `DroidMirror.app` |
| `Assets` | App icon and its SVG sources |

### How it works

1. DroidMirror pushes `scrcpy-server` to the phone and starts it through `adb shell`.
2. An `adb forward` tunnel carries a video socket and a control socket.
3. The phone sends H.264 video, displayed with `AVSampleBufferDisplayLayer`.
4. Mouse, keyboard and clipboard events go back over the control socket.

### Video settings

Edit the defaults in `SessionOptions` (`Sources/ScrcpyKit/ScrcpySession.swift`):

| Setting | Default | Meaning |
|---|---|---|
| `maxSize` | `1920` | Longest side of the video, in pixels |
| `bitRate` | `8_000_000` | Bits per second |
| `maxFPS` | `60` | Maximum frame rate |
| `virtualDisplaySize` | `1080x1920/420` | Width x height / density for apps in their own window |

If mirroring stutters, especially over Wi-Fi, try a `maxSize` of `1280` and a `bitRate` of `4_000_000`.

### Environment variables

| Variable | Purpose |
|---|---|
| `ADB` | Path to a specific `adb` binary |
| `SCRCPY_SERVER_PATH` | Path to a specific `scrcpy-server` file |

These apply when the app is started from Terminal.

### Upgrading scrcpy-server

The scrcpy protocol is internal and can change with any release, so the server and client versions must match.

1. Update `VERSION` and `SHA256` in `scripts/setup.sh`.
2. Update `ScrcpyServer.version` in `ScrcpySession.swift` and `SCRCPY_VERSION` in `scripts/make-app.sh`.
3. Compare the protocol with `doc/develop.md` and `ControlMessageReader.java` in the matching scrcpy tag.
4. Run `sh scripts/setup.sh` and `swift test`, then try it on a real phone.

### Sharing the app

`make-app.sh` applies an ad-hoc signature, which is suitable only for your own Mac. To distribute the app without macOS security warnings, sign it with an Apple Developer ID and have it notarized.

## Uninstalling

Quit DroidMirror and move `DroidMirror.app` from Applications to the Trash. To remove its saved settings, run:

```sh
defaults delete local.droidmirror.app
```

On the phone, turn off USB debugging if you no longer need it. The server file is deleted from the phone when a session ends normally.

## License and credits

DroidMirror uses `scrcpy-server` from [scrcpy](https://github.com/Genymobile/scrcpy), Copyright © 2018 Genymobile and © 2018-2026 Romain Vimont, under the [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0). Include that license and the copyright notices if you distribute an app containing `scrcpy-server`.

DroidMirror is not affiliated with Genymobile, Google or Apple. No license has been chosen for DroidMirror's own code yet.
