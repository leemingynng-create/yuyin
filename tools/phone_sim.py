#!/usr/bin/env python3
"""Pretend to be the phone: cut audio into 10-second Opus packets exactly like the app, upload them, then read the transcript back.
在电脑上假装是手机：把声音切成 10 秒一包，按 App 的格式传给余音服务，再把转出来的字读回来。

  phone_sim.py --wav some.wav        upload a recording as if the pendant had heard it
  phone_sim.py --ble [--seconds 60]  stream from a real pendant over Bluetooth (needs `pip install bleak`)
  phone_sim.py --day                 just print today's transcript

Env: YUYIN_URL (default http://127.0.0.1:4450), YUYIN_TOKEN or the token file in YUYIN_DATA (default ~/yuyin-data/token),
YUYIN_DEVICE (default "sim").
"""
import argparse, asyncio, ctypes, datetime, json, os, struct, sys, time, urllib.parse, urllib.request, wave

URL = os.environ.get("YUYIN_URL", "http://127.0.0.1:4450")
DEVICE = os.environ.get("YUYIN_DEVICE", "sim")          # 做测试时换个名字，免得和以前的数据混在一起
TOKEN = os.environ.get("YUYIN_TOKEN") or open(os.path.join(os.path.expanduser(os.environ.get("YUYIN_DATA", "~/yuyin-data")), "token")).read().strip()
RATE, FRAME, CHUNK_FRAMES = 16000, 160, 1000          # 1000 帧 = 10 秒
LIB = ctypes.CDLL(next((p for p in ("/opt/homebrew/lib/libopus.dylib", "/usr/local/lib/libopus.dylib", "/usr/lib/x86_64-linux-gnu/libopus.so.0",
                                     "/usr/lib/aarch64-linux-gnu/libopus.so.0") if os.path.exists(p)), "libopus.so.0"))

# 本机和局域网地址不走系统代理：设了 http_proxy 的机器上，发给 127.0.0.1 的请求会被代理挡成 502
_HOST = urllib.parse.urlsplit(URL).hostname or ""
OPEN = (urllib.request.build_opener(urllib.request.ProxyHandler({})).open
        if _HOST in ("127.0.0.1", "localhost", "::1") or _HOST.startswith(("192.168.", "10.")) else urllib.request.urlopen)


def call(path, body=None):
    req = urllib.request.Request(URL + path, data=body, method="POST" if body is not None else "GET",
                                 headers={"Authorization": f"Bearer {TOKEN}", "Content-Type": "application/octet-stream",
                                          "User-Agent": "Yuyin-sim/1"})    # Cloudflare 会挡掉 Python 自带的那个名字（403）
    with OPEN(req, timeout=60) as r:
        return json.loads(r.read())


def pack(frames):
    return b"".join(struct.pack("<H", len(f)) + f for f in frames)


def show_day():
    d = call("/v1/day")
    print(f"\n{d['date']}：收到 {d['recorded_ms'] / 1000:.0f} 秒声音，{d['chunks']} 包，丢 {d['lost_frames']} 帧，转出 {d['sentences']} 句")
    for s in d["segments"]:
        t = lambda ms: datetime.datetime.fromtimestamp(ms / 1000).strftime("%H:%M:%S")
        print(f"  ── {t(s['start_ms'])} – {t(s['end_ms'])}")
        for ln in s["lines"]:
            print(f"     {t(ln['t'])}  {ln['text']}")


def encode_wav(path):
    """wav → 一帧 10 毫秒的 Opus，和吊坠固件的设置一样（16 kHz 单声道 32 kbps）。"""
    w = wave.open(path, "rb")
    assert w.getframerate() == RATE and w.getnchannels() == 1 and w.getsampwidth() == 2, "要 16 kHz 单声道 16 位的 wav"
    pcm = w.readframes(w.getnframes())
    LIB.opus_encoder_create.restype = ctypes.c_void_p
    LIB.opus_encoder_create.argtypes = [ctypes.c_int32, ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.c_int)]
    LIB.opus_encode.restype = ctypes.c_int32
    LIB.opus_encode.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_int32]
    err = ctypes.c_int(0)
    enc = LIB.opus_encoder_create(RATE, 1, 2051, ctypes.byref(err))      # 2051 = OPUS_APPLICATION_RESTRICTED_LOWDELAY
    out, buf = [], ctypes.create_string_buffer(400)
    for i in range(0, len(pcm) - FRAME * 2 + 1, FRAME * 2):
        n = LIB.opus_encode(enc, pcm[i:i + FRAME * 2], FRAME, buf, 400)
        out.append(buf.raw[:n])
    return out


def run_wav(path):
    frames = encode_wav(path)
    start = int(time.time() * 1000) - len(frames) * 10
    print(f"{path}：{len(frames) / 100:.1f} 秒，压成 {sum(map(len, frames)) / 1024:.0f} KB 的 Opus")
    for i in range(0, len(frames), CHUNK_FRAMES):
        part = frames[i:i + CHUNK_FRAMES]
        last = i + CHUNK_FRAMES >= len(frames)
        t0 = time.time()
        r = call(f"/v1/chunks?device={DEVICE}&start_ms={start + i * 10}&final={1 if last else 0}", pack(part))
        print(f"  传第 {i // CHUNK_FRAMES + 1} 包（{len(part) / 100:.0f} 秒）→ {r}，用了 {time.time() - t0:.2f} 秒")
    show_day()


async def run_ble(seconds):
    from bleak import BleakClient, BleakScanner
    AUDIO = "19b10001-e8f2-537e-4f6c-d104768a1214"
    SERVICE = "19b10000-e8f2-537e-4f6c-d104768a1214"
    found = await BleakScanner.discover(timeout=8, return_adv=True)
    dev = next((d for d, adv in found.values() if SERVICE in [u.lower() for u in (adv.service_uuids or [])] or (d.name or "") in ("Friend", "Omi")), None)
    if not dev:
        sys.exit("没找到吊坠（开关开了吗？别的程序连着它吗？）")
    frames, cur, last_id, t_first, sent, lost = [], bytearray(), None, None, 0, 0

    def flush():
        nonlocal cur
        if cur:
            frames.append(bytes(cur))
            cur = bytearray()

    def on_notify(_c, data: bytearray):
        nonlocal last_id, t_first, lost
        if len(data) <= 3:
            return
        pid, frag = data[0] | (data[1] << 8), data[2]
        t_first = t_first or time.time()
        if last_id is not None:
            gap = (pid - last_id - 1) & 0xFFFF
            if 0 < gap < 50:
                flush()
                frames.extend([b""] * gap)             # 丢了的帧用空的占位，服务那边会补
                lost += gap
        last_id = pid
        if frag == 0:
            flush()
        cur.extend(data[3:])
        if frag == 0 and len(data) < 180:
            flush()

    async with BleakClient(dev) as client:
        await client.start_notify(AUDIO, on_notify)
        print(f"连上了 {dev.name}，录 {seconds} 秒，每 10 秒传一包。对着吊坠说话。")
        t_end, start_ms = time.time() + seconds, None
        while time.time() < t_end or len(frames) >= CHUNK_FRAMES:
            await asyncio.sleep(0.2)
            if t_first and start_ms is None:
                start_ms = int(t_first * 1000)
            if len(frames) >= CHUNK_FRAMES:
                part, frames[:] = frames[:CHUNK_FRAMES], frames[CHUNK_FRAMES:]
                r = await asyncio.to_thread(call, f"/v1/chunks?device=sim-ble&start_ms={start_ms + sent * 10}&final=0", pack(part))
                sent += len(part)
                print(f"  传了 {sent / 100:.0f} 秒，丢 {lost} 帧 → {r}")
        if frames and start_ms is not None:
            await asyncio.to_thread(call, f"/v1/chunks?device=sim-ble&start_ms={start_ms + sent * 10}&final=1", pack(frames))
    show_day()


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--wav"); ap.add_argument("--ble", action="store_true"); ap.add_argument("--seconds", type=int, default=60); ap.add_argument("--day", action="store_true")
    a = ap.parse_args()
    if a.wav:
        run_wav(a.wav)
    elif a.ble:
        asyncio.run(run_ble(a.seconds))
    else:
        show_day()
