# KeyGrow

<img align="right" width="128" src="assets/KeyGrow.png" alt="KeyGrow 图标">

一款原生、离线的 macOS 打字练习应用。以 Monkeytype 的专注体验为基础，根据近期单键错误和击键间隔，逐步增加弱键相关词汇。

## 功能

- 智能 / 自由练习，60 / 120 秒时长与同步设置。
- 可选大小写、数字和符号；错字显示、逐键退格和错误提示音。
- 打字机、MX Blue、Cherry Brown / Red、Topre 五种真实采样音效。
- WPM、Raw、准确率、稳定性、逐秒速度、逐场与逐键趋势。
- 五秒无输入、切换页面或切出应用时自动暂停，输入后继续。
- 浅色 / 深色外观、可收起侧栏，以及完整的 macOS 应用图标。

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
