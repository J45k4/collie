# Dependency fixes

## Flexscript graphics

The SDK pinned in [`flexscript.lock`](../flexscript.lock) includes the
[renderer fix and regression tests](https://github.com/J45k4/flexscript/commit/738b75fa29a0c2408108d98adb87fe0d60400cd9).
Run `./configure` in Collie to verify the checkout.

The renderer selects the front buffer of single-buffered hidden surfaces and
the back buffer of visible Wayland windows. It waits until the window
framebuffer is bound so a layer cannot receive a window buffer selection.
Readback uses the active target's physical size and passes the checked bounds
to SDL. The tests cover the background outside painted geometry, scaled
texture reads and undersized buffers.

To run the checks on Linux with Sway, Fcitx Pinyin and the graphics dependencies
installed, use a fresh output directory for each run.

```sh
./build.sh tools
export FLEXSCRIPT_LIB="$PWD/flexscript/libs"
out=$(mktemp -d "$PWD/build/graphics.XXXXXXXX")
for name in wayland-ime measure-reuse weighted-layout wayland-window-lifecycle canvas-clear
do
    build/compiler "flexscript/tests/ui/$name.flex" -o "$out/$name"
done
build/tools/test-wayland-ime-session --out "$out/run" --scale 1250 \
  --binary "$out/wayland-ime" --window-fixture "$out/wayland-window-lifecycle" \
  --measure-reuse-fixture "$out/measure-reuse" --weighted-fixture "$out/weighted-layout" \
  --canvas-clear-fixture "$out/canvas-clear"
```

## Android Bluetooth module

Only a platform build can change what Android's HID service dispatches.
Collie never installs these patches on a phone or emulator. The
[AOSP receive handler](https://android.googlesource.com/platform/packages/modules/Bluetooth/+/4b73ee6039271ffbf71ebdc8c109fc98eac8e137/system/stack/hid/hidd_conn.cc#535)
sets the unplug flag after a synchronous disconnect. This sends an ordinary
close and leaves a stale unplug for the next link. The patches set the flag
first and consume it before invoking the callback.

Select one patch based on the Bluetooth source revision. Each includes a
GoogleTest regression for an unplug followed by an ordinary disconnect.

| AOSP Bluetooth source | Patch |
| --- | --- |
| [Android 15](https://android.googlesource.com/platform/packages/modules/Bluetooth/+/888558ec2d589a8193886140d9dd17b19b54b5b6) | [Android 15](android15-hid-virtual-unplug.patch) |
| [Android 16](https://android.googlesource.com/platform/packages/modules/Bluetooth/+/4b73ee6039271ffbf71ebdc8c109fc98eac8e137) and [main](https://android.googlesource.com/platform/packages/modules/Bluetooth/+/745ee92b87ed62b5a8a1bac47d5df8cad623bf59) | [Android 16](android-hid-virtual-unplug.patch) |
| [Android 16 QPR2](https://android.googlesource.com/platform/packages/modules/Bluetooth/+/5323f31677c7dfa04de2e6e9fce1012ef4edaff2) and [Android 17](https://android.googlesource.com/platform/packages/modules/Bluetooth/+/c77db469de80f86660bc053bec4dee0c5d4b947c) | [QPR2 and later](android-hid-virtual-unplug-qpr2.patch) |

In an [initialized AOSP build](https://source.android.com/docs/setup/build/building)
with a target selected, set `COLLIE` to the absolute path of this checkout.
From the Android source root, apply the matching patch and run the
[host test](https://source.android.com/docs/core/tests/development/atest).

```sh
fix="$COLLIE/patches/android-hid-virtual-unplug.patch"
git -C packages/modules/Bluetooth apply --check "$fix"
git -C packages/modules/Bluetooth apply "$fix"
atest --host net_test_stack_hid
```

Local verification compiled each revision's HID connection source and
the focused test with stubbed platform dependencies and mocked L2CAP.
The regression failed before each patch and passed after it. The complete
AOSP build and on-device delivery on an updated system image remain unverified.
The [Collie hardware checks](../android/HARDWARE.md#hid-virtual-cable-unplug)
track the real public callback independently.
