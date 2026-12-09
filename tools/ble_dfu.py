#!/usr/bin/env python3
"""通过蓝牙给吊坠刷固件（不用按复位键，装了壳也能刷）。

吊坠里的 Adafruit / Seeed bootloader 支持 Nordic 老式 BLE DFU（SDK 11）。步骤：
  1. 连上正在跑的固件（Omi Friend 或余音），往 DFU 控制点写 0x06 → 吊坠重启进蓝牙刷机模式
  2. 连上 bootloader，按 START → INIT → 发数据 → VALIDATE → ACTIVATE 刷进去

用法：
  ble_dfu.py yuyin-1.0.5-yy1.zip            # 自动找附近信号最强的吊坠
  ble_dfu.py pkg.zip --name Yuyin-1A2B       # 只刷这一个
  ble_dfu.py pkg.zip --already-in-dfu        # 吊坠已经在刷机模式（上次刷到一半断了）

刷到一半断了不会变砖：bootloader 会一直留在刷机模式，再跑一次加 --already-in-dfu 即可。
注意：余音固件的 DFU 控制点要加密，得先和这台 Mac 配对过（或者用 USB 1200 波特率那条路）。
"""
import argparse, asyncio, json, struct, sys, time, zipfile

from bleak import BleakClient, BleakScanner

DFU_SVC = "00001530-1212-efde-1523-785feabcd123"
DFU_CP = "00001531-1212-efde-1523-785feabcd123"
DFU_PKT = "00001532-1212-efde-1523-785feabcd123"
AUDIO_SVC = "19b10000-e8f2-537e-4f6c-d104768a1214"
PRN = 8          # 每发几包让吊坠回一次「收到多少字节」
CHUNK = 20


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


async def find(pred, timeout=15):
    hits = await BleakScanner.discover(timeout=timeout, return_adv=True)
    best = None
    for _, (d, adv) in hits.items():
        if pred(d, adv) and (best is None or adv.rssi > best[1].rssi):
            best = (d, adv)
    return best


async def enter_dfu(name):
    def pred(d, adv):
        n = d.name or adv.local_name or ""
        u = [x.lower() for x in adv.service_uuids or []]
        return (n == name) if name else (AUDIO_SVC in u or n == "Friend" or n.startswith("Yuyin-"))
    hit = await find(pred)
    if not hit:
        sys.exit("没找到吊坠")
    d, adv = hit
    log(f"找到 {d.name or adv.local_name}（{adv.rssi} dBm），让它重启进刷机模式")
    async with BleakClient(d) as c:
        try:
            await c.write_gatt_char(DFU_CP, b"\x06", response=True)
        except Exception as e:      # 吊坠收到就立刻重启，写回应常常来不及
            log("（重启时断开，正常）", type(e).__name__)
    await asyncio.sleep(3)


async def flash(pkg):
    z = zipfile.ZipFile(pkg)
    m = json.loads(z.read("manifest.json"))["manifest"]["application"]
    fw, dat = z.read(m["bin_file"]), z.read(m["dat_file"])
    log(f"固件 {len(fw)} 字节")

    def pred(d, adv):
        u = [x.lower() for x in adv.service_uuids or []]
        n = (d.name or adv.local_name or "")
        return DFU_SVC in u or "dfu" in n.lower()
    hit = None
    for _ in range(4):
        hit = await find(pred, 10)
        if hit:
            break
    if not hit:
        sys.exit("没找到刷机模式的吊坠（名字通常是 AdaDFU）")
    d, adv = hit
    log(f"连接 bootloader：{d.name or adv.local_name}（{adv.rssi} dBm）")

    q: asyncio.Queue = asyncio.Queue()

    def on_note(_, data: bytearray):
        q.put_nowait(bytes(data))

    async def expect(op, timeout=60):
        while True:
            r = await asyncio.wait_for(q.get(), timeout)
            if r[0] == 0x10 and r[1] == op:
                if r[2] != 1:
                    raise RuntimeError(f"步骤 {op} 失败，代码 {r[2]}")
                return
            # 0x11 = 收到字节数，这里忽略

    async with BleakClient(d, timeout=20) as c:
        await c.start_notify(DFU_CP, on_note)
        # START：只刷 application
        await c.write_gatt_char(DFU_CP, b"\x01\x04", response=True)
        await c.write_gatt_char(DFU_PKT, struct.pack("<III", 0, 0, len(fw)), response=False)
        log("擦除旧固件…")
        await expect(1, 120)
        # INIT：设备类型、CRC
        await c.write_gatt_char(DFU_CP, b"\x02\x00", response=True)
        await c.write_gatt_char(DFU_PKT, dat, response=False)
        await c.write_gatt_char(DFU_CP, b"\x02\x01", response=True)
        await expect(2)
        await c.write_gatt_char(DFU_CP, bytes([0x08, PRN, 0]), response=True)
        await c.write_gatt_char(DFU_CP, b"\x03", response=True)
        t0, sent, n = time.time(), 0, 0
        while sent < len(fw):
            await c.write_gatt_char(DFU_PKT, fw[sent:sent + CHUNK], response=False)
            sent += CHUNK
            n += 1
            if n % PRN == 0 and sent < len(fw):
                while True:      # 等吊坠说「收到了」再接着发，不会塞爆
                    r = await asyncio.wait_for(q.get(), 30)
                    if r[0] == 0x11:
                        break
                    if r[0] == 0x10:
                        raise RuntimeError(f"传输中出错 {r.hex()}")
            if n % 2000 == 0:
                log(f"  {min(sent, len(fw)) * 100 // len(fw)}%  {sent / (time.time() - t0) / 1024:.1f} KB/s")
        await expect(3, 60)
        log(f"传完了，用时 {time.time() - t0:.0f} 秒，校验…")
        await c.write_gatt_char(DFU_CP, b"\x04", response=True)
        await expect(4, 30)
        log("校验通过，激活并重启")
        try:
            await c.write_gatt_char(DFU_CP, b"\x05", response=True)
        except Exception:
            pass
    log("完成")


async def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("zip")
    ap.add_argument("--name")
    ap.add_argument("--already-in-dfu", action="store_true")
    a = ap.parse_args()
    if not a.already_in_dfu:
        await enter_dfu(a.name)
    await flash(a.zip)


if __name__ == "__main__":
    asyncio.run(main())
