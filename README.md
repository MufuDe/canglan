# 藏栏

把 macOS 菜单栏图标藏起来的小工具。只做一件事。

- 纯本地运行，**不联网、不收集任何数据**
- 权限只有两项，且都可长期保留：**辅助功能**（必需，用来搬图标）、**屏幕录制**（可选，只用来在「菜单栏布局」里画出图标的真实样子）
- 界面全中文
- 8.9 MB，无 Dock 图标，常驻菜单栏

## 功能

| 能力 | 说明 |
| --- | --- |
| 三个分区 | 可见 / 隐藏 / 始终隐藏，把不常用的图标收起来 |
| 三种唤出方式 | 点击菜单栏空白处、悬停、滚动 |
| 自动重新隐藏 | 智能 / 定时 / 切换应用三种策略 |
| 拖动排序 | 在「菜单栏布局」拖图标，或按住 Command 直接拖菜单栏图标 |
| 登录时启动 | 可选 |

## 安装

打开 DMG，把「藏栏」拖进 Applications。首次启动会引导授予「辅助功能」权限（系统设置 → 隐私与安全性 → 辅助功能），勾选一次即可。

想要「菜单栏布局」里显示图标的真实外观，再去 高级 → 权限 → 屏幕录制 → 授予权限 打开它；不给也能用，那种情况下布局页回退成各 App 的图标。

用同一张证书重新编译安装，授权不会掉（TCC 认「签名身份 + Bundle ID」）。

## 从源码构建

需要完整 Xcode（不是 Command Line Tools）。

```bash
xcodebuild -project Ice.xcodeproj -scheme Ice -configuration Release \
  -derivedDataPath ./build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM="" build

# 用你自己的证书签名（TCC 认「签名身份 + Bundle ID」，换证书会掉授权）
codesign --force --deep --sign "你的证书名" \
  --entitlements Ice/Ice.entitlements "build/Build/Products/Release/藏栏.app"
```

依赖 4 个 SPM 包（AXSwift、CompactSlider、Ifrit、LaunchAtLogin），首次构建需联网解析。

## 一点实现上的说明

- 「菜单栏布局」里的图标缩略图靠截屏取得。为了不在菜单栏上常驻「正在录制屏幕」的紫色指示，截屏**只在设置窗可见时**进行，关掉窗口立刻停。
- 没有屏幕录制权限时自动退回「用 App 图标代替」，不会留空壳或报错。

## 来源与许可

本程序是 [Ice](https://github.com/jordanbaird/Ice)（作者 **Jordan Baird**，GPL-3.0，版本 0.11.12）的派生作品：裁掉了更新框架、外观编辑器、Ice Bar、搜索面板、快捷键与图标设置模块，并做了全量汉化。

菜单栏图标搬运的核心逻辑来自 Ice，**这份功劳属于原作者**。如果你觉得这个思路好用，欢迎去支持原作：<https://icemenubar.app/Donate>

本项目同样以 **GPL-3.0** 发布，源码在本仓库，详见 `LICENSE` 与 `NOTICE.md`。
