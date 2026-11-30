# WHITE ALBUM2 — macOS Apple Silicon 原生静态重编译移植工程

基于 [`dorakyuraduang/whitealbum2-Android`](https://github.com/dorakyuraduang/whitealbum2-Android) 静态重编译框架，将《WHITE ALBUM2》（2011 IC+CC Set v1.01 + CK-GAL v2.01 简体中文汉化版）移植为 **Apple Silicon（ARM64）原生 macOS 程序**，100% 保留原版引擎逻辑、画面与字库，并提供 macOS 原生体验适配：
- **Apple Silicon 原生运行**：无需 CrossOver / Wine / Rosetta，原生 60 FPS，完美兼容原版 Windows 存档（`save_*.sav`）
- **sRGB 精确色彩管理**：通过 AppKit 显式声明 `NSColorSpace.sRGBColorSpace` 与 `CAMetalLayer` `kCGColorSpaceSRGB`，在广色域显示器（如 Display P3）上保持准确色彩还原
- **原生 macOS 顶部菜单栏**：精简保留 **`画面设置`**（分辨率切换 / 原生全屏）与 **`系统 → 回到主界面`**，全屏时不清空菜单栏
- **统一 macOS 原生全屏**：窗口绿灯按钮、菜单栏、`Ctrl+Cmd+F` 与游戏内 `OPTION 1 → 全屏模式 / 窗口模式` 全部统一为 macOS 原生独立空间全屏，光标移至顶部可唤出菜单栏，无辅助弹窗报错、无二次模糊

> 本仓库**不包含**任何受版权保护的游戏文件（`WA2_chs.exe`、`*.pak`、`*.sav`）以及由 `WA2_chs.exe` 静态重编译生成的 `engine/generated/` 代码。

## 新设备快速重建

### 1. 安装编译依赖（Homebrew）
```bash
brew install cmake sdl2 ffmpeg
```

### 2. 静态重编译你拥有的 `WA2_chs.exe`
将你正版/自备的 `WA2_chs.exe` 放入 `input/WA2_chs.exe`（或在命令参数中指定路径），运行：
```bash
./scripts/lift_wa2.sh /path/to/WA2_chs.exe
```
脚本会自动拉取 `zydis`、编译 macOS ARM64 原生 `winrecomp`、生成 D3D9 ABI 头文件，并完成全部 140,006 条指令的静态重编译（输出到 `engine/generated/`）。

### 3. 编译并打包 `/Applications/WHITE ALBUM2.app`
```bash
./scripts/build_app.sh
```

### 4. 放入你拥有的游戏数据与存档
- 将原版游戏运行所需文件（`*.pak` / `*.PAK`、`IC/`、`grp/`、`mv000.ass`、`system.ini`、`d3d.ini`）放入：
  `/Applications/WHITE ALBUM2.app/Contents/Resources/game/`
- **独立存档目录（独立存档目录）**：
  `~/Library/Application Support/WHITE ALBUM2/`（与 Windows `Documents\Leaf\WHITE ALBUM2\*.sav` 完全互通；启动器会自动软链接，重新打包覆盖 `.app` 不会丢失存档）。

## 给 AI 助手的说明
换设备或开新会话继续开发时，请直接让 AI 先阅读根目录的 [`AGENTS.md`](./AGENTS.md)。
