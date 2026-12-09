# Pendant firmware · 吊坠固件

Version **1.0.4-yy3** = Omi "Friend" firmware v1.0.4 (`BasedHardware/omi`, tag `Friend_v1.0.4`, `firmware/firmware_v1.0`) + `yuyin-on-friend-1.0.4.patch`. Main code in `yuyin.c`, config in `prj.conf`. Board: Seeed XIAO nRF52840 Sense (Omi DevKit 1).

## What it changes

- **Encryption required.** All Omi characteristics (audio, DFU) need an encrypted link. Pairing is LE Secure Connections "Just Works" (no screen/keys on the pendant, so no passkey).
- **One owner.** The first phone that pairs owns the pendant; other phones are refused. Unencrypted connections are dropped after 5 s (60 s while unowned).
- **Software-only unpair.** The owner's app writes `0x01` to control characteristic `5975796E-0001-4000-8000-000000000000`.
- **Distinct names.** Advertises as `Yuyin-XXXX` (last 4 hex digits of its Bluetooth address); manufacturer data `FF FF 59 [version<<4 | owned] [last 3 address bytes]` lets the app see which pendants are free to add without connecting.
- Bonding info lives in the storage partition (0xEC000), so re-flashing keeps the pairing. Auto-reboot on fatal errors. Bootloader untouched.

## Flash it (no toolchain needed)

| Pendant currently runs | How | Buttons? |
|---|---|---|
| Yuyin firmware | USB: `stty -f /dev/cu.usbmodemXXXX 1200`, wait 3 s, then `adafruit-nrfutil dfu serial --package prebuilt/yuyin-1.0.4-yy3.zip -p /dev/cu.usbmodemXXXX -b 115200 --singlebank` | no |
| Stock Omi Friend 1.0.4 | Bluetooth: `python3 ../tools/ble_dfu.py prebuilt/yuyin-1.0.4-yy3.zip --name Friend` (2–3 min, needs `pip install bleak`). **Afterwards unplug USB / toggle power once**, or the new firmware won't start. | no |
| Anything / nothing boots | Double-tap the reset button → a `XIAO-SENSE` drive appears → drag `prebuilt/yuyin-1.0.4-yy3.uf2` onto it | yes (case open) |

`adafruit-nrfutil` comes from `pip install adafruit-nrfutil`. On Linux the port is `/dev/ttyACM0` and the first command is `stty -F`.

## Build from source (optional)

```sh
./build.sh          # first run installs Zephyr SDK 0.16.8 + nRF Connect SDK v2.7.0 into ~/yuyin-fw (~3 GB)
DEBUG=1 ./build.sh  # with pairing debug logs
```

Output: `out/yuyin.zip` and `out/yuyin.uf2`. The build is reproducible: it produces the same bytes as `prebuilt/`.

## Pitfalls we hit

1. Omi's `main`-branch devkit firmware crashes on DevKit 1 at boot — only use the 1.0.4 base.
2. Zephyr defaults to `BT_SMP_ENFORCE_MITM=y`, which rejects Just Works pairing — must be off.
3. If the pendant sends a Security Request right after connecting, iOS/macOS fail pairing. Instead it waits: the phone gets "insufficient encryption" when subscribing to audio and starts pairing itself.
4. Without `BT_PRIVACY`, Zephyr doesn't hand its identity key (IRK) to the phone and iOS refuses to bond. It's on, but advertising still uses the fixed identity address so unpaired phones don't see a "new device" every 15 minutes.
5. After many failed attempts iOS silently refuses: forget the device in iPhone Settings → Bluetooth, toggle Bluetooth, try again with the screen on.
6. After a Bluetooth (bootloader OTA) flash the board needs one power cycle; USB serial DFU doesn't.

## Known limits

- If the owner phone is lost (or the app deleted) the pendant can't be unpaired without re-flashing over USB.
- Just Works can't stop someone actively racing you during the very first pairing.
