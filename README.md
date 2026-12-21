# 藏栏

把 macOS 菜单栏图标藏起来的小工具。只做一件事。

- 纯本地运行，**不联网、不收集任何数据**
- 只申请**一项**系统权限（辅助功能），授权一次长期有效
- 界面全中文
- 8.9 MB，无 Dock 图标，常驻菜单栏

## 功能

| 能力 | 说明 |
| --- | --- |
| 三个分区 | 可见 / 隐藏 / 始终隐藏，把不常用的图标收起来 |
| 三种唤出方式 | 点击菜单栏空白处、悬停、滚动 |
| 自动重新隐藏 | 智能 / 定时 / 切换应用三种策略 |
| 拖动排序 | 按住 Command 直接拖动菜单栏图标 |
| 登录时启动 | 可选 |

## 安装

打开 `藏栏.dmg`，把「藏栏」拖进 Applications。首次启动会要求授予「辅助功能」权限（系统设置 → 隐私与安全性 → 辅助功能），勾选一次即可；之后用同一张证书重编译，授权仍然保留。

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

依赖 5 个 SPM 包（AXSwift、CompactSlider、Ifrit、LaunchAtLogin），首次构建需联网解析。

## 来源与许可

本程序是 [Ice](https://github.com/jordanbaird/Ice)（作者 **Jordan Baird**，GPL-3.0，版本 0.11.12）的派生作品：裁掉了更新框架、外观编辑器、Ice Bar、搜索面板与快捷键模块，把权限从三项收到一项，并做了全量汉化。

菜单栏图标搬运的核心逻辑来自 Ice，**这份功劳属于原作者**。如果你觉得好用，欢迎支持原作者：<https://icemenubar.app/Donate>

本项目同样以 **GPL-3.0** 发布，详见 `LICENSE` 与 `NOTICE.md`。
