//
//  MenuBarItemImageCache.swift
//  Ice
//

import Cocoa
import Combine

/// Cache for menu bar item images.
final class MenuBarItemImageCache: ObservableObject {
    /// The cached item images.
    @Published private(set) var images = [MenuBarItemInfo: CGImage]()

    /// The screen of the cached item images.
    private(set) var screen: NSScreen?

    /// The height of the menu bar of the cached item images.
    private(set) var menuBarHeight: CGFloat?

    /// The shared app state.
    private weak var appState: AppState?

    /// Storage for internal observers.
    private var cancellables = Set<AnyCancellable>()

    /// Creates a cache with the given app state.
    init(appState: AppState) {
        self.appState = appState
    }

    /// Sets up the cache.
    @MainActor
    func performSetup() {
        configureCancellables()
    }

    /// Configures the internal observers for the cache.
    @MainActor
    private func configureCancellables() {
        var c = Set<AnyCancellable>()

        if let appState {
            Publishers.Merge3(
                // Update every 3 seconds at minimum.
                Timer.publish(every: 3, on: .main, in: .default).autoconnect().mapToVoid(),

                // Update when the active space or screen parameters change.
                Publishers.Merge(
                    NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification),
                    NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
                )
                .mapToVoid(),

                // Update when the average menu bar color or cached items change.
                Publishers.Merge(
                    appState.menuBarManager.$averageColorInfo.removeDuplicates().mapToVoid(),
                    appState.itemManager.$itemCache.removeDuplicates().mapToVoid()
                )
            )
            .merge(with: NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification).mapToVoid())
            .throttle(for: 0.5, scheduler: DispatchQueue.main, latest: false)
            .sink { [weak self] in
                guard let self else {
                    return
                }
                // 藏栏：只在设置窗可见（也就是用户正在看「菜单栏布局」）时才截屏。
                // 否则 macOS 会在菜单栏常驻"正在录制屏幕"指示，而且白白耗电。
                Task { @MainActor [weak appState] in
                    guard appState?.settingsWindow?.isVisible == true else {
                        return
                    }
                    Task.detached {
                        if ScreenCapture.cachedCheckPermissions() {
                            await self.updateCache()
                        } else {
                            // 藏栏：没有屏幕录制权限时，改用各图标所属 App 的图标代替截屏
                            await self.updateFallbackImages()
                        }
                    }
                }
            }
            .store(in: &c)
        }

        cancellables = c
    }

    /// Logs a reason for skipping the cache.
    private func logSkippingCache(reason: String) {
        Logger.imageCache.debug("Skipping menu bar item image cache as \(reason)")
    }

    /// Returns a Boolean value that indicates whether caching menu bar items failed for
    /// the given section.
    @MainActor
    func cacheFailed(for section: MenuBarSection.Name) -> Bool {
        let items = appState?.itemManager.itemCache[section] ?? []
        guard !items.isEmpty else {
            return false
        }
        let keys = Set(images.keys)
        for item in items where keys.contains(item.info) {
            return false
        }
        return true
    }

    /// Captures the images of the current menu bar items and returns a dictionary containing
    /// the images, keyed by the current menu bar item infos.
    func createImages(for section: MenuBarSection.Name, screen: NSScreen) async -> [MenuBarItemInfo: CGImage] {
        guard let appState else {
            return [:]
        }

        let items = await appState.itemManager.itemCache[section]

        var images = [MenuBarItemInfo: CGImage]()
        let backingScaleFactor = screen.backingScaleFactor
        let displayBounds = CGDisplayBounds(screen.displayID)
        let option: CGWindowImageOption = [.boundsIgnoreFraming, .bestResolution]
        let defaultItemThickness = NSStatusBar.system.thickness * backingScaleFactor

        var itemInfos = [CGWindowID: MenuBarItemInfo]()
        var itemFrames = [CGWindowID: CGRect]()
        var windowIDs = [CGWindowID]()
        var frame = CGRect.null

        for item in items {
            let windowID = item.windowID
            guard
                // Use the most up-to-date window frame.
                let itemFrame = Bridging.getWindowFrame(for: windowID),
                itemFrame.minY == displayBounds.minY
            else {
                continue
            }
            itemInfos[windowID] = item.info
            itemFrames[windowID] = itemFrame
            windowIDs.append(windowID)
            frame = frame.union(itemFrame)
        }

        if
            let compositeImage = ScreenCapture.captureWindows(windowIDs, option: option),
            CGFloat(compositeImage.width) == frame.width * backingScaleFactor
        {
            for windowID in windowIDs {
                guard
                    let itemInfo = itemInfos[windowID],
                    let itemFrame = itemFrames[windowID]
                else {
                    continue
                }

                let frame = CGRect(
                    x: (itemFrame.origin.x - frame.origin.x) * backingScaleFactor,
                    y: (itemFrame.origin.y - frame.origin.y) * backingScaleFactor,
                    width: itemFrame.width * backingScaleFactor,
                    height: itemFrame.height * backingScaleFactor
                )

                guard let itemImage = compositeImage.cropping(to: frame) else {
                    continue
                }

                images[itemInfo] = itemImage
            }
        } else {
            Logger.imageCache.warning("Composite image capture failed. Attempting to capturing items individually.")

            for windowID in windowIDs {
                guard
                    let itemInfo = itemInfos[windowID],
                    let itemFrame = itemFrames[windowID]
                else {
                    continue
                }

                let frame = CGRect(
                    x: 0,
                    y: ((itemFrame.height * backingScaleFactor) / 2) - (defaultItemThickness / 2),
                    width: itemFrame.width * backingScaleFactor,
                    height: defaultItemThickness
                )

                guard
                    let itemImage = ScreenCapture.captureWindow(windowID, option: option),
                    let croppedImage = itemImage.cropping(to: frame)
                else {
                    continue
                }

                images[itemInfo] = croppedImage
            }
        }

        return images
    }

    /// Updates the cache for the given sections, without checking whether caching is necessary.
    func updateCacheWithoutChecks(sections: [MenuBarSection.Name]) async {
        guard
            let appState,
            let screen = NSScreen.main
        else {
            return
        }

        var newImages = [MenuBarItemInfo: CGImage]()

        for section in sections {
            guard await !appState.itemManager.itemCache[section].isEmpty else {
                continue
            }
            let sectionImages = await createImages(for: section, screen: screen)
            guard !sectionImages.isEmpty else {
                Logger.imageCache.warning("Update image cache failed for \(section.logString)")
                continue
            }
            newImages.merge(sectionImages) { (_, new) in new }
        }

        await MainActor.run { [newImages] in
            images.merge(newImages) { (_, new) in new }
        }

        self.screen = screen
        self.menuBarHeight = screen.getMenuBarHeight()
    }

    /// Updates the cache for the given sections, if necessary.
    func updateCache(sections: [MenuBarSection.Name]) async {
        guard let appState else {
            return
        }

        let isIceBarPresented = await appState.navigationState.isIceBarPresented
        let isSearchPresented = await appState.navigationState.isSearchPresented

        if !isIceBarPresented && !isSearchPresented {
            guard await appState.navigationState.isAppFrontmost else {
                logSkippingCache(reason: "Ice Bar not visible, app not frontmost")
                return
            }
            guard await appState.navigationState.isSettingsPresented else {
                logSkippingCache(reason: "Ice Bar not visible, Settings not visible")
                return
            }
            guard case .menuBarLayout = await appState.navigationState.settingsNavigationIdentifier else {
                logSkippingCache(reason: "Ice Bar not visible, Settings visible but not on Menu Bar Layout")
                return
            }
        }

        guard await !appState.itemManager.isMovingItem else {
            logSkippingCache(reason: "an item is currently being moved")
            return
        }

        guard await !appState.itemManager.itemHasRecentlyMoved else {
            logSkippingCache(reason: "an item was recently moved")
            return
        }

        await updateCacheWithoutChecks(sections: sections)
    }

    /// Updates the cache for all sections, if necessary.
    func updateCache() async {
        guard let appState else {
            return
        }

        let isIceBarPresented = await appState.navigationState.isIceBarPresented
        let isSearchPresented = await appState.navigationState.isSearchPresented
        let isSettingsPresented = await appState.navigationState.isSettingsPresented

        var sectionsNeedingDisplay = [MenuBarSection.Name]()
        if isSettingsPresented || isSearchPresented {
            sectionsNeedingDisplay = MenuBarSection.Name.allCases
        } else if
            isIceBarPresented,
            let section = await appState.menuBarManager.iceBarPanel.currentSection
        {
            sectionsNeedingDisplay.append(section)
        }

        await updateCache(sections: sectionsNeedingDisplay)
    }

    /// 不支持屏幕录制权限时的替代方案：用每个图标所属 App 的图标渲染，
    /// 保证「菜单栏布局」页仍能看见上下分区并拖动排序。
    @MainActor
    private func updateFallbackImages() {
        guard let appState else {
            return
        }

        let screen = NSScreen.main
        let thickness = NSStatusBar.system.thickness * (screen?.backingScaleFactor ?? 2)

        // 先统计：同一来源出现多次时，要给图标加序号，避免看起来一模一样
        var totals = [String: Int]()
        for section in MenuBarSection.Name.allCases {
            for item in appState.itemManager.itemCache[section] {
                if let key = Self.sourceKey(for: item) {
                    totals[key, default: 0] += 1
                }
            }
        }

        var seen = [String: Int]()
        var newImages = [MenuBarItemInfo: CGImage]()

        for section in MenuBarSection.Name.allCases {
            for item in appState.itemManager.itemCache[section] {
                // 宽 1pt 左右的是分区控制条/分隔项；宽到几千 pt 的是藏栏自己的
                // HItem/AHItem 边界条。两者画出来都只会是个空壳，直接跳过。
                guard item.frame.width >= 8, item.frame.width <= 400 else {
                    continue
                }

                let key = Self.sourceKey(for: item)
                var badge: Int?
                if let key {
                    seen[key, default: 0] += 1
                    if (totals[key] ?? 0) > 1 {
                        badge = seen[key]
                    }
                }

                let rendered: CGImage?
                if let source = Self.fallbackImage(for: item) {
                    // 有可用图标：画图标（必要时加序号角标）
                    rendered = Self.render(image: source, height: thickness, badge: badge)
                } else if var label = Self.labelText(for: item) {
                    // 没有图标但有名字：画一个带名字的小胶囊，别留空壳
                    if let badge {
                        label += " \(badge)"
                    }
                    rendered = Self.render(label: label, height: thickness)
                } else {
                    // 既没有图标也没有名字（分隔符之类）：不画
                    rendered = nil
                }

                if let rendered {
                    newImages[item.info] = rendered
                }
            }
        }

        self.screen = screen
        self.menuBarHeight = NSStatusBar.system.thickness
        self.images = newImages
    }

    /// 判断两个图标是否「同源」，用于决定要不要加序号。
    private static func sourceKey(for item: MenuBarItem) -> String? {
        if item.info.namespace == .ice {
            return "ice"
        }
        if let bundleID = item.owningApplication?.bundleIdentifier {
            return bundleID
        }
        return item.ownerName
    }

    /// 系统模块没有自己的图标（都属于「控制中心」），按名字挑系统符号。
    private static func isSystemModule(_ item: MenuBarItem) -> Bool {
        let systemOwners: Set<String> = [
            "控制中心", "ControlCenter", "SystemUIServer",
            "Spotlight", "通知中心", "NotificationCenter",
            "Window Server", "WindowManager",
        ]
        if let name = item.ownerName, systemOwners.contains(name) {
            return true
        }
        if let bundleID = item.owningApplication?.bundleIdentifier,
           bundleID.hasPrefix("com.apple.controlcenter") || bundleID == "com.apple.systemuiserver" {
            return true
        }
        return false
    }

    /// 为一个菜单栏图标挑选替代用的图；返回 nil 表示该用文字标签。
    private static func fallbackImage(for item: MenuBarItem) -> NSImage? {
        if item.info.namespace == .ice {
            return NSApp.applicationIconImage
        }
        // 输入法菜单：系统给的 App 图标是个灰格子，看着像没图标
        if item.ownerName == "TextInputMenuAgent" {
            if let symbol = NSImage(systemSymbolName: "keyboard", accessibilityDescription: item.displayName) {
                return tintedWhite(symbol)
            }
        }
        if isSystemModule(item) {
            // 系统模块优先用按模块名挑的符号，这比"控制中心"那个通用图标清楚得多
            return systemSymbol(for: item)
        }
        if let app = item.owningApplication, let icon = app.icon {
            return icon
        }
        return systemSymbol(for: item)
    }

    /// 系统模块 → 系统符号。名称取自窗口名（BentoBox / Clock / Sound…），
    /// 因为这类项的 AX 标题通常是空的。
    private static func systemSymbol(for item: MenuBarItem) -> NSImage? {
        let rawName = (item.title ?? item.info.title).lowercased()
        let symbolName: String?
        switch rawName {
        case "clock", "time":
            symbolName = "clock"
        case "bentobox", "control center":
            symbolName = "switch.2"
        case "sound", "volume":
            symbolName = "speaker.wave.2"
        case "audiovideomodule", "audio":
            symbolName = "play.circle"
        case "nowplaying", "music":
            symbolName = "music.note"
        case "focusmodes", "focus":
            symbolName = "moon"
        case "siri":
            symbolName = "circle.hexagongrid.fill"
        case "wifi", "airport":
            symbolName = "wifi"
        case "bluetooth":
            symbolName = "dot.radiowaves.right"
        case "battery":
            symbolName = "battery.100"
        default:
            symbolName = nil
        }
        guard let symbolName else {
            return nil
        }
        guard let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: item.displayName) else {
            return nil
        }
        return tintedWhite(symbol)
    }

    /// 系统符号默认是黑色，菜单栏布局条底色偏深，统一染成白色。
    private static func tintedWhite(_ image: NSImage) -> NSImage {
        let size = image.size
        let tinted = NSImage(size: size)
        tinted.lockFocus()
        image.draw(in: CGRect(origin: .zero, size: size))
        NSColor.white.set()
        CGRect(origin: .zero, size: size).fill(using: .sourceIn)
        tinted.unlockFocus()
        tinted.isTemplate = false
        return tinted
    }

    /// 给没有图标的项用的文字标签。窗口名比 AX 标题更靠谱。
    private static func labelText(for item: MenuBarItem) -> String? {
        let candidates: [String?] = [item.title, item.info.title, item.displayName]
        for candidate in candidates {
            guard let candidate else {
                continue
            }
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.lowercased() != "unknown" else {
                continue
            }
            // 分隔符、占位项没有可读名字
            guard trimmed.count > 1 else {
                continue
            }
            return trimmed
        }
        return nil
    }

    /// 把 NSImage 按目标高度渲染成 CGImage，可选在右下角叠加序号角标。
    private static func render(image: NSImage, height: CGFloat, badge: Int? = nil) -> CGImage? {
        let targetHeight = max(height, 1)
        let size = image.size
        guard size.width > 0, size.height > 0 else {
            return nil
        }
        let ratio = size.width / size.height
        let targetWidth = (targetHeight * ratio).rounded()

        guard let ctx = CGContext(
            data: nil,
            width: Int(targetWidth),
            height: Int(targetHeight),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        image.draw(in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))

        if let badge {
            drawBadge(badge, in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight),
                      scale: targetHeight / NSStatusBar.system.thickness)
        }

        NSGraphicsContext.current = previous
        return ctx.makeImage()
    }

    /// 在右下角画一个小圆，里面写序号。
    private static func drawBadge(_ number: Int, in rect: CGRect, scale: CGFloat) {
        let diameter = max(9 * scale, rect.height * 0.5)
        let badgeRect = CGRect(
            x: rect.maxX - diameter,
            y: rect.minY,
            width: diameter,
            height: diameter
        )
        let circle = NSBezierPath(ovalIn: badgeRect)
        NSColor(white: 0.15, alpha: 0.92).setFill()
        circle.fill()

        let text = "\(number)" as NSString
        let fontSize = diameter * 0.66
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: NSColor.white,
        ]
        let textSize = text.size(withAttributes: attributes)
        text.draw(
            at: CGPoint(
                x: badgeRect.midX - textSize.width / 2,
                y: badgeRect.midY - textSize.height / 2
            ),
            withAttributes: attributes
        )
    }

    /// 把文字画成一个圆角胶囊，用于没有图标的项。
    private static func render(label: String, height: CGFloat) -> CGImage? {
        let targetHeight = max(height, 1)
        let fontSize = targetHeight * 0.48
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let text = label as NSString
        var textSize = text.size(withAttributes: attributes)
        let paddingX = targetHeight * 0.3
        let targetWidth = min(textSize.width + paddingX * 2, targetHeight * 5)
        if textSize.width + paddingX * 2 > targetWidth {
            textSize.width = targetWidth - paddingX * 2
        }

        guard let ctx = CGContext(
            data: nil,
            width: Int(targetWidth),
            height: Int(targetHeight),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

        let pill = NSBezierPath(
            roundedRect: CGRect(x: 0, y: targetHeight * 0.1, width: targetWidth, height: targetHeight * 0.8),
            xRadius: targetHeight * 0.25,
            yRadius: targetHeight * 0.25
        )
        NSColor(white: 0.1, alpha: 0.55).setFill()
        pill.fill()

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.alignment = .center
        var drawAttributes = attributes
        drawAttributes[.paragraphStyle] = paragraph
        let drawRect = CGRect(
            x: paddingX / 2,
            y: (targetHeight - textSize.height) / 2,
            width: targetWidth - paddingX,
            height: textSize.height
        )
        text.draw(in: drawRect, withAttributes: drawAttributes)

        NSGraphicsContext.current = previous
        return ctx.makeImage()
    }
}

// MARK: - Logger

private extension Logger {
    static let imageCache = Logger(category: "MenuBarItemImageCache")
}
