# WHITE ALBUM2 — macOS Apple Silicon 原生静态重编译移植工程

基于 [`dorakyuraduang/whitealbum2-Android`](https://github.com/dorakyuraduang/whitealbum2-Android)（上游基线 **`r0.2.129`**，MIT 许可；未合入后续更改许可的上游代码）静态重编译框架，将《WHITE ALBUM2》正篇（2011 IC+CC Set v1.01 + CK-GAL v2.01 简体中文汉化版）与《WHITE ALBUM2 Special Contents》（简体中文版）移植为 **Apple Silicon（ARM64）原生 macOS 应用**，完整保留原版引擎逻辑、画面渲染与中文字库，并提供原生 macOS 桌面体验：

- **Apple Silicon 原生运行**：无需 CrossOver / Wine / Rosetta，原生 ARM64 流畅运行，兼容原版 Windows 存档（`*.sav`）
- **sRGB 精确色彩管理**：通过 AppKit 显式声明 `NSColorSpace.sRGBColorSpace` 与 `CAMetalLayer` `kCGColorSpaceSRGB`，在 Display P3 等广色域屏幕上保持准确色彩还原
- **原生 macOS 顶部菜单栏**：精简保留 **`画面设置`**（分辨率切换 / 原生全屏）与 **`系统 → 回到主界面`**，切全屏时不清空菜单栏
- **统一 macOS 原生全屏**：窗口绿灯按钮、菜单栏、`Ctrl+Cmd+F` 与游戏内 `OPTION 1 → 全屏模式 / 窗口模式` 统一走 macOS 原生独立空间全屏，无辅助弹窗报错、无二次双线性模糊
- **正篇与 Special Contents 双应用完全隔离**：分别打包为独立 `.app`，拥有独立的资源目录、存档目录、签名与菜单标题

---

## 免责声明

- 本仓库**仅提供移植工程源码与构建脚本**，**不包含**任何受版权保护的原版游戏文件（`WA2_chs.exe`、`WA2_Special_cn.exe`、`*.pak`、`*.PAK`、`*.sav` 等）、官方美术图标（`packaging/AppIcon*.icns`）、用户个人存档或由游戏可执行文件静态重编译生成的派生产物（`engine/generated/`）。
- 本项目仅供合法持有正版游戏的用户自行在本地静态重编译与运行使用，请勿将原版游戏资产或重编译生成代码分发至公开仓库。

---

## 仓库未收录的自备资产清单

本仓库与本地自备资产严格分离。新设备重建或运行前，请先准备对应的本地自备资产（与个人资产备份包目录布局一致）：

### 正篇（IC+CC）自备资产

| 资产类型 | 仓库 / 应用内路径 | 说明与校验信息 |
| :--- | :--- | :--- |
| 重编译输入 EXE | `input/WA2_chs.exe` | 2011 IC+CC Set v1.01 + CK-GAL v2.01 简体中文版<br>SHA-256: `2f39343e7db7fc7e872687b1cef86d213d2e6902b22b36ef5517b7f6a115415f`（注：`engine/port/native_functions.json` 中记录的上游合约标识为 `246a263b...`） |
| 静态重编译生成源码 | `engine/generated/{shared-aot,static-data,wa2-win64,codepages,graphics-abi}` | 由 `./scripts/lift_wa2.sh` 本地生成（若从个人资产备份恢复，可直接跳过 Lift 步骤） |
| 运行时游戏资源 | `/Applications/WHITE ALBUM2.app/Contents/Resources/game/` | 原版全部 `*.pak` / `*.PAK`、`IC/`、`grp/`、`mv000.ass`、`system.ini`、`d3d.ini`（不含 `.exe` 与 `.sav`） |
| 应用图标（可选） | `packaging/AppIcon.icns` | 已被 `.gitignore` 忽略，放置后 `./scripts/build_app.sh` 会自动打包进应用 |

### Special Contents（SC）自备资产

| 资产类型 | 仓库 / 应用内路径 | 说明与校验信息 |
| :--- | :--- | :--- |
| 重编译输入 EXE | `input/WA2_Special_cn.exe` | Special Contents 简体中文版<br>SHA-256: `1a93d3126a90c68d07c0f79ec19e3b282b3084538e1f92c3456525ba93103ae1` |
| 静态重编译生成源码 | `engine/generated/special-contents/aot/` | 由 `./scripts/lift_sc.sh` 本地生成（若从个人资产备份恢复，可直接跳过 Lift 步骤） |
| 运行时游戏资源 | `/Applications/WHITE ALBUM2 Special Contents.app/Contents/Resources/game/` | 13 个核心 SC PAK：`BGM.PAK`、`SE.PAK`、`VOICE.PAK`、`bak.pak`、`char.pak`、`fnt.pak`、`fon.pak`、`gcn.pak`、`grp.pak`、`mv000.pak`、`patch.pak`、`script.pak`、`script_cn.pak`（严禁与正篇同名 PAK 混放，不含 `.exe` 与 `.sav`） |
| 广播剧字幕三件套（可选） | `/Applications/WHITE ALBUM2 Special Contents.app/Contents/Resources/game/` | `subtext.dat`、`subfont.tga`、`songfont.tga`（以及可选 `script_cn2.pak`） |
| 应用图标（可选） | `packaging/AppIcon_sc.icns` | 已被 `.gitignore` 忽略，放置后 `./scripts/build_sc_app.sh` 会自动打包进应用 |

---

## 从零构建与打包

### 1. 安装基础编译与运行依赖（Homebrew）

正篇与 Special Contents 的编译及运行均需以下基础依赖：

```bash
brew install cmake sdl2 ffmpeg
```

> 如需从 `WA2_Special_cn.exe` 首次生成 Special Contents 的 AOT 代码（运行 `./scripts/lift_sc.sh`），还需一次性安装：
> ```bash
> brew install python@3.11 openjdk@21
> brew install --cask ghidra
> ```
> （也可通过环境变量 `GHIDRA_ANALYZE_HEADLESS` 指定已有 Ghidra 的 `analyzeHeadless` 路径；生成 `engine/generated/special-contents/aot/` 后，后续增量编译与游戏运行不再依赖 Python 3.11、JDK 或 Ghidra。）

### 2. 正篇（WHITE ALBUM2）构建与打包

```bash
# 1) 首次静态重编译（拉取 Zydis、编译原生 winrecomp、生成 D3D9 ABI 与 140,006 条指令的 AOT 代码）
#    若已从个人资产备份恢复 engine/generated/，可跳过此步
./scripts/lift_wa2.sh /path/to/WA2_chs.exe

# 2) （可选）仅增量编译二进制到 engine/build/macos-arm64/WA2_macOS_arm64
./scripts/build_macos.sh

# 3) 编译、打包并 ad-hoc 签名 /Applications/WHITE ALBUM2.app
./scripts/build_app.sh
```

随后将正篇运行时游戏资源复制到：

```text
/Applications/WHITE ALBUM2.app/Contents/Resources/game/
```

### 3. Special Contents 构建与打包

> **前置要求**：需先完成正篇 `./scripts/lift_wa2.sh`（或已具备 `engine/generated/{wa2-win64,shared-aot,static-data,codepages,graphics-abi}`）。

```bash
# 1) 首次静态重编译（校验 SHA-256，结合原生 winrecomp、隔离 Python venv 与 Ghidra Headless 生成 AOT）
#    若已从个人资产备份恢复 engine/generated/special-contents/aot/，可跳过此步
./scripts/lift_sc.sh /path/to/WA2_Special_cn.exe

# 2) （可选）仅增量编译二进制到 engine/build/macos-arm64-sc/WA2_Special_macOS_arm64
./scripts/build_sc_macos.sh
#    附带无头单元测试目标编译：
./scripts/build_sc_macos.sh --checks

# 3) 编译、打包并 ad-hoc 签名 /Applications/WHITE ALBUM2 Special Contents.app
./scripts/build_sc_app.sh
```

随后将 13 个 SC 核心 PAK（以及可选的字幕三件套）复制到：

```text
/Applications/WHITE ALBUM2 Special Contents.app/Contents/Resources/game/
```

---

## 存档隔离、启动参数与字幕探测

### 独立存档目录

两款 `.app` 均通过各自的启动脚本（`packaging/launch` 与 `packaging/launch_sc`）使用 `--save-dir` 将存档与配置写入 `~/Library/Application Support/`，重新编译覆盖 `.app` 不会丢失存档，且两款作品严格隔离：

| 作品 | `--save-dir` 根目录 | 实际存档与配置路径 |
| :--- | :--- | :--- |
| 正篇（IC+CC） | `~/Library/Application Support/WHITE ALBUM2/` | 根目录下的 `system.ini`/`d3d.ini` 与 `documents/Leaf/WHITE ALBUM2/`（与 Windows `Documents\Leaf\WHITE ALBUM2\*.sav` 互通） |
| Special Contents | `~/Library/Application Support/WHITE ALBUM2 Special Contents/` | `Documents/Leaf/WHITE ALBUM2 Special Contents/`（与 Windows 存档互通；运行诊断日志默认写入根目录 `wa2-special-runtime.json`） |

### 常用启动参数

两款原生二进制（`WA2_macOS_arm64` / `WA2_Special_macOS_arm64`）支持以下 CLI 参数（也可在 `.app` 启动脚本后透传）：

| 参数 | 适用作品 | 说明 |
| :--- | :--- | :--- |
| `--root <dir>` | 正篇 & SC | 指定游戏 PAK 资源根目录 |
| `--save-dir <dir>` | 正篇 & SC | 指定外部存档与 INI 写入目录，隔离只读资源目录 |
| `--report <file>` | 正篇 & SC | 将运行期 JSON 诊断信息输出到指定文件 |
| `--language <tag>` | 正篇 & SC | 指定语言资源配置：正篇支持 `zh-CN`（默认）/`ja-JP`/`en-US`/`uk-UA`；SC 支持 `zh-CN`（默认）/`ja-JP`/`en-US` |
| `--no-chinese-subtitles` | 正篇 & SC | 禁用外置补充中文字幕 |
| `--chinese-subtitles` | SC | 显式启用广播剧外置中文字幕（默认开启） |
| `--subtitles <file>` | 正篇 | 指定外部 UTF-8 `sub.yaml` 或字幕文件 |
| `--test-mode` | 正篇 | 使用独立章节解锁测试存档 |
| `--limit-60-fps` | SC | 将画面呈现帧率限制在 60 FPS |

### Special Contents 自动字幕探测机制

`packaging/launch_sc` 在启动 `WA2_Special_macOS_arm64` 前会自动检查 `Contents/Resources/game/` 中是否同时存在广播剧字幕三件套：
- `subtext.dat`
- `subfont.tga`
- `songfont.tga`

三者齐全时自动启用广播剧外置中文字幕；若缺失任意一个文件，启动脚本会自动追加 `--no-chinese-subtitles` 优雅降级，保证本体剧情与广播剧正常启动而不报错。

---

## 上游与第三方组件署名

本项目基于 [`dorakyuraduang/whitealbum2-Android`](https://github.com/dorakyuraduang/whitealbum2-Android) @ `r0.2.129`（MIT 许可），未引入任何后续更改许可的上游代码，并保留上游 `engine/` 内的原始许可证与第三方声明。主要依赖及第三方组件包括：

- **whitealbum2-Android (`r0.2.129`)** — MIT License（见 [`engine/LICENSE`](./engine/LICENSE)）
- **WindowsRecompTool (`winrecomp`)** — MIT License（见 [`engine/tools/WindowsRecompTool-main/LICENSE`](./engine/tools/WindowsRecompTool-main/LICENSE)）
- **MojoShader & MojoShader Assembler** — zlib License（见 [`engine/tools/mojoshader-main/LICENSE.txt`](./engine/tools/mojoshader-main/LICENSE.txt)）
- **SDL2** — zlib License（macOS 端通过 Homebrew 动态链接）
- **FFmpeg** — LGPL-2.1-or-later（macOS 端通过 Homebrew 动态链接）
- **stb_vorbis** — MIT / Public Domain（见 [`engine/third_party/stb/stb_vorbis.c`](./engine/third_party/stb/stb_vorbis.c)）
- **Zydis** — MIT License（构建时由 `scripts/lift_wa2.sh` / `scripts/lift_sc.sh` 按需拉取，不随仓库分发）

完整的第三方组件清单与许可证要求请查阅 [`engine/THIRD_PARTY_NOTICES.md`](./engine/THIRD_PARTY_NOTICES.md)。

---

## 许可证

本仓库中新增及修改的 macOS 适配代码与脚本采用 **MIT License**（见根目录 [`LICENSE`](./LICENSE)）；所有上游与第三方组件均保留其原有许可证与版权声明。

## 给开发者与 AI 助手的说明

继续开发或排查 macOS 渲染、全屏、Special Contents 适配与打包问题前，请先阅读根目录的 [`AGENTS.md`](./AGENTS.md)。
