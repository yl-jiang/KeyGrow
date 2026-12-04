<div align="center">
  <img width="112" src="assets/KeyGrow.png" alt="KeyGrow 图标">
  <h1>KeyGrow</h1>
  <p><strong>记录进步，也安排下一次练习。</strong></p>
  <p>一款原生 macOS 打字练习应用。<br>以 Monkeytype 的专注体验为基础，把近期表现转化为下一轮练习。</p>
  <p><a href="https://github.com/yl-jiang/KeyGrow/releases/latest"><strong>下载最新 Release</strong></a></p>
</div>

<br>

<img width="100%" src="assets/practice.png" alt="KeyGrow LLM 练习页：连贯英文短文、轻量设置和实时状态">

<p align="center"><sub>没有多余面板。模式、时长和字符类型都收在轻量设置栏中，视线始终留在文字上。截图使用演示数据。</sub></p>

## 智能练习，而不只是统计

KeyGrow 使用最近 50 场滑动窗口和 10 场半衰期指数衰减，汇总单键错误与击键间隔，越久远的记录贡献越低，但窗口内不会突然失去贡献。目标词占比从 10% 开始，根据连续表现逐步提高，不让训练难度突然跳变。

智能练习可选择本地算法或 LLM。LLM 模式复用同一套训练计划，结合历史趋势和本次 WPM、Raw、准确率、稳定性、逐键表现，生成符合字符选项的连贯英文短文；结算后还会生成表现总结、具体改进建议和下一场重点。生成过程可取消、重试或明确切回算法。

算法与 LLM 共用同一设置区域，选中 LLM 后才展开 Base URL、Model Name、API Key 和连通性测试。支持 OpenAI 兼容服务；DeepSeek 请求会自动关闭思考模式，避免最终内容为空或结构化输出被截断。

<img width="100%" src="assets/settings.png" alt="设置页：选择 LLM 后在智能练习区域展开服务配置和连通性测试">

<p align="center"><sub>Provider 配置只在需要时出现。API Key 只保存在 macOS 钥匙串中。</sub></p>

<img width="100%" src="assets/result.png" alt="练习结算：真实指标、LLM 训练建议、弱键卡片与下一轮计划">

- 错字逐键显示，退格逐键修正，历史错误不会被回滚抹去。
- 结算页同时呈现 WPM、Raw、准确率、稳定性与逐秒速度。
- 弱键包含错误次数和击键间隔；下一轮建议说明目标字符、难度与训练占比。
- LLM 模式下异步生成中文训练建议，失败可单独重试，不阻塞结算或下一场练习；长建议与多条建议均完整滚动展示。

## 看见每一场的变化

<img width="100%" src="assets/stats.png" alt="统计页：一年练习日历、趋势摘要、错误分布与自适应场次卡片">

累计指标、最近趋势和逐键历史都保存在本机。最近趋势按场次等距排列，纵轴随数据区间缩放，悬停可查看日期、WPM、Raw、准确率与击键详情。练习日历默认展示以今天结尾的一年，方格与间距随窗口等比例缩放。选择日期可查看当日汇总、趋势和错误分布，并通过卡片打开完整场次详情。

## 功能细节

- 智能 / 自由练习，时 / 分 / 秒自定义时长（最少 60 秒），练习页与设置页同步；滚轮支持拖动、滚动、点击和键盘微调，单位固定。
- 智能内容可选算法或 LLM；API Key 保存在 macOS 钥匙串，支持取消、失败重试和同文重试零额外请求。
- 可选大小写、数字和符号，LLM 输出会校验字符范围、长度和目标字符。
- 打字机、MX Blue、Cherry Brown / Red、Topre 五种真实采样音效，以及五种独立错误提示音；支持重复点击试听并保留最近选择。
- 五秒无输入、切换页面或切出应用时自动暂停，输入后继续。
- 浅色 / 深色外观、可收起侧栏、原生 macOS 应用图标。

## 构建

需要 macOS 14+、Xcode 及 Swift 6 工具链，无第三方运行依赖。

```bash
git clone https://github.com/yl-jiang/KeyGrow.git
cd KeyGrow
make app
open dist/KeyGrow.app
```

开发时也可运行 `make build` 或 `make run`。Makefile 使用完整 Xcode 的 `DEVELOPER_DIR`，不修改系统的 `xcode-select`。

## 快捷键

- 结算页 `N`：确认后进入下一场；`R`：确认后同文重试。确认框中 `←` / `→` 选择，`Return` 执行，`Esc` 取消。
- 练习页 `Cmd + R`：重新生成练习。
- `Ctrl + Cmd + S`：收起或展开侧栏。
- `Cmd + ,`：打开应用内设置页。

## 隐私与许可

练习记录仅保存在本机，原始击键流只在内存中使用，不申请全局键盘权限。默认算法模式不联网；选择 LLM 后，连通性测试和短文生成会访问所配置服务，并发送近期聚合指标、本次成绩、逐键汇总和训练计划，不发送原始击键流或历史练习正文。API Key 仅保存在 macOS 钥匙串。HTTP 会明文传输数据，远程服务应使用 HTTPS。

代码采用 [MIT License](LICENSE)。打包音效的 CC0 / MIT 来源和许可说明见 [THIRD_PARTY_NOTICES.md](Sources/KeyGrow/Resources/Sounds/THIRD_PARTY_NOTICES.md)。
