import AppKit
import Carbon

/// IMK 经常收不到 flagsChanged。全局监听只在 IMK 没接到同一下时补上，不做防抖。
enum ShiftTapMonitor {
    private static var monitor: Any?
    private static var meifengSelected = false
    // IMK 刚处理过同一下，全局监听立刻跳过，不是给用户防抖。
    static var imkHandledAt: TimeInterval = 0

    static func install() {
        guard monitor == nil else { return }
        refreshSelected()
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { _ in
            refreshSelected()
        }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { event in
            guard meifengSelected else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if now - imkHandledAt < 0.03 { return }
            let run = { MeifengInputController.applyShiftFlags(event) }
            if Thread.isMainThread {
                run()
            } else {
                DispatchQueue.main.sync(execute: run)
            }
        }
    }

    static func noteIMKFlagsChanged() {
        imkHandledAt = ProcessInfo.processInfo.systemUptime
    }

    private static func refreshSelected() {
        let source = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        guard let ptr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else {
            meifengSelected = false
            return
        }
        let id = Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
        meifengSelected = id.hasPrefix("cn.kylebing.inputmethod.meifengwubi")
    }
}
