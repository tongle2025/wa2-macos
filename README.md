# WHITE ALBUM2 — macOS Apple Silicon 原生静态重编译移植工程

基于 [`dorakyuraduang/whitealbum2-Android`](https://github.com/dorakyuraduang/whitealbum2-Android)（上游基线 **`r0.2.129`**，MIT 许可）静态重编译框架，将《WHITE ALBUM2》（2011 IC+CC Set v1.01 + CK-GAL v2.01 简体中文汉化版）移植为 **Apple Silicon（ARM64）原生 macOS 程序**，100% 保留原版引擎逻辑、画面与字库，并提供 macOS 原生体验适配：
- **Apple Silicon 原生运行**：无需 CrossOver / Wine / Rosetta，原生 60 FPS，兼容原版 Windows 存档（`save_*.sav`）
- **sRGB 精确色彩管理**：通过 AppKit 显式声明 `NSColorSpace.sRGBColorSpace` 与 `CAMetalLayer` `kCGColorSpaceSRGB`，在广色域显示器（如 Display P3）上保持准确色彩还原
- **原生 macOS 顶部菜单栏**：精简保留 **`画面设置`**（分辨率切换 / 原生全屏）与 **`系统 → 回到主界面`**，全屏时不清空菜单栏
- **统一 macOS 原生全屏**：窗口绿灯按钮、菜单栏、`Ctrl+Cmd+F` 与游戏内 `OPTION 1 → 全屏模式 / 窗口模式` 全部统一为 macOS 原生独立空间全屏，光标移至顶部可唤出菜单栏，无辅助弹窗报错、无二次模糊

## 免责声明

- 本仓库**仅提供移植工程源码与构建脚本**，**不包含**任何受版权保护的原版游戏文件（`WA2_chs.exe`、`*.pak`、`*.sav` 等）、官方美术图标（`packaging/AppIcon.icns`）、用户存档或由游戏可执行文件静态重编译生成的派生产物（`engine/generated/`）。
- 本项目仅供合法持有正版游戏的用户自行在本地重编译与运行使用，请勿将原版游戏资产或重编译生成代码分发至公开仓库。

## 新设备快速重建

### 1. 安装编译依赖（Homebrew）
```bash
brew install cmake sdl2 ffmpeg
```

### 2. 静态重编译本地持有的 `WA2_chs.exe`
将正版/自备的 `WA2_chs.exe` 放入 `input/WA2_chs.exe`（或在命令参数中指定路径），运行：
```bash
./scripts/lift_wa2.sh /path/to/WA2_chs.exe
```
脚本会自动拉取 `zydis`、编译 macOS ARM64 原生 `winrecomp`、生成 D3D9 ABI 头文件，并完成全部 140,006 条指令的静态重编译（输出到 `engine/generated/`）。

### 3. 编译并打包 `/Applications/WHITE ALBUM2.app`
```bash
./scripts/build_app.sh
```
- **自定义应用图标（可选）**：本仓库默认不包含任何游戏图标。如需为打包后的 `.app` 添加自定义图标，请自行准备并放置 `packaging/AppIcon.icns`（已被 `.gitignore` 忽略），再运行 `./scripts/build_app.sh` 即可自动打包进应用。

### 4. 放入本地持有的游戏数据与存档
- 将原版游戏运行所需文件（`*.pak` / `*.PAK`、`IC/`、`grp/`、`mv000.ass`、`system.ini`、`d3d.ini`）放入：
  `/Applications/WHITE ALBUM2.app/Contents/Resources/game/`
- **独立存档目录**：
  `~/Library/Application Support/WHITE ALBUM2/`（与 Windows `Documents\Leaf\WHITE ALBUM2\*.sav` 互通；启动器 `packaging/launch` 通过原生 `--save-dir` 参数挂载外部存档目录，重新打包覆盖 `.app` 不会丢失存档）。

## Special Contents（独立 macOS 应用）

本仓库同样支持将《WHITE ALBUM2 Special Contents》（简体中文版 `WA2_Special_cn.exe`）构建为独立的 Apple Silicon 原生应用 `/Applications/WHITE ALBUM2 Special Contents.app`，与本体完全隔离（独立资源目录、独立存档目录、独立签名与菜单标题）。

### 1. 准备本地自备文件与一次性 Lift 依赖
- **自备文件**：正版/自备的 `WA2_Special_cn.exe`、Special Contents 运行时资源包（`gcn.pak`、`script_cn.pak`、`fon.pak`、`BGM.PAK`、`SE.PAK`、`VOICE.PAK`、`bak.pak`、`char.pak`、`grp.pak`、`script.pak`、`fnt.pak`、`mv000.pak`、`patch.pak` 等；可选 `script_cn2.pak` 与广播剧外置字幕三件套 `subtext.dat`/`subfont.tga`/`songfont.tga`）。
- **前置要求**：已先完成本体 `./scripts/lift_wa2.sh`；并安装 Homebrew Python 3.11+、JDK 21 与 Ghidra Headless（首次静态重编译用于恢复回调与 CRT 跳转表，生成完毕后运行期不再依赖）。

### 2. 静态重编译并打包独立 `.app`
```bash
./scripts/lift_sc.sh /path/to/WA2_Special_cn.exe
./scripts/build_sc_app.sh
```
- 可选图标：如需自定义图标，可自行放置 `packaging/AppIcon_sc.icns`（已被 `.gitignore` 忽略），再运行 `./scripts/build_sc_app.sh`。

### 3. 放入 SC 游戏资源与存档
- 将 SC 运行时 `*.pak` / `*.PAK`（以及可选的 `subtext.dat`、`subfont.tga`、`songfont.tga`）放入：
  `/Applications/WHITE ALBUM2 Special Contents.app/Contents/Resources/game/`
  （请勿与本体同名 PAK 混放，也不要放入 `.exe`；启动器 `packaging/launch_sc` 会自动检测字幕三件套是否齐全并决定是否启用广播剧字幕。）
- **独立存档目录**：
  `~/Library/Application Support/WHITE ALBUM2 Special Contents/Documents/Leaf/WHITE ALBUM2 Special Contents/`（与 Windows 存档互通，与本体存档严格隔离）。

## 上游与第三方组件署名

本项目基于 [`dorakyuraduang/whitealbum2-Android`](https://github.com/dorakyuraduang/whitealbum2-Android) @ `r0.2.129`（MIT 许可），并保留上游 `engine/` 内的原始许可证与第三方声明。主要依赖及第三方组件包括：

- **whitealbum2-Android (`r0.2.129`)** — MIT License（见 [`engine/LICENSE`](./engine/LICENSE)）
- **WindowsRecompTool (`winrecomp`)** — MIT License（见 [`engine/tools/WindowsRecompTool-main/LICENSE`](./engine/tools/WindowsRecompTool-main/LICENSE)）
- **MojoShader & MojoShader Assembler** — zlib License（见 [`engine/tools/mojoshader-main/LICENSE.txt`](./engine/tools/mojoshader-main/LICENSE.txt)）
- **SDL2** — zlib License（macOS 端通过 Homebrew 动态链接）
- **FFmpeg** — LGPL-2.1-or-later（macOS 端通过 Homebrew 动态链接）
- **stb_vorbis** — MIT / Public Domain（见 [`engine/third_party/stb/stb_vorbis.c`](./engine/third_party/stb/stb_vorbis.c)）
- **Zydis** — MIT License（构建时由 `scripts/lift_wa2.sh` 按需拉取，不随仓库分发）

完整的第三方组件清单与许可证要求请查阅 [`engine/THIRD_PARTY_NOTICES.md`](./engine/THIRD_PARTY_NOTICES.md)。

## 许可证

本仓库中新增及修改的 macOS 适配代码与脚本采用 **MIT License**（见根目录 [`LICENSE`](./LICENSE)）；所有上游与第三方组件均保留其原有许可证与版权声明。

## 给开发者与 AI 助手的说明

继续开发或排查 macOS 渲染、全屏与打包问题前，建议先阅读根目录的 [`AGENTS.md`](./AGENTS.md)。
