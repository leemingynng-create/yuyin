#!/usr/bin/env bash
# Build the Yuyin pendant firmware from source (optional — prebuilt/ already has the files to flash).
# = Omi "Friend" firmware v1.0.4 (BasedHardware/omi, tag Friend_v1.0.4, firmware/firmware_v1.0) + yuyin-on-friend-1.0.4.patch
#
#   ./build.sh          first run downloads Zephyr SDK 0.16.8 + nRF Connect SDK v2.7.0 (~3 GB) into $FW_HOME
#   DEBUG=1 ./build.sh  adds Bluetooth pairing (SMP) debug logs
# Output: firmware/out/yuyin.zip (DFU package) and firmware/out/yuyin.uf2
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
FW_HOME="${FW_HOME:-$HOME/yuyin-fw}"
SDKV=0.16.8
mkdir -p "$FW_HOME" && cd "$FW_HOME"

# 1. tools (once)
[ -x venv/bin/west ] || { python3 -m venv venv && venv/bin/pip -q install west adafruit-nrfutil; }
export PATH="$FW_HOME/venv/bin:$PATH"
if [ ! -d "zephyr-sdk-$SDKV/arm-zephyr-eabi" ]; then
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) host=macos-aarch64 ;; Darwin-x86_64) host=macos-x86_64 ;;
    Linux-x86_64) host=linux-x86_64 ;;  Linux-aarch64) host=linux-aarch64 ;;
    *) echo "unsupported host"; exit 1 ;;
  esac
  rel="https://github.com/zephyrproject-rtos/sdk-ng/releases/download/v$SDKV"
  curl -fL -o sdk.tar.xz "$rel/zephyr-sdk-${SDKV}_${host}_minimal.tar.xz" && tar xf sdk.tar.xz && rm sdk.tar.xz
  ( cd "zephyr-sdk-$SDKV" && curl -fL -o arm.tar.xz "$rel/toolchain_${host}_arm-zephyr-eabi.tar.xz" && tar xf arm.tar.xz && rm arm.tar.xz && cmake -P cmake/zephyr_sdk_export.cmake )
fi
if [ ! -d ncs/.west ]; then
  west init -m https://github.com/nrfconnect/sdk-nrf --mr v2.7.0 ncs
  ( cd ncs && west config manifest.group-filter -- -babblesim,-optional && west update -o=--depth=1 -n --narrow \
    && pip -q install -r zephyr/scripts/requirements-base.txt -r nrf/scripts/requirements-build.txt )
fi

# 2. source: upstream 1.0.4 + our patch
if [ ! -d omi-1.0.4 ]; then
  git clone -q --depth 1 --branch Friend_v1.0.4 --filter=blob:none --sparse https://github.com/BasedHardware/omi omi-1.0.4
  git -C omi-1.0.4 sparse-checkout set firmware/firmware_v1.0
fi
rm -rf src && cp -R omi-1.0.4/firmware/firmware_v1.0 src
( cd src && git init -q && git apply "$HERE/yuyin-on-friend-1.0.4.patch" )

# 3. build
export ZEPHYR_SDK_INSTALL_DIR="$FW_HOME/zephyr-sdk-$SDKV" ZEPHYR_TOOLCHAIN_VARIANT=zephyr
EXTRA=(); [ -n "${DEBUG:-}" ] && EXTRA=(-DEXTRA_CONF_FILE=debug.conf)
( cd ncs && west build -b xiao_ble/nrf52840/sense --pristine always -d "$FW_HOME/build" "$FW_HOME/src" -- \
    -DNCS_TOOLCHAIN_VERSION=NONE -DDTC_OVERLAY_FILE="$FW_HOME/src/dts.overlay" ${EXTRA[@]+"${EXTRA[@]}"} )
mkdir -p "$HERE/out"
adafruit-nrfutil dfu genpkg --dev-type 0x0052 --dev-revision 0xCE68 --application "$FW_HOME/build/zephyr/zephyr.hex" "$HERE/out/yuyin.zip"
cp "$FW_HOME/build/zephyr/zephyr.uf2" "$HERE/out/yuyin.uf2"
echo "✓ $HERE/out/yuyin.zip (DFU) and yuyin.uf2"
