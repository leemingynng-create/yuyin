# Third-party components

Yuyin's own code is MIT-licensed (see LICENSE). It builds on, bundles or downloads the following; each keeps its own license — check the linked source before redistributing.

| Component | Where | Source | License |
|---|---|---|---|
| Omi "Friend" firmware v1.0.4 (base of `firmware/` patch and the prebuilt images) | `firmware/` | https://github.com/BasedHardware/omi | MIT |
| Omi DevKit hardware design (case, board choice) | referenced in `hardware/` | https://github.com/BasedHardware/omi | MIT |
| sherpa-onnx runtime | pip dependency | https://github.com/k2-fsa/sherpa-onnx | Apache-2.0 |
| Qwen3-ASR 0.6B (ONNX export) | downloaded by `scripts/models.sh` | https://github.com/QwenLM/Qwen3-ASR | see upstream |
| SenseVoice Small | downloaded | https://github.com/FunAudioLLM/SenseVoice | see upstream |
| Silero VAD | downloaded | https://github.com/snakers4/silero-vad | MIT |
| pyannote segmentation 3.0 | downloaded | https://huggingface.co/pyannote/segmentation-3.0 | MIT |
| 3D-Speaker ERes2Net (speaker embedding) | downloaded | https://github.com/modelscope/3D-Speaker | see upstream |
| Zipformer audio tagging (AudioSet) | downloaded | https://github.com/k2-fsa/sherpa-onnx/releases/tag/audio-tagging-models | see upstream |
| GTCRN speech enhancement | downloaded | https://github.com/Xiaobin-Rong/gtcrn | see upstream |
| FireRedASR (optional checker) | downloaded with `--with-checker` | https://github.com/FireRedTeam/FireRedASR | see upstream |
| wavesurfer.js 8.1.1 | `server/admin/vendor/` | https://github.com/katspaugh/wavesurfer.js | BSD-3-Clause (license file included) |
| FullCalendar 6.1.22 | `server/admin/vendor/` | https://github.com/fullcalendar/fullcalendar | MIT (license file included) |
