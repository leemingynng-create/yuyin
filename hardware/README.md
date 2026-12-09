# Hardware · 硬件

The pendant is an **Omi DevKit 1**. You can buy one from Omi, or build it — it's three parts:

| Part | Notes |
|---|---|
| Seeed Studio **XIAO nRF52840 Sense** | Bluetooth LE + on-board PDM microphone. Must be the *Sense* version. |
| LiPo battery, ~250 mAh, 3.7 V | Fits the Omi case; solder to the XIAO's BAT+ / BAT− pads (mind polarity). ~30 h of listening. |
| Case | 3D-print the Omi DevKit case from the files in the [Omi repo](https://github.com/BasedHardware/omi), or use the one that comes with the kit. |
| (optional) slide switch | Many builds add a power switch on the battery lead. |

Assembly in short: solder the battery (and switch) to the XIAO's battery pads, flash the firmware over USB first (see `../firmware/README.md`), then close the case. Charge over USB-C; keep the switch **on** while charging, otherwise the battery reading jumps around.

Safety: use a protected LiPo cell, don't short the pads, and never leave a charging LiPo unattended. If you're new to soldering, practice on scrap wire first — leads tend to slip out of a joint that wasn't heated long enough.

## Other things the app can use

- **Apple Watch** (any model paired with the iPhone): heart rate, HRV, sleep and workouts through HealthKit — used for the stress score and the "pulse curve". Optional.
- **iPhone** itself: location (to split the day into places), motion (walking / driving), calendar titles. Each one can be switched off in Settings → Data sources.
