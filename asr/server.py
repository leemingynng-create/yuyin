#!/usr/bin/env python3
"""asr: local speech service for Yuyin (default 127.0.0.1:4411). Everything runs on your machine via sherpa-onnx.
asr：余音的本地转写服务（默认 127.0.0.1:4411），全部在本机跑。

Qwen3-ASR 0.6B int8（sherpa-onnx，CPU 4 线程，max_new_tokens=512）
+ 输出守卫（去掉不该出现的文字、压掉复读、繁体转简体）。
另外针对吊坠这种「一直开着」的声音加了两条：
  · 很短的声音（默认 < 0.8 秒）不交给 Qwen3 —— 它在这种声音上会编词，用 SenseVoice 的结果；
  · 每句同时过一遍 SenseVoice（很快），拿到语种 / 情绪 / 声音类型，并算两者有多一致（agree）。

说话人（pyannote 分段 + eres2net 声纹 + 聚类阈值 0.9）：
  · 只存「教过」的声音（比如 me）；别人的声纹只在一次请求里用，不落盘；
  · speakers=1 时，一句话里换了人就拆开，每段各转各的，并说是不是教过的那个人。

接口（和旧的 voice 服务同一种请求、同样的回应字段，多了几项）：
  GET  /health
  POST /v1/transcribe?engine=auto|accurate|fast&language=auto|zh|en…&speakers=1[&who=名字][&trust=1]   正文 wav，或裸 16 位单声道 PCM（?sr=16000）；denoise=1：先降噪（只做对比用）；trust=1：已确认是人声，不做「SenseVoice 没听出来就不转」「比它长太多就不信」这两条
  POST /v1/audio/transcriptions                                        和 OpenAI 一样（model = auto / qwen3-asr / sensevoice）
  GET  /v1/speakers                                                    教过谁
  POST /v1/speakers/<名字>[?replace=1]                                  正文是这个人的一段声音：加一份样本
  DELETE /v1/speakers/<名字>                                            忘掉
  POST /v1/speakers/identify[?who=名字]                                 这段声音是谁（只认人，不转文字）；who = 只和这一个人比
  POST /v1/check                                                       第二个模型（FireRedASR）再听一遍，只回它听到的字。用来复核：两个模型对得上才算可信
  POST /v1/tag                                                         这段声音是什么（不转文字）：说话 / 音乐各有多像、最像哪一类、多响。约 50 毫秒
钥匙：本机免；别的机器要 Authorization: Bearer <ASR_TOKEN_FILE 的内容>（默认只听 127.0.0.1，用不到）。
"""
import asyncio, difflib, io, json, os, re, subprocess, sys, time, wave
import numpy as np, sherpa_onnx
from aiohttp import web

HERE = os.path.dirname(os.path.abspath(__file__))
for _line in (open(os.path.join(HERE, "..", "server", ".env"), encoding="utf-8") if os.path.exists(os.path.join(HERE, "..", "server", ".env")) else []):
    _line = _line.strip()                                       # 和余音服务共用 server/.env（真的环境变量优先）
    if _line and not _line.startswith("#") and "=" in _line:
        os.environ.setdefault(_line.split("=", 1)[0].strip(), _line.split("=", 1)[1].strip().strip('"').strip("'"))
M = os.path.expanduser(os.environ.get("ASR_MODELS") or os.environ.get("YUYIN_MODELS") or os.path.join(HERE, "..", "models"))
PORT = int(os.environ.get("ASR_PORT", "4411"))
HOST = os.environ.get("ASR_HOST", "127.0.0.1")
SHORT_S = float(os.environ.get("ASR_SHORT_S", "0.8"))      # 比这短的不交给 Qwen3
LONG_S = float(os.environ.get("ASR_LONG_S", "28"))         # 比这长的先按停顿切开（停顿 ≥0.7 秒断句）
ALLOWED = set(filter(None, os.environ.get("ASR_SCRIPTS", "").split(",")))   # 除汉字和拉丁字母外还允许的文字：kana,hangul…
TOKEN_FILE = os.path.expanduser(os.environ.get("ASR_TOKEN_FILE", ""))
TOKEN = open(TOKEN_FILE).read().strip() if TOKEN_FILE and os.path.exists(TOKEN_FILE) else ""
IDLE_S = float(os.environ.get("ASR_IDLE_S", "600"))         # Qwen3 这么久没用就从内存里卸掉（约 3 GB），下次用再载入（约 1 秒）
SPK_DIR = os.path.expanduser(os.environ.get("ASR_SPEAKERS") or os.path.join(os.environ.get("YUYIN_DATA", "~/yuyin-data"), "speakers"))
SPK_MATCH = float(os.environ.get("ASR_SPK_MATCH", "0.38"))      # 和教过的声音像到这个程度才算是他
SPK_CLUSTER = float(os.environ.get("ASR_SPK_CLUSTER", "0.9"))   # 一句话里分人的聚类阈值（实测校准过的值）
SPK_MIN_S, DIAR_MIN_S = 1.0, 3.0                                # 短于 1 秒不认人；长于 3 秒才在句子里面分人
VERSION = "0.5"
log = lambda *a: print(time.strftime("%m-%d %H:%M:%S"), *a, flush=True)

# ---------- 两个模型 ----------
_R = {}
def fast(lang="auto"):
    lang = lang if lang in ("auto", "zh", "en", "ja", "ko", "yue") else "auto"
    if ("fast", lang) not in _R:
        _R[("fast", lang)] = sherpa_onnx.OfflineRecognizer.from_sense_voice(
            model=f"{M}/sense-voice/model.int8.onnx", tokens=f"{M}/sense-voice/tokens.txt", num_threads=2, use_itn=True, language=lang)
    return _R[("fast", lang)]

def accurate():
    if "acc" not in _R:
        q, t = f"{M}/qwen3-asr-0.6b-int8", time.time()
        _R["acc"] = sherpa_onnx.OfflineRecognizer.from_qwen3_asr(
            conv_frontend=f"{q}/conv_frontend.onnx", encoder=f"{q}/encoder.int8.onnx", decoder=f"{q}/decoder.int8.onnx",
            tokenizer=f"{q}/tokenizer", num_threads=4, max_new_tokens=512)
        log(f"Qwen3-ASR 载入 {time.time() - t:.1f}s")
    _R["acc_used"] = time.time()
    return _R["acc"]

def denoiser():
    """降噪（GTCRN，很小）。实测在吊坠的声音上一般会更差，所以默认不用，只给标注台「试试别的办法」做对比。"""
    if "dn" not in _R:
        c = sherpa_onnx.OfflineSpeechDenoiserConfig(); c.model.gtcrn.model = f"{M}/gtcrn_simple.onnx"; c.model.num_threads = 2
        _R["dn"] = sherpa_onnx.OfflineSpeechDenoiser(c)
    return _R["dn"]

def checker():
    """复核用的第二个模型：FireRedASR（中文很强，但比 Qwen3 慢 3 倍，所以只在事后复核拿不准的句子时用）。"""
    if "chk" not in _R:
        d, t = f"{M}/fire-red-asr-large", time.time()
        _R["chk"] = sherpa_onnx.OfflineRecognizer.from_fire_red_asr(encoder=f"{d}/encoder.int8.onnx", decoder=f"{d}/decoder.int8.onnx", tokens=f"{d}/tokens.txt", num_threads=4)
        log(f"FireRedASR 载入 {time.time() - t:.1f}s")
    _R["chk_used"] = time.time()
    return _R["chk"]

async def unload_when_idle(app):
    async def loop():
        while True:
            await asyncio.sleep(30)
            for key, name in (("acc", "Qwen3-ASR"), ("chk", "FireRedASR")):
                if key in _R and time.time() - _R.get(key + "_used", 0) > IDLE_S and not LOCK.locked():
                    async with LOCK:
                        del _R[key]; import gc; gc.collect(); log(f"{name} 闲了，先卸掉")
    t = asyncio.create_task(loop()); yield; t.cancel()

# ---------- 声音类型（AudioSet 的 527 类；用来在转写前挡掉音乐和杂音，也用来记「这会儿在干什么」） ----------
TAG_DIR = f"{M}/audio-tagging/sherpa-onnx-zipformer-small-audio-tagging-2024-04-15"
SPEECH_KEYS = ("speech", "conversation", "narration", "babbling", "whispering")
MUSIC_KEYS = ("music", "singing", "lullaby", "mantra", "song", "choir", "rapping", "humming", "chant", "a capella")
def tagger():
    if "tag" not in _R:
        _R["tag"] = sherpa_onnx.AudioTagging(sherpa_onnx.AudioTaggingConfig(
            model=sherpa_onnx.AudioTaggingModelConfig(zipformer=sherpa_onnx.OfflineZipformerAudioTaggingModelConfig(model=f"{TAG_DIR}/model.int8.onnx"), num_threads=2),
            labels=f"{TAG_DIR}/class_labels_indices.csv", top_k=40))
    return _R["tag"]

def sound(x):
    """16 kHz 的一段声音 → 说话有多像、音乐有多像（0–1）、最像的几类、多响（dBFS）。在真实数据上：真对话 speech ≥0.95，歌 music ≥0.8，杂音两个都接近 0。"""
    t0 = time.time(); st = tagger().create_stream(); st.accept_waveform(16000, x); r = tagger().compute(st)
    fam = lambda keys: round(max((e.prob for e in r if any(k in e.name.lower() for k in keys)), default=0.0), 3)
    rms = float(np.sqrt(np.mean(np.square(x)))) if len(x) else 0.0
    return {"speech": fam(SPEECH_KEYS), "music": fam(MUSIC_KEYS), "top": r[0].name if r else None,
            "tops": [{"name": e.name, "prob": round(e.prob, 3)} for e in r[:4]], "db": round(20 * np.log10(max(rms, 1e-6)), 1),
            "duration": round(len(x) / 16000, 2), "ms": int((time.time() - t0) * 1000)}

# ---------- 说话人 ----------
def embedder():
    if "emb" not in _R:
        _R["emb"] = sherpa_onnx.SpeakerEmbeddingExtractor(sherpa_onnx.SpeakerEmbeddingExtractorConfig(model=f"{M}/speaker/eres2net_base_zh.onnx", num_threads=2))
    return _R["emb"]

def diarizer():
    if "diar" not in _R:
        _R["diar"] = sherpa_onnx.OfflineSpeakerDiarization(sherpa_onnx.OfflineSpeakerDiarizationConfig(
            segmentation=sherpa_onnx.OfflineSpeakerSegmentationModelConfig(pyannote=sherpa_onnx.OfflineSpeakerSegmentationPyannoteModelConfig(
                model=f"{M}/speaker/sherpa-onnx-pyannote-segmentation-3-0/model.onnx"), num_threads=2),
            embedding=sherpa_onnx.SpeakerEmbeddingExtractorConfig(model=f"{M}/speaker/eres2net_base_zh.onnx", num_threads=2),
            clustering=sherpa_onnx.FastClusteringConfig(num_clusters=-1, threshold=SPK_CLUSTER), min_duration_on=0.3, min_duration_off=0.5))
    return _R["diar"]

def to16k(x, sr):
    return x if sr == 16000 else np.interp(np.arange(0, len(x), sr / 16000), np.arange(len(x)), x).astype(np.float32)

def embed(x):
    """16 kHz 的一段声音 → 声纹（长度 1 的向量）；太短回 None。"""
    if len(x) < SPK_MIN_S * 16000:
        return None
    ex = embedder(); st = ex.create_stream(); st.accept_waveform(16000, x); st.input_finished()
    if not ex.is_ready(st):
        return None
    e = np.asarray(ex.compute(st), np.float32); n = float(np.linalg.norm(e))
    return e / n if n else None

KNOWN = {}                                             # 名字 → {vec, samples, seconds, updated}
def load_known():
    os.makedirs(SPK_DIR, mode=0o700, exist_ok=True)
    for f in os.listdir(SPK_DIR):
        if f.endswith(".json"):
            o = json.load(open(os.path.join(SPK_DIR, f))); o["vec"] = np.asarray(o["vec"], np.float32); KNOWN[f[:-5]] = o

def save_known(name):
    path = os.path.join(SPK_DIR, name + ".json")
    with open(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        json.dump({**KNOWN[name], "vec": [round(float(v), 6) for v in KNOWN[name]["vec"]]}, f)

def who(e, only=None):
    """声纹 → (教过的名字或 None, 最像的那个有多像)。没教过、或声音太短：(None, None)。only：只和这一个人比。"""
    known = {only: KNOWN[only]} if only in KNOWN else {} if only else KNOWN
    if e is None or not known:
        return None, None
    name, score = max(((n, float(o["vec"] @ e)) for n, o in known.items()), key=lambda t: t[1])
    return (name if score >= SPK_MATCH else None), round(score, 3)

def speech_only(x):
    """只留有人声的部分（教声音的时候用，免得把安静也算进去）。"""
    c = sherpa_onnx.VadModelConfig(); c.silero_vad.model = f"{M}/silero_vad.onnx"; c.silero_vad.threshold = 0.5
    c.silero_vad.min_silence_duration = 0.3; c.silero_vad.min_speech_duration = 0.25; c.silero_vad.max_speech_duration = 30; c.sample_rate = 16000
    v, out = sherpa_onnx.VoiceActivityDetector(c, buffer_size_in_seconds=120), []
    def pop():
        while not v.empty():
            out.append(np.array(v.front.samples, np.float32)); v.pop()
    for i in range(0, len(x) // 512 * 512, 512):
        v.accept_waveform(x[i:i + 512]); pop()
    v.flush(); pop()
    return np.concatenate(out) if out else np.zeros(0, np.float32)

def speaker_runs(x):
    """一句 16 kHz 的话 → [(开始秒, 结束秒, 这句里的第几个人, 这个人的声纹)]。没换人就是整句一段。"""
    dur = len(x) / 16000
    whole = [(0.0, dur, 0, embed(x))]
    if dur < DIAR_MIN_S:
        return whole
    turns = [(t.start, t.end, t.speaker) for t in diarizer().process(x).sort_by_start_time()]
    # 别人长句中间的一声「嗯」不拆开
    turns = [(a, b, s) for a, b, s in turns
             if not (b - a < 1.0 and any(s2 != s and b2 - a2 > b - a and min(b, b2) - max(a, a2) >= 0.5 * (b - a) for a2, b2, s2 in turns))]
    if len({s for _, _, s in turns}) < 2:
        return whole
    n = int(dur * 10) + 1; lab = [-1] * n               # 0.1 秒一格；两个人叠着的地方算后开口的那个
    for a, b, s in turns:
        for i in range(int(a * 10), min(n, int(b * 10) + 1)):
            lab[i] = s
    runs = []
    for i, s in enumerate(lab):
        if s < 0:
            continue
        if runs and runs[-1][2] == s and i - runs[-1][1] <= 7:      # 同一个人，中间停不到 0.7 秒：接上
            runs[-1][1] = i + 1
        else:
            runs.append([i, i + 1, s])
    runs = [r for r in runs if r[1] - r[0] >= 4]         # 不到 0.4 秒的碎片不要
    if len({r[2] for r in runs}) < 2:
        return whole
    order, embs = [], {}
    for r in runs:
        if r[2] not in order:
            order.append(r[2])
    for s in order:                                      # 每个人：把他在这句里说的都拼起来算一个声纹，比一小段稳
        embs[s] = embed(np.concatenate([x[int(a * 1600):int(b * 1600)] for a, b, s2 in runs if s2 == s]))
    return [(max(0.0, a / 10 - 0.1), min(dur, b / 10 + 0.1), order.index(s), embs[s]) for a, b, s in runs]

# ---------- 守卫（去掉不该出现的文字、压掉复读、繁体转简体） ----------
_t = json.load(open(os.path.join(HERE, "t2s.json"), encoding="utf8"))
T2S = str.maketrans(_t["from"], _t["to"])
SCRIPTS = {"kana": [(0x3041, 0x30FF), (0x31F0, 0x31FF), (0xFF66, 0xFF9D)], "hangul": [(0x1100, 0x11FF), (0x3130, 0x318F), (0xAC00, 0xD7FF)],
           "thai": [(0x0E00, 0x0E7F)], "cyrillic": [(0x0400, 0x052F)], "arabic": [(0x0600, 0x06FF), (0x0750, 0x077F), (0xFB50, 0xFDFF), (0xFE70, 0xFEFF)],
           "hebrew": [(0x0590, 0x05FF)], "devanagari": [(0x0900, 0x097F)], "greek": [(0x0370, 0x03FF)]}
def script(ch):
    o = ord(ch)
    return next((k for k, rs in SCRIPTS.items() if any(a <= o <= b for a, b in rs)), None)

def script_guard(text):
    letters = [c for c in text if c.isalpha()]
    bad = [c for c in letters if (s := script(c)) and s not in ALLOWED]
    if not bad:
        return text
    if len(bad) * 2 > len(letters):
        return ""                                    # 一半以上是不该有的文字：当作没认出来
    kept = "".join(c for c in text if not ((s := script(c)) and s not in ALLOWED))
    kept = re.sub(r"[ \t]{2,}", " ", kept).strip().lstrip("，。！？、,.!?;；:： ")
    return kept if re.search(r"\w", kept) else ""

def collapse_repeats(text):
    c = list(text)
    if len(c) < 8:
        return text
    out, i = [], 0
    while i < len(c):
        bu = br = 0
        for unit in range(1, min(12, (len(c) - i) // 2) + 1):
            reps = 1
            while c[i + reps * unit:i + (reps + 1) * unit] == c[i:i + unit]:
                reps += 1
            if reps >= (6 if unit == 1 else 4) and reps * unit > br * bu:
                bu, br = unit, reps
        if bu:
            out += c[i:i + bu * 2]; i += bu * br
        else:
            out.append(c[i]); i += 1
    return "".join(out)

def count(text):                                      # 汉字按字、英文按词
    return len(re.findall(r"[㐀-鿿぀-ヿ가-힯]", text)) + len(re.findall(r"[A-Za-zÀ-ɏ']+", text))

def bare(text):
    return re.sub(r"[^\w]", "", text).lower()

# ---------- 转写 ----------
LOCK = asyncio.Lock()
STATS = {"started": time.time(), "requests": 0, "audio_s": 0.0, "busy_ms": 0, "by": {"accurate": 0, "fast": 0}, "flags": {}}

def run(rec, x, sr):
    s = rec.create_stream(); s.accept_waveform(sr, x); rec.decode_stream(s)
    return s.result

def tag(v):
    return (v or "").strip("<|>") or None

def one(x, sr, engine, lang, trust=False):
    """一句（已经切好的）声音 → 文字 + 标签。trust：调用方已经确认这是人在说话（比如先用 /v1/tag 判过），
    就不再拿 SenseVoice 当裁判——它在又轻又远的声音上常常什么都听不出来，会把 Qwen3 转对的也否掉。"""
    dur, t, flags = len(x) / sr, time.time(), []
    f = run(fast(lang), x, sr)
    ftext = re.sub(r"<\|[^|]*\|>", "", f.text).strip().translate(T2S)
    o = {"lang": tag(f.lang), "emotion": tag(getattr(f, "emotion", "")), "event": tag(getattr(f, "event", ""))}
    use = "fast"
    if engine == "fast":
        text = ftext
    elif engine == "auto" and dur < SHORT_S:
        text = ftext; flags.append("short")
    elif engine == "auto" and not ftext and not trust:
        text = ""; flags.append("no_speech")           # SenseVoice 什么都没听出来：多半不是人话，不让 Qwen3 去编
    else:
        raw = run(accurate(), x, sr).text
        raw = re.sub(r"^\s*language\s+\w+\s*(?=<\|?asr_text\|?>)", "", raw)                  # Qwen3 原始输出的开头「language Chinese<asr_text>」偶尔会漏出来
        raw = re.sub(r"<\|?[A-Za-z_]{1,24}\|?>", "", raw).strip()
        if re.fullmatch(r"language(\s+\w+)?", raw):                                           # 只剩这个记号：等于什么都没听出来
            raw = ""
        text = collapse_repeats(script_guard(raw.translate(T2S))); use = "accurate"
        if text != raw.translate(T2S):
            flags.append("cleaned")
        if not text:
            text, use = ftext, "fast"; flags.append("fallback")
        elif ftext and not trust and count(text) > 2 * count(ftext) + 6:
            text, use = ftext, "fast"; flags.append("runaway")       # 比另一个模型长出一倍多：多半在编
    agree = round(difflib.SequenceMatcher(None, bare(text), bare(ftext)).ratio(), 2) if use == "accurate" and ftext else None
    if agree is not None and agree < 0.5:
        flags.append("low_agree")
    o.update(text=text, engine=use, duration=round(dur, 2), ms=int((time.time() - t) * 1000), agree=agree, flags=flags)
    if use == "accurate":
        o["alt"] = ftext
    return o

def split(x, sr):
    """长声音按停顿切开，回 [(开始秒, 样本)]。"""
    if len(x) / sr <= LONG_S:
        return [(0.0, x)]
    if sr != 16000:
        x = np.interp(np.arange(0, len(x), sr / 16000), np.arange(len(x)), x).astype(np.float32); sr = 16000
    c = sherpa_onnx.VadModelConfig(); c.silero_vad.model = f"{M}/silero_vad.onnx"; c.silero_vad.threshold = 0.5
    c.silero_vad.min_silence_duration = 0.7; c.silero_vad.min_speech_duration = 0.25; c.silero_vad.max_speech_duration = LONG_S; c.sample_rate = sr
    v, out = sherpa_onnx.VoiceActivityDetector(c, buffer_size_in_seconds=LONG_S * 3), []
    def pop():
        while not v.empty():
            out.append((v.front.start / sr, np.array(v.front.samples, np.float32))); v.pop()
    for i in range(0, len(x) // 512 * 512, 512):
        v.accept_waveform(x[i:i + 512]); pop()
    v.flush(); pop()
    return out

def work(x, sr, engine, lang, speakers=False, only=None, trust=False, denoise=False):
    if speakers or denoise:
        x, sr = to16k(x, sr), 16000
    if denoise:
        x = np.asarray(denoiser().run(x, 16000).samples, np.float32)
    t, parts, segs = time.time(), split(x, sr), []
    psr = sr if len(parts) == 1 and parts[0][1] is x else 16000
    for pi, (start, smp) in enumerate(parts):
        if not speakers:
            o = one(smp, psr, engine, lang, trust); o["start"] = round(start, 2); o["end"] = round(start + o["duration"], 2); segs.append(o)
            continue
        for a, b, spk, e in speaker_runs(smp):
            o = one(smp[int(a * 16000):int(b * 16000)], 16000, engine, lang, trust)
            o["start"], o["end"], o["spk"] = round(start + a, 2), round(start + b, 2), pi * 100 + spk
            o["speaker"], o["score"] = who(e, only)
            segs.append(o)
    main = max(segs, key=lambda s: s["duration"]) if segs else {}
    joined = "".join(s["text"] if re.search(r"[㐀-鿿]$", s["text"]) or not s["text"] else s["text"] + " " for s in segs).strip()
    used = sorted({s["engine"] for s in segs})
    r = {"text": joined, "lang": main.get("lang"), "duration": round(len(x) / sr, 2), "ms": int((time.time() - t) * 1000),
         "engine": used[0] if len(used) == 1 else "mixed", "emotion": main.get("emotion"), "event": main.get("event"),
         "agree": min((s["agree"] for s in segs if s["agree"] is not None), default=None), "flags": sorted({f for s in segs for f in s["flags"]})}
    if len(segs) == 1 and "alt" in segs[0]:
        r["alt"] = segs[0]["alt"]
    if len(segs) > 1 or speakers:
        r["segments"] = segs
    return r

async def transcribe(x, sr, engine="auto", lang="auto", speakers=False, only=None, trust=False, denoise=False):
    engine = engine if engine in ("auto", "accurate", "fast") else "auto"
    async with LOCK:
        r = await asyncio.get_running_loop().run_in_executor(None, work, x, sr, engine, lang, speakers, only, trust, denoise)
    STATS["requests"] += 1; STATS["audio_s"] += r["duration"]; STATS["busy_ms"] += r["ms"]
    for s in r.get("segments", [r]):
        STATS["by"][s["engine"]] = STATS["by"].get(s["engine"], 0) + 1
    for f in r["flags"]:
        STATS["flags"][f] = STATS["flags"].get(f, 0) + 1
    return r

# ---------- 读声音 ----------
def pcm16(b):
    return np.frombuffer(b[:len(b) // 2 * 2], np.int16).astype(np.float32) / 32768

def any_audio(b):
    if b[:4] == b"RIFF":
        try:
            w = wave.open(io.BytesIO(b)); x = pcm16(w.readframes(w.getnframes()))
            if w.getnchannels() > 1:
                x = x.reshape(-1, w.getnchannels()).mean(1)
            return x, w.getframerate()
        except Exception:
            pass
    p = subprocess.run(["/opt/homebrew/bin/ffmpeg", "-v", "error", "-i", "pipe:0", "-f", "s16le", "-ac", "1", "-ar", "16000", "pipe:1"], input=b, capture_output=True)
    if p.returncode:
        raise web.HTTPBadRequest(text="读不了这个声音文件")
    return pcm16(p.stdout), 16000

# ---------- 接口 ----------
@web.middleware
async def auth(req, handler):
    local = req.remote in ("127.0.0.1", "::1")
    if req.path != "/health" and not local and not (TOKEN and (req.headers.get("Authorization") == f"Bearer {TOKEN}" or req.query.get("token") == TOKEN)):
        return web.json_response({"error": "unauthorized"}, status=401)
    return await handler(req)

dumps = lambda o: json.dumps(o, ensure_ascii=False)

async def health(req):
    return web.json_response(dumps=dumps, data={"ok": True, "service": "asr", "version": VERSION,
        "engines": {"accurate": {"model": "qwen3-asr-0.6b-int8", "loaded": "acc" in _R}, "fast": {"model": "sense-voice-small-int8", "loaded": True}},
        "speakers": sorted(KNOWN), "short_s": SHORT_S, "long_s": LONG_S, "uptime_s": int(time.time() - STATS["started"]), **{k: v for k, v in STATS.items() if k != "started"}})

async def http_transcribe(req):
    b, q = await req.read(), req.query
    if not b:
        return web.json_response({"error": "空的"}, status=400)
    x, sr = (pcm16(b), int(q.get("sr", 16000))) if req.content_type == "application/octet-stream" else any_audio(b)
    return web.json_response(dumps=dumps, data=await transcribe(x, sr, q.get("engine", "auto"), q.get("language", "auto"), q.get("speakers") == "1", q.get("who"), q.get("trust") == "1", q.get("denoise") == "1"))

def body_audio(req, b):
    x, sr = (pcm16(b), int(req.query.get("sr", 16000))) if req.content_type == "application/octet-stream" else any_audio(b)
    return to16k(x, sr)

def public(name):
    o = KNOWN[name]
    return {"name": name, "samples": o["samples"], "seconds": round(o["seconds"], 1), "updated": o["updated"]}

async def spk_list(req):
    return web.json_response(dumps=dumps, data={"speakers": [public(n) for n in sorted(KNOWN)], "match": SPK_MATCH})

async def spk_add(req):
    name = req.match_info["name"]
    if not re.fullmatch(r"[a-z0-9_-]{1,32}", name) or name == "identify":
        return web.json_response({"error": "名字只能用小写字母、数字、- 和 _"}, status=400)
    x = body_audio(req, await req.read())
    async with LOCK:
        sp = await asyncio.get_running_loop().run_in_executor(None, speech_only, x)
        e = await asyncio.get_running_loop().run_in_executor(None, embed, sp)
    secs = len(sp) / 16000
    if e is None or secs < 2:
        return web.json_response(dumps=dumps, data={"error": "人声太少了（不到 2 秒），再多说几句", "speech_s": round(secs, 1)}, status=400)
    old = None if req.query.get("replace") == "1" else KNOWN.get(name)
    match = round(float(old["vec"] @ e), 3) if old else None
    v = e * secs + (old["vec"] * old["seconds"] if old else 0)
    KNOWN[name] = {"vec": (v / np.linalg.norm(v)).astype(np.float32), "samples": (old["samples"] if old else 0) + 1,
                   "seconds": (old["seconds"] if old else 0) + secs, "updated": int(time.time())}
    save_known(name); log(f"教了一份 {name} 的声音：{secs:.1f}s，和原来的像 {match}")
    return web.json_response(dumps=dumps, data={**public(name), "added_s": round(secs, 1), "match": match})

async def spk_del(req):
    name = req.match_info["name"]
    if KNOWN.pop(name, None) is None:
        return web.json_response({"error": "没有这个人"}, status=404)
    os.remove(os.path.join(SPK_DIR, name + ".json")); log(f"忘掉了 {name} 的声音")
    return web.json_response({"ok": True})

async def spk_identify(req):
    x = body_audio(req, await req.read())
    async with LOCK:
        e = await asyncio.get_running_loop().run_in_executor(None, embed, x)
    name, score = who(e, req.query.get("who"))
    return web.json_response(dumps=dumps, data={"speaker": name, "score": score, "duration": round(len(x) / 16000, 2)})

def check_work(x):
    t = time.time(); x = to_level(x)
    text = run(checker(), x, 16000).text.strip().translate(T2S)
    return {"text": text, "duration": round(len(x) / 16000, 2), "ms": int((time.time() - t) * 1000), "engine": "fire-red-asr-large"}

def to_level(x, target=0.06, top=40.0):
    """把音量拉到正常大小（按平均响度，最多 40 倍）。"""
    rms = float(np.sqrt(np.mean(np.square(x)))) if len(x) else 0.0
    return np.clip(x * min(top, max(1.0, target / max(rms, 1e-6))), -1, 1).astype(np.float32)

async def http_check(req):
    if not os.path.isdir(f"{M}/fire-red-asr-large"):            # 复核模型是可选的（scripts/models.sh --with-checker）
        return web.json_response({"error": "checker model not installed"}, status=404)
    x = body_audio(req, await req.read())
    if len(x) < 3200:
        return web.json_response({"error": "太短了"}, status=400)
    if len(x) > 45 * 16000:
        return web.json_response({"error": "太长了（最多 45 秒）"}, status=400)
    async with LOCK:
        r = await asyncio.get_running_loop().run_in_executor(None, check_work, x)
    STATS["checks"] = STATS.get("checks", 0) + 1
    return web.json_response(dumps=dumps, data=r)

TAG_LOCK = asyncio.Lock()                              # 和转写分开排队：转写要几秒，这个只要几十毫秒
async def http_tag(req):
    x = body_audio(req, await req.read())
    if len(x) < 1600:
        return web.json_response({"error": "太短了"}, status=400)
    async with TAG_LOCK:
        r = await asyncio.get_running_loop().run_in_executor(None, sound, x)
    STATS["tags"] = STATS.get("tags", 0) + 1
    return web.json_response(dumps=dumps, data=r)

async def openai(req):
    form = await req.post()
    if "file" not in form:
        return web.json_response({"error": {"message": "需要 file"}}, status=400)
    x, sr = any_audio(form["file"].file.read())
    model = str(form.get("model") or "auto").lower()
    r = await transcribe(x, sr, "fast" if "sense" in model else "accurate" if "qwen" in model else "auto", form.get("language") or "auto")
    fmt = form.get("response_format") or "json"
    if fmt == "text":
        return web.Response(text=r["text"])
    if fmt == "verbose_json":
        segs = r.get("segments") or [{"start": 0, "end": r["duration"], "text": r["text"]}]
        return web.json_response(dumps=dumps, data={"task": "transcribe", "language": r["lang"], "duration": r["duration"], "text": r["text"],
                                                    "segments": [{"id": i, "start": s["start"], "end": s["end"], "text": s["text"]} for i, s in enumerate(segs)]})
    return web.json_response(dumps=dumps, data={"text": r["text"]})

if __name__ == "__main__":
    fast(); load_known(); tagger()
    app = web.Application(middlewares=[auth], client_max_size=200 * 1024 * 1024)
    app.cleanup_ctx.append(unload_when_idle)
    app.add_routes([web.get("/health", health), web.post("/v1/transcribe", http_transcribe), web.post("/v1/audio/transcriptions", openai),
                    web.get("/v1/speakers", spk_list), web.post("/v1/speakers/identify", spk_identify), web.post("/v1/tag", http_tag), web.post("/v1/check", http_check),
                    web.post("/v1/speakers/{name}", spk_add), web.delete("/v1/speakers/{name}", spk_del)])
    log(f"asr {VERSION} 在 {HOST}:{PORT}")
    web.run_app(app, host=HOST, port=PORT, print=None)
