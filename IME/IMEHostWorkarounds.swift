import AppKit
import ApplicationServices

/// 部分宿主（腾讯系）在切换输入法时会崩，见鼠须管 #951。
/// 崩溃栈在 `_selectCurrentInputSource`，与候选几何查询无关；定位仍走 IMK attributes。
enum IMEHostWorkarounds {
    private static let fragileTextInputHosts: Set<String> = [
        "com.tencent.WeWorkMac",
        "com.tencent.xinWeChat",
    ]

    // 上次从 IMK / AX 拿到的有效光标，零矩形时用来稳住候选窗。
    private static var lastValidCaretRect: NSRect?

    static func frontmostBundleID() -> String? {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    private static func isFragileHost(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return fragileTextInputHosts.contains(bundleID)
    }

    /// 切入该 App 时不要再次 TISSelect，否则宿主可能在 `_selectCurrentInputSource` 里崩。
    static func skipsAutomaticInputSourceReselect(for bundleID: String?) -> Bool {
        isFragileHost(bundleID)
    }

    /// 失活时少碰客户端（clearMarkedText / 主动光标提示），避免脆弱 TextInput 栈再崩。
    static func skipsClientTeardown(for bundleID: String? = frontmostBundleID()) -> Bool {
        isFragileHost(bundleID)
    }

    /// 兼容旧调用名：不再跳过几何查询（微信里跳过会退到鼠标位置）。
    static func skipsClientGeometry(for bundleID: String? = frontmostBundleID()) -> Bool {
        // 保留符号给旧调用点；行为改为与 skipsClientTeardown 一致（仅影响失活/提示，不挡定位）。
        skipsClientTeardown(for: bundleID)
    }

    // 记录一次有效锚点，供后续零矩形回退。
    static func rememberValidCaretRect(_ rect: NSRect) {
        guard isUsableCaretRect(rect) else { return }
        lastValidCaretRect = rect
    }

    static func isUsableCaretRect(_ rect: NSRect) -> Bool {
        !(rect.origin == .zero && rect.width == 0 && rect.height == 0)
    }

    /// 几何失败时的锚点：上次有效光标 → 焦点控件框 → 鼠标（最后手段）。
    static func fallbackCaretRect(height: CGFloat = 16) -> NSRect {
        if let last = lastValidCaretRect, isUsableCaretRect(last) {
            return last
        }
        if let ax = focusedElementAnchorRect(height: height) {
            rememberValidCaretRect(ax)
            return ax
        }
        let p = NSEvent.mouseLocation
        return NSRect(x: p.x, y: p.y, width: 1, height: height)
    }

    // Accessibility 焦点框（屏幕坐标已转成 AppKit）。精确 caret 拿不到时，贴输入框底部左侧。
    private static func focusedElementAnchorRect(height: CGFloat) -> NSRect? {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        ) == .success,
            let focused = focusedRef else {
            return nil
        }
        let element = focused as! AXUIElement

        if let caret = caretRect(from: element, height: height) {
            return caret
        }
        return frameAnchorRect(from: element, height: height)
    }

    private static func caretRect(from element: AXUIElement, height: CGFloat) -> NSRect? {
        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &rangeRef
        ) == .success,
            let rangeValue = rangeRef,
            CFGetTypeID(rangeValue) == AXValueGetTypeID() else {
            return nil
        }
        let axRange = rangeValue as! AXValue
        var range = CFRange()
        guard AXValueGetValue(axRange, .cfRange, &range) else { return nil }

        var boundsRef: CFTypeRef?
        let boundsErr = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            axRange,
            &boundsRef
        )
        guard boundsErr == .success,
            let boundsValue = boundsRef,
            CFGetTypeID(boundsValue) == AXValueGetTypeID() else {
            return nil
        }
        var cgRect = CGRect.zero
        guard AXValueGetValue(boundsValue as! AXValue, .cgRect, &cgRect),
              cgRect.width.isFinite, cgRect.height.isFinite else {
            return nil
        }
        // 零宽选区时 bounds 常是 caret；高度过小则垫一下。
        var rect = appKitRect(fromQuartz: cgRect)
        if rect.height < 1 { rect.size.height = height }
        if rect.width < 1 { rect.size.width = 1 }
        return isUsableCaretRect(rect) ? rect : nil
    }

    private static func frameAnchorRect(from element: AXUIElement, height: CGFloat) -> NSRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            kAXPositionAttribute as CFString,
            &posRef
        ) == .success,
            AXUIElementCopyAttributeValue(
                element,
                kAXSizeAttribute as CFString,
                &sizeRef
            ) == .success,
            let posValue = posRef,
            let sizeValue = sizeRef,
            CFGetTypeID(posValue) == AXValueGetTypeID(),
            CFGetTypeID(sizeValue) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posValue as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size),
              size.width > 1, size.height > 1 else {
            return nil
        }
        // 贴焦点控件左下内侧，比跟鼠标跑合理得多。
        let quartz = CGRect(
            x: point.x + 4,
            y: point.y + max(size.height - height, 0),
            width: 1,
            height: height
        )
        return appKitRect(fromQuartz: quartz)
    }

    // AX 是左上原点，AppKit 屏坐标是左下原点。
    private static func appKitRect(fromQuartz rect: CGRect) -> NSRect {
        let screenHeight = NSScreen.screens.map(\.frame.maxY).max() ?? NSScreen.main?.frame.maxY ?? 0
        return NSRect(
            x: rect.origin.x,
            y: screenHeight - rect.origin.y - rect.height,
            width: rect.width,
            height: rect.height
        )
    }
}
