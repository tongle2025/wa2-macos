# AGENTS.md — WHITE ALBUM2 macOS 原生静态重编译移植项目工程规范

> **给参与本项目的开发者与 AI 助手**：请在修改代码或执行构建前通读本文件。这里记录了本项目的核心架构、目录约定与全部已踩坑的硬性工程红线。

---

## 1. 项目概览

本项目基于 `dorakyuraduang/whitealbum2-Android` @ `r0.2.129`（MIT 许可，位于 `engine/`；**严禁合入该基线之后更改许可的上游代码**），将以下两款 PC 视觉小说通过静态重编译移植为 **Apple Silicon（ARM64）原生 macOS 应用**：

- **正篇（IC+CC）**：《WHITE ALBUM2》（2011 IC+CC Set v1.01 + CK-GAL v2.01 简体中文汉化版 `WA2_chs.exe`）
  - 使用 `winrecomp`（基于 Zydis）将全部 **140,006 / 140,006** 条 x86 指令（0 unsupported）静态提升为 C++20 AOT 代码（1,693 个函数）。
  - 独立产物：`/Applications/WHITE ALBUM2.app`（`WA2_macOS_arm64`）。
- **Special Contents（SC）**：《WHITE ALBUM2 Special Contents》（简体中文版 `WA2_Special_cn.exe`）
  - 复用同一套 macOS 平台层与运行时（`WA2_SPECIAL_CONTENTS=ON`），通过原生 `winrecomp` + 隔离 Python 3.11 venv + Ghidra Headless 生成 `engine/generated/special-contents/aot/`。
  - 独立产物：`/Applications/WHITE ALBUM2 Special Contents.app`（`WA2_Special_macOS_arm64`），资源目录与存档目录与正篇完全隔离。
- **纯净原版渲染与原生 macOS 集成**：
  - 100% 保持原版 `1280×720` 内部画布渲染、`fon.pak` 简体中文字库、OP/ED WMV 视频解码（Homebrew `ffmpeg`）与 DirectSound 音频（SDL2）。
  - `engine/platform/window/widgets_macos.mm` 提供精简顶部菜单栏（**`画面设置`** + **`系统 → 回到主界面`**）、统一原生全屏（`[NSWindow toggleFullScreen:nil]`）与 sRGB 色彩空间管理。

---

## 2. 目录与运行环境约定

| 路径 | 说明 |
| :--- | :--- |
| `engine/` | 适配 macOS ARM64 后的 `whitealbum2-Android`（基线 `r0.2.129`）源码树 |
| `engine/platform/window/widgets_macos.mm` | AppKit 系统菜单栏、Cocoa 弹窗、sRGB 色彩空间、`macos_is_fullscreen` / `macos_set_fullscreen` |
| `engine/platform/compat/shell_macos.cpp` | macOS POSIX/Shell 兼容层 |
| `engine/platform/subtitle_font_macos.cpp` | CoreText 外挂字幕字体渲染 |
| `engine/generated/` | 本地静态重编译生成源码（已 `.gitignore`）：正篇依赖 `shared-aot/`、`static-data/`、`wa2-win64/`、`codepages/`、`graphics-abi/`；SC 编译仅依赖 `special-contents/aot/`（同级 `cfg.json`/`callback-upgrade/`/`raw/` 仅为 Lift 中间产物，编译期不依赖） |
| `scripts/lift_wa2.sh` | 一键拉取 Zydis、编译原生 `winrecomp` 并从 `WA2_chs.exe` 生成正篇 `engine/generated/` |
| `scripts/lift_sc.sh` & `scripts/gen_sc_aot_macos.py` | 校验 `WA2_Special_cn.exe` SHA-256 并生成 `engine/generated/special-contents/aot/`（原生 `winrecomp` + 隔离 Python 3.11+ venv + Ghidra Headless） |
| `scripts/build_macos.sh` | 仅增量编译正篇二进制 `engine/build/macos-arm64/WA2_macOS_arm64` |
| `scripts/build_app.sh` | 编译、打包并 ad-hoc 签名 `/Applications/WHITE ALBUM2.app` |
| `scripts/build_sc_macos.sh` | 仅增量编译 SC 二进制 `engine/build/macos-arm64-sc/WA2_Special_macOS_arm64`（支持 `--checks` 开启无头单测目标） |
| `scripts/build_sc_app.sh` | 编译、打包并 ad-hoc 签名独立 `/Applications/WHITE ALBUM2 Special Contents.app` |
| `packaging/` | `Info.plist`/`launch`（正篇）与 `Info_sc.plist`/`launch_sc`（SC，自动检测字幕三件套并通过 `--save-dir` 隔离存档）；可选 `AppIcon.icns` / `AppIcon_sc.icns` 已被 `.gitignore` 忽略 |
| `scripts/launch_wa2.command` | 正篇双击启动脚本（支持 `WA2_GAME_ROOT` 环境变量指定游戏资源目录） |
| `scripts/gen_graphics_abi_macos.py` | 基于 `scripts/d3d9-headers/`（MinGW-w64 头文件）生成 D3D9 `source_abi.hpp` |
| `scripts/gen_static_and_aot.py` | 生成正篇 `static-data`、`shared-aot`、`codepages`（含额外 4 个汉化版入口种子） |
| `scripts/py39compat/sitecustomize.py` | 兼容 macOS 系统自带 Python 3.9（补丁 `Path.write_text(..., newline=...)`） |
| `/Applications/WHITE ALBUM2.app/Contents/Resources/game/` | 正篇运行时游戏数据目录（`*.pak`/`*.PAK`、`IC/`、`grp/`、`mv000.ass`、`system.ini`、`d3d.ini`） |
| `/Applications/WHITE ALBUM2 Special Contents.app/Contents/Resources/game/` | SC 运行时游戏数据目录（13 个核心 SC PAK 及可选广播剧字幕三件套，严禁与正篇混放或放入 `.exe`） |
| `~/Library/Application Support/WHITE ALBUM2/` | 正篇独立存档目录（由 `packaging/launch` 通过 `--save-dir` 传入） |
| `~/Library/Application Support/WHITE ALBUM2 Special Contents/` | SC 独立存档与运行报告目录（由 `packaging/launch_sc` 通过 `--save-dir` 传入，存档位于 `Documents/Leaf/WHITE ALBUM2 Special Contents/`） |

### 依赖安装（macOS Apple Silicon）
```bash
# 基础编译与运行依赖（正篇 & SC 通用）
brew install cmake sdl2 ffmpeg

# 仅首次运行 ./scripts/lift_sc.sh 需要（生成 special-contents/aot/ 后运行期不再依赖）
brew install python@3.11 openjdk@21
brew install --cask ghidra
```

### 标准编译与打包流程
```bash
# --- 正篇（IC+CC）---
./scripts/lift_wa2.sh /path/to/WA2_chs.exe     # 首次或更换 EXE 时执行
./scripts/build_macos.sh                        # 日常修改平台层后的增量编译
./scripts/build_app.sh                          # 编译并打包 /Applications/WHITE ALBUM2.app

# --- Special Contents（需先完成正篇 lift_wa2.sh）---
./scripts/lift_sc.sh /path/to/WA2_Special_cn.exe # 首次生成 SC AOT
./scripts/build_sc_macos.sh                      # 增量编译 SC 二进制（加 --checks 编译无头单测）
./scripts/build_sc_app.sh                        # 编译并打包 /Applications/WHITE ALBUM2 Special Contents.app
```

---

## 3. 硬性工程红线（严禁回退的踩坑总结）

1. **Apple Silicon Metal-OpenGL 2.1 黑屏红线（`engine/platform/render/source_graphics.cpp`）**：
   - macOS OpenGL 2.1（`2.1 Metal`）驱动下，GLSL 120 链接器不会消除未使用的 `TEXCOORD 2..7` 顶点属性。`flush()` 的紧凑顶点路径（`ScreenVertex`，stride=36）必须把 `TEXCOORD 2..7` 安全重绑到当前 VBO 内（`offsetof(V, texture)`），并且 `__APPLE__` 下必须保持 `supported_packet_slots = 0`，否则 Metal-GL 越界检查会静默丢弃全部 2D 绘制（OP 视频正常但游戏全黑且 `glGetError()==0`）。
2. **统一 macOS 原生绿灯全屏红线（`sdl_host.cpp` + `gui.cpp` + `widgets_macos.mm`）**：
   - Homebrew 的 `sdl2-compat`（底层 SDL3）忽略 `SDL_HINT_VIDEO_MAC_FULLSCREEN_SPACES`，把 `SDL_WINDOW_FULLSCREEN_DESKTOP` 做成无边框伪全屏。
   - **必须**通过 `macos_set_fullscreen()` 直接调用 AppKit `[nsWindow toggleFullScreen:nil]`。
   - `gui.cpp` 的 `SetWindowPos` 通过高位标志 `0x40000000u` 传递「游戏去掉了 `WS_CAPTION`（`0x00C00000u`）」信号，由 `sdl_host.cpp::position()` 统一触发原生全屏。
   - `__APPLE__` 下 `SdlHost::desktop()` 以及 `source_graphics.cpp` 的 `GetAdapterDisplayMode` / `GetDisplayMode`（`slot == 8`）**必须返回 `1280×720`**。如果返回外接显示器分辨率（如 `2048×1152`），游戏内置切全屏时会自己先用 D3D9 双线性把 `1280×720` 糊拉伸到 `2048×1152`，导致内置全屏比绿灯全屏明显模糊。
3. **全屏不清空菜单栏 & 屏蔽 Win32 辅助弹窗**：
   - `widgets_macos.mm::menu()` 必须保留 `if (source.items.empty()) return;`，防止游戏切全屏调用 `SetMenu(hwnd, NULL)` 清空 macOS 系统菜单栏。
   - `engine/platform/window/hidden_popups.hpp` 在 `__APPLE__` 下忽略辅助弹窗显示，防止全屏时抛出 `visible auxiliary popup needs a native visual adapter` 异常。
4. **CK-GAL v2.01 编码红线（严禁按 GBK 解码）**：
   - CK-GAL v2.01 汉化补丁**不是标准 GBK/CP936**，而是把简体汉字映射到了原版日文 Shift-JIS 的自定义码位，真实字形只存在于 `fon.pak` 中。切勿试图按 CP936 解码 `args[0]` 替换字体，否则必然全部乱码。
5. **静态重编译种子与 Python 版本约定**：
   - 提升 `WA2_chs.exe` 必须在 `config/wa2.json` 种子基础上追加 `{0x456650, 0x456680, 0x456690, 0x4566b0}`（已内置于 `scripts/gen_static_and_aot.py`）。
   - macOS 系统 Python 为 3.9，正篇生成脚本依赖 `scripts/py39compat/sitecustomize.py`，且 `engine/scripts/generate_shared_aot.py` 已将 `word.bit_count()` 改为 `bin(word).count('1')`。
   - SC 生成脚本（`scripts/lift_sc.sh`）依赖隔离 Python 3.11+ venv（`build/pyvenv-lift`）与 Ghidra Headless，并校验输入 `WA2_Special_cn.exe` 的 SHA-256。
6. **CMake 配置项**：
   - `engine/recompiled/CMakeLists.txt` 中 `WA2_ENABLE_DERIVED_FASTPATHS` 在 `APPLE` 下默认 `OFF`（跳过 Android 专用快速路径与缺失的 `chroma-reference/reference.cpp`）。
   - Special Contents 构建必须开启 `-DWA2_SPECIAL_CONTENTS=ON`；运行无头单测时加 `-DWA2_SPECIAL_CHECKS=ON`。
7. **SC 资源、字幕与存档隔离红线**：
   - 严禁将 SC 13 个核心 PAK 与正篇同名 PAK 混放在同一目录，严禁将 `.exe` 放入 `.app/Contents/Resources/game/`。
   - `packaging/launch_sc` 必须保留对广播剧字幕三件套（`subtext.dat`/`subfont.tga`/`songfont.tga`）的自动探测逻辑（缺失时自动附加 `--no-chinese-subtitles`），并通过独立 `--save-dir` 与正篇存档隔离。
8. **原版资源、公开合规与版权红线**：
   - 绝不修改游戏原版 `.pak` / `.exe` / 用户原始存档；绝不将 `WA2_chs.exe`、`WA2_Special_cn.exe`、`*.pak`、`*.PAK`、`*.sav`、`packaging/AppIcon*.icns` 或 `engine/generated/` 提交到 Git 仓库。
   - 绝不向公开文档或代码写入本机绝对路径、个人账号/邮箱、解压密码或下载站信息。
   - 提交前务必核对 `git status`、`.gitignore` 并运行 `python3 engine/scripts/check_public_source.py --prospective`，确认 0 违规。
