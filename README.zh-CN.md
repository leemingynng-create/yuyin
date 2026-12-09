# 余音 Yuyin

**自己托管的 AI 记忆吊坠：你的声音不出家门。**

[English](README.md)

<p align="center">
  <img src="docs/media/demo-zh.gif" width="240" alt="余音 iPhone App：设备、今日、总结、设置四栏">
  <img src="docs/media/zh-today.jpg" width="240" alt="今日：叙事时间流，带一句原话、做得好和可改进">
  <img src="docs/media/zh-summary.jpg" width="240" alt="总结：最多三条洞察，灵感不收藏就清走">
</p>
<p align="center"><sub>App 自带的演示数据。人和事都是编的，不是真实录音。</sub></p>

余音把一个小小的开源硬件吊坠变成全天的个人记录器：吊坠听，iPhone 把声音转给**你自己的电脑**，电脑在本地转成文字、认出哪句是你说的，再（可选）请 AI 把这一天整理成几句话——做了什么、哪里压力大、哪里做得好、你随口说出的想法。

- **本地优先**：转写、认人、声音分类都在你的 Mac / Linux 上跑（Qwen3-ASR + SenseVoice，基于 [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx)），不用任何云账号。
- **AI 可选、自己选**：不用；用自己的 Claude API key；用本机已登录的 Claude Code；或任何 OpenAI 兼容接口（包括本机 Ollama，完全离线）。
- **加密吊坠**：固件加了蓝牙 LE Secure Connections 和「一个吊坠只认一台手机」，旁边的人连不上、偷听不到。
- **中英双语**：App 跟随 iPhone 语言（简体中文 / English）；服务端 AI 写的文字用你选的语言。

| 设备 | 今日 | 总结 | 设置 |
|---|---|---|---|
| 3D 吊坠、续航、今日脉搏曲线、14 天专注窗口 | 叙事时间流：发生了什么、原话、做得好 / 可改进、诚实留白 | 最多 3 条洞察；灵感 48 小时不收藏就清走；问 AI | 全链路观测台、打捞池、数据来源、声纹、引擎 |

## 怎么连起来

```
 吊坠 ──蓝牙（加密的 Opus 声音）──▶ iPhone App ──HTTP(S)──▶ 你家里的电脑
 (XIAO nRF52840)                   排队、上传、位置、         server/ 解码 · 切句 · 存库 · 接口 · 数据后台
                                   Apple Watch 心率           asr/    Qwen3-ASR · SenseVoice · 认人 · 声音类型
                                                              （可选）AI 写总结
```

## 三步装好

需要：一台一直开着的 Mac（推荐 Apple 芯片）或 Linux、iPhone（iOS 17+）、Xcode、吊坠硬件。

**1. 家里的电脑**（一条命令，约 10 分钟，第一次下载约 1.3 GB 模型）

```sh
git clone https://github.com/leemingynng-create/yuyin && cd yuyin
./setup.sh
```

全新的 Debian / Ubuntu 先装这几样：`sudo apt install -y git python3-venv libopus0 bzip2 curl`。

它会问几个问题（语言、数据放哪、用不用 AI），装好两个后台服务，最后打印一个**配对二维码**。

**2. iPhone App**（用你自己的 Apple ID 编译，免费的也行）

```sh
cd app/ios && ./configure.sh     # 自动找到你的开发者团队，写好私人配置，打开 Xcode
```

在 Xcode 顶上选你的 iPhone，按 ▶。然后用 iPhone 相机扫第 1 步的二维码 →「在余音中打开」，完成。

**3. 吊坠**：买或自己拼一个 Omi DevKit 1（Seeed XIAO nRF52840 Sense + 小锂电池 + 外壳），刷 `firmware/prebuilt/yuyin-1.0.4-yy3.uf2`。看 [hardware/](hardware/README.md) 和 [firmware/](firmware/README.md)。打开 App 会自动找到吊坠，iOS 弹一次配对框。

还没有吊坠？打开 App，在「今日」长按标题 1 秒看演示数据；或者用 `tools/phone_sim.py --wav 录音.wav` 把一段录音喂给服务端。

## AI 怎么选

`./setup.sh` 时选，存在 `server/.env`（不会进仓库）：

| `YUYIN_LLM_PROVIDER` | 要准备 | 说明 |
|---|---|---|
| `none`（默认） | 无 | 有转写、时间线、认人、覆盖；没有总结 / 灵感 / 洞察 |
| `anthropic` | `ANTHROPIC_API_KEY` | Claude API，模型 `YUYIN_LLM_MODEL`（默认 `claude-opus-5-5`） |
| `claude-cli` | 本机装好并登录 Claude Code | 用 `claude -p`，走你已有的订阅 |
| `openai` | `YUYIN_LLM_URL`、`YUYIN_LLM_KEY`、`YUYIN_LLM_MODEL` | 任何 OpenAI 兼容接口：OpenAI、DeepSeek，或本机 Ollama（完全离线） |

发给 AI 的只有**结束了的段落的文字**，声音本身从不离开你的电脑。

## 出门在外

手机一直在录，连得上家里时再传。想在外面也能传：给服务端套一层 [Tailscale](https://tailscale.com) 或 [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/)，然后
`.venv/bin/python server/yuyin_server.py pair https://你的地址` 再扫一次（App 记着一张地址表，哪个通用哪个）。

## 隐私和安全

- 声音、文字、位置、心率都在你的数据文件夹（默认 `~/yuyin-data`，权限 700）。原始声音默认留 30 天后删除（设置 → 原始声音留多久）。
- 每个接口都要这台手机自己的钥匙（一次性配对码换取，可以作废）。数据后台的密码只存加盐的 scrypt 哈希。
- 密钥只放在不进仓库的文件里：`server/.env`、`app/ios/Config.xcconfig`、数据文件夹。
- **录别人说话，在你所在的地方可能需要对方同意。** 请负责任地使用；余音是为记住你自己的一天做的。

发现安全问题请看 [SECURITY.md](SECURITY.md)。

## 目录

| 路径 | 是什么 |
|---|---|
| `setup.sh`、`scripts/` | 一条命令装服务端、下载模型 |
| `server/` | 家里这一端（`yuyin_server.py`，Python/aiohttp）+ 数据后台网页（`admin/`） |
| `asr/` | 本地语音服务（sherpa-onnx：Qwen3-ASR、SenseVoice、认人、声音类型） |
| `app/ios/` | iPhone App（SwiftUI，iOS 17，XcodeGen 生成工程） |
| `firmware/` | 吊坠固件：在 Omi Friend v1.0.4 上的补丁 + 编好的镜像 |
| `hardware/` | 物料和组装说明 |
| `tools/` | `phone_sim.py`（假装是手机）、`ble_dfu.py`（蓝牙刷固件） |

## 致谢

基于 [Omi](https://github.com/BasedHardware/omi) DevKit 的硬件和固件（MIT）、[sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx)（Apache-2.0），以及 Qwen3-ASR、SenseVoice、Silero VAD、pyannote、3D-Speaker 等模型，见 [NOTICE.md](NOTICE.md)。

## 许可

[MIT](LICENSE) © 2026 Mingyang
