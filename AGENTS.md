# AGENTS.md — WHITE ALBUM2 macOS 原生静态重编译移植项目交接与工程规范

> **给接手本项目的 AI 助手**：请在修改任何代码或执行构建前通读本文件。这里记录了本项目的核心架构、目录约定与全部已踩坑的硬性红线。

---

## 1. 项目概览

本项目将 2011 年 PC 视觉小说《WHITE ALBUM2》（IC+CC Set v1.01 + CK-GAL v2.01 简体中文汉化版 `WA2_chs.exe`）通过静态重编译移植为 **Apple Silicon（ARM64）原生 macOS 程序**，基于 `dorakyuraduang/whitealbum2-Android`（位于 `engine/`）：
- **100% 静态重编译**：使用 `winrecomp`（基于 Zydis）将 `WA2_chs.exe` 全部 **140,006 / 140,006** 条 x86 指令（0 unsupported）提升为 C++20 AOT 代码（1,693 个函数）。
- **纯净原版渲染与字库**：100% 保持原版 `1280×720` 内部画布渲染、`fon.pak` 简体中文字库、OP/ED WMV 视频解码（Homebrew `ffmpeg`）与 DirectSound 音频（SDL2）。
- **原生 macOS AppKit 集成（`engine/platform/window/widgets_macos.mm`）**：
  - 顶部系统菜单栏精简保留 **`画面设置`**（分辨率切换 + `Ctrl+Cmd+F` 原生全屏）与 **`系统 → 回到主界面`**。
  - 统一原生全屏（`[NSWindow toggleFullScreen:nil]`）与 sRGB 色彩空间管理。

---

## 2. 目录与运行环境约定

| 路径 | 说明 |
| :--- | :--- |
| `engine/` | 魔改适配 macOS ARM64 后的 `whitealbum2-Android` 源码树 |
| `engine/platform/window/widgets_macos.mm` | AppKit 系统菜单栏、Cocoa 弹窗、sRGB 色彩空间、`macos_is_fullscreen` / `macos_set_fullscreen` |
| `engine/platform/compat/shell_macos.cpp` | macOS POSIX/Shell 兼容层 |
| `engine/platform/subtitle_font_macos.cpp` | CoreText 外挂字幕字体渲染 |
| `scripts/lift_wa2.sh` | 一键拉取 Zydis、编译 `winrecomp` 并从 `WA2_chs.exe` 生成 `engine/generated/` |
| `scripts/build_app.sh` | 一键编译、打包并 ad-hoc 签名 `/Applications/WHITE ALBUM2.app` |
| `scripts/build_macos.sh` | 仅增量编译 `engine/build/macos-arm64/WA2_macOS_arm64` |
| `packaging/` | `Info.plist`、`launch`（通过 `--save-dir` 挂载外部存档目录）、`AppIcon.icns` |
| `/Applications/WHITE ALBUM2.app/Contents/Resources/game/` | 运行时游戏数据目录（`*.pak`、`IC/`、`grp/`、`mv000.ass`、`system.ini`、`d3d.ini`） |
| `scripts/launch_wa2.command` | 双击启动脚本（支持 `WA2_GAME_ROOT` 环境变量指定游戏资源目录） |
| `scripts/gen_graphics_abi_macos.py` | 基于 `scripts/d3d9-headers/`（MinGW-w64 头文件）生成 D3D9 `source_abi.hpp` |
| `scripts/gen_static_and_aot.py` | 生成 `static-data`、`shared-aot`、`codepages`（含额外 4 个汉化版入口种子） |
| `scripts/py39compat/sitecustomize.py` | 兼容 macOS 系统自带 Python 3.9（补丁 `Path.write_text(..., newline=...)`） |
| `~/Library/Application Support/WHITE ALBUM2/` | 打包 `.app` 后的独立存档目录（独立存档目录） |

### 依赖安装（macOS Apple Silicon）
```bash
brew install cmake sdl2 ffmpeg
```

### 标准编译流程
```bash
# 首次或更换 WA2_chs.exe 时执行静态重编译
./scripts/lift_wa2.sh /path/to/WA2_chs.exe

# 日常修改平台层代码后的增量编译
./scripts/build_macos.sh
```

---

## 3. 硬性工程红线（严禁回退的踩坑总结）

1. **禁止调用 `cua-driver`**：用户明确要求不要使用 `cua-driver` 操作游戏窗口。
2. **Apple Silicon Metal-OpenGL 2.1 黑屏红线（`engine/platform/render/source_graphics.cpp`）**：
   - macOS OpenGL 2.1（`2.1 Metal`）驱动下，GLSL 120 链接器不会消除未使用的 `TEXCOORD 2..7` 顶点属性。`flush()` 的紧凑顶点路径（`ScreenVertex`，stride=36）必须把 `TEXCOORD 2..7` 安全重绑到当前 VBO 内（`offsetof(V, texture)`），并且 `__APPLE__` 下必须保持 `supported_packet_slots = 0`，否则 Metal-GL 越界检查会静默丢弃全部 2D 绘制（OP 视频正常但游戏全黑且 `glGetError()==0`）。
3. **统一 macOS 原生绿灯全屏红线（`sdl_host.cpp` + `gui.cpp` + `widgets_macos.mm`）**：
   - Homebrew 的 `sdl2-compat`（底层 SDL3）忽略 `SDL_HINT_VIDEO_MAC_FULLSCREEN_SPACES`，把 `SDL_WINDOW_FULLSCREEN_DESKTOP` 做成无边框伪全屏。
   - **必须**通过 `macos_set_fullscreen()` 直接调用 AppKit `[nsWindow toggleFullScreen:nil]`。
   - `gui.cpp` 的 `SetWindowPos` 通过高位标志 `0x40000000u` 传递「游戏去掉了 `WS_CAPTION`（`0x00C00000u`）」信号，由 `sdl_host.cpp::position()` 统一触发原生全屏。
   - `__APPLE__` 下 `SdlHost::desktop()` 以及 `source_graphics.cpp` 的 `GetAdapterDisplayMode` / `GetDisplayMode`（`slot == 8`）**必须返回 `1280×720`**。如果返回外接显示器分辨率（如 `2048×1152`），游戏内置切全屏时会自己先用 D3D9 双线性把 `1280×720` 糊拉伸到 `2048×1152`，导致内置全屏比绿灯全屏明显模糊。
4. **全屏不清空菜单栏 & 屏蔽 Win32 辅助弹窗**：
   - `widgets_macos.mm::menu()` 必须保留 `if (source.items.empty()) return;`，防止游戏切全屏调用 `SetMenu(hwnd, NULL)` 清空 macOS 系统菜单栏。
   - `engine/platform/window/hidden_popups.hpp` 在 `__APPLE__` 下忽略辅助弹窗显示，防止全屏时抛出 `visible auxiliary popup needs a native visual adapter` 异常。
5. **CK-GAL v2.01 编码红线（严禁按 GBK 解码）**：
   - CK-GAL v2.01 汉化补丁**不是标准 GBK/CP936**，而是把简体汉字映射到了原版日文 Shift-JIS 的自定义码位，真实字形只存在于 `fon.pak` 中。切勿试图按 CP936 解码 `args[0]` 替换字体，否则必然全部乱码。
6. **静态重编译种子与 Python 3.9 兼容**：
   - 提升 `WA2_chs.exe` 必须在 `config/wa2.json` 种子基础上追加 `{0x456650, 0x456680, 0x456690, 0x4566b0}`（已内置于 `scripts/gen_static_and_aot.py`）。
   - macOS 系统 Python 为 3.9，生成脚本依赖 `scripts/py39compat/sitecustomize.py`，且 `engine/scripts/generate_shared_aot.py` 已将 `word.bit_count()` 改为 `bin(word).count('1')`。
7. **CMake 配置项**：
   - `engine/recompiled/CMakeLists.txt` 中 `WA2_ENABLE_DERIVED_FASTPATHS` 在 `APPLE` 下默认 `OFF`（跳过 Android 专用快速路径与缺失的 `chroma-reference/reference.cpp`）。
8. **原版资源与版权红线**：
   - 绝不修改游戏原版 `.pak` / `.exe` / 用户原始存档；绝不将 `WA2_chs.exe`、`*.pak`、`*.sav` 或 `engine/generated/` 提交到 Git 仓库。
9. **里程碑收尾再提交 GitHub**：
   - 平时调试、试错和小改动**不要**自动 `git commit` / `git push`，保持 `main` 分支历史干净。
   - 待一个完整功能或修复经用户验收通过、或本轮开发收尾时，主动汇总未提交改动并询问用户是否整理成一次提交推送到 `tongle2025/wa2-macos`，确认后再执行（提交前务必确认不包含任何版权素材或构建产物）。
