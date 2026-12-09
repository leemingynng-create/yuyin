# 第三方代码（原样，未改）

| 文件 | 来源 | 许可 |
|---|---|---|
| `fullcalendar-6.1.22.min.js` | npm `fullcalendar@6.1.22` 的 `index.global.min.js`（含 core、interaction、timegrid…，样式由脚本自己插入） | MIT（`fullcalendar-LICENSE.txt`） |
| `wavesurfer-8.1.1.min.js` | npm `wavesurfer.js@8.1.1` 的 `dist/wavesurfer.min.js`（全局变量 `WaveSurfer`） | BSD-3-Clause（`wavesurfer-LICENSE.txt`） |

2026-11-28 用 `npm pack` 下载（npm 校验过完整性）。FullCalendar 7 换成了单独的主题样式表，没用；6.1.22 是 6 的最新维护版。
升级：换文件、改文件名里的版本号，再改 `index.html` 里的引用。
