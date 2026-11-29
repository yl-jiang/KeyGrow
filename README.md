<div align="center">
  <img width="112" src="assets/KeyGrow.png" alt="KeyGrow 图标">
  <h1>KeyGrow</h1>
  <p><strong>记录进步，也安排下一次练习。</strong></p>
  <p>一款原生、离线的 macOS 打字练习应用。<br>以 Monkeytype 的专注体验为基础，把近期表现转化为下一轮练习。</p>
  <p><a href="https://github.com/yl-jiang/KeyGrow/releases/latest"><strong>下载最新 Release</strong></a></p>
</div>

<br>

<img width="100%" src="assets/practice.png" alt="KeyGrow 练习页：居中的等宽文本、轻量设置和实时状态">

<p align="center"><sub>没有多余面板。模式、时长和字符类型都收在轻量设置栏中，视线始终留在文字上。截图使用演示数据。</sub></p>

## 智能练习，而不只是统计

KeyGrow 会汇总最近五场的单键错误与击键间隔，用递增权重找出当前更需要巩固的字符。目标词占比从 10% 开始，根据连续表现逐步提高，不让训练难度突然跳变。

<img width="100%" src="assets/result.png" alt="练习结算：WPM、准确率、速度曲线、弱键卡片与下一轮建议">

- 错字逐键显示，退格逐键修正，历史错误不会被回滚抹去。
- 结算页同时呈现 WPM、Raw、准确率、稳定性与逐秒速度。
- 弱键包含错误次数和击键间隔；下一轮建议说明目标字符、难度与训练占比。

## 看见每一场的变化

<img width="100%" src="assets/stats.png" alt="统计页：累计指标、速度与准确率趋势、逐场练习记录">

累计场次、有效时长、最近 WPM、平均准确率、逐场详情和单键跨场趋势都保存在本机，打开应用即可继续追踪。

## 功能细节

- 智能 / 自由练习，60 / 120 秒时长与同步设置。
- 可选大小写、数字和符号。
- 打字机、MX Blue、Cherry Brown / Red、Topre 五种真实采样音效，以及独立错误提示音。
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

- 结算页 `N`：下一场；`R`：同文重试。
- 练习页 `Cmd + R`：重新生成练习。
- `Ctrl + Cmd + S`：收起或展开侧栏。

## 隐私与许可

所有练习记录仅保存在本机，不联网，不申请全局键盘权限。原始击键流只在内存中使用。

代码采用 [MIT License](LICENSE)。打包音效的 CC0 / MIT 来源和许可说明见 [THIRD_PARTY_NOTICES.md](Sources/KeyGrow/Resources/Sounds/THIRD_PARTY_NOTICES.md)。

当前开发状态见 [PROGRESS.md](PROGRESS.md)。
