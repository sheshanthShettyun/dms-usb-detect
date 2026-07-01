# dms-usb-detect

USB drive detection plugin for Dank Material Shell.

## Screenshot

![dms-usb-detect screenshot](./screenshot_2026-07-01_17-59-17.png)

## Features

- shows a compact USB icon in the bar when a USB drive is connected
- opens a polished popout with connected drive details
- displays label, mount state, filesystem, size, and usage info
- supports safe eject / unmount flow
- includes plugin settings for refresh interval

## Files

- `UsbDetect.qml` — main widget UI and USB detection logic
- `UsbDetectSettings.qml` — plugin settings
- `plugin.json` — plugin manifest

## Installation

1. Copy this plugin folder into your Dank Material Shell plugins directory.
2. Enable the plugin from your shell/plugin configuration if needed.

## Notes

- the widget only appears in the bar when USB storage is detected
- the UI is styled for a modern dark DMS setup
