import AppKit
import SwiftUI

/// 各处共用的小工具：剪贴板、截图、浮窗、辅助功能读属性、后台写文件、出错说明。

/// 只带一句说明的错误。
struct AppError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

extension NSPasteboard {
    /// 清空剪贴板，放进一段文字。
    func copy(_ text: String) {
        clearContents()
        setString(text, forType: .string)
    }
}

extension NSView {
    /// 把视图画成 PNG 写到文件（自测截图用）。
    func writePNG(to url: URL) {
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return }
        cacheDisplay(in: bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// 不激活 App 的浮动面板。`acceptsKey` 为 true 时能接收键盘（Esc 交给 onEscape）。
final class FloatingPanel: NSPanel {
    var onEscape: (() -> Void)?
    var acceptsKey = false

    override var canBecomeKey: Bool { acceptsKey }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onEscape?() }

    static func make(size: NSSize, level: NSWindow.Level, key: Bool, resizable: Bool = false,
                     behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]) -> FloatingPanel {
        let panel = FloatingPanel(contentRect: NSRect(origin: .zero, size: size),
                                  styleMask: resizable ? [.borderless, .resizable, .nonactivatingPanel] : [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
        panel.acceptsKey = key
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = level
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = behavior
        return panel
    }

    /// 某个点所在的屏幕（找不到时用主屏）。
    static func screen(containing point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
    }
}

/// 窗口不是当前窗口时，第一次点击也直接交给按钮，而不是只用来激活窗口。
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// 辅助功能接口的读属性。
enum AX {
    static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    static func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = value(parent, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        value(element, attribute) as? String
    }

    static func children(_ parent: AXUIElement) -> [AXUIElement] {
        guard let array = value(parent, kAXChildrenAttribute) as? [AnyObject] else { return [] }
        return array.filter { CFGetTypeID($0) == AXUIElementGetTypeID() }.map { $0 as! AXUIElement }
    }

    /// AXValue 里的结构体（CFRange、CGPoint、CGSize、CGRect）。
    static func unpack<T>(_ ref: CFTypeRef?, _ type: AXValueType, as _: T.Type, empty: T) -> T? {
        guard let ref, CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        var result = empty
        return AXValueGetValue(ref as! AXValue, type, &result) ? result : nil
    }

    static func range(_ element: AXUIElement, _ attribute: String = kAXSelectedTextRangeAttribute) -> CFRange? {
        unpack(value(element, attribute), .cfRange, as: CFRange.self, empty: CFRange())
    }

    static func parameterized(_ element: AXUIElement, _ attribute: String, _ parameter: CFTypeRef) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, attribute as CFString, parameter, &value) == .success else { return nil }
        return value
    }

    /// 辅助功能用左上角为原点的坐标，换成 Cocoa 坐标（原点在主屏左下角）。
    static func cocoaRect(_ rect: CGRect) -> NSRect? {
        guard let primary = NSScreen.screens.first else { return nil }
        return NSRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }
}

/// 在后台串行队列上写 JSON 文件：主线程只交出数据，编码和写盘都不在主线程；连着几次写只写最新的一份。
/// 进程退出前（包括自测里直接 exit）会把还没写的写完。
/// 读写 JSON：一个文件，或 UserDefaults 里的一项。读不到返回 nil，写失败不报错。
enum JSONStore {
    static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    static func save<T: Encodable>(_ value: T, to url: URL) {
        if let data = try? JSONEncoder().encode(value) { try? data.write(to: url, options: .atomic) }
    }

    static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    static func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }
}

extension Array where Element: Identifiable {
    /// 存下来的列表补上新版本增加的内置项（按 id）。
    func adding(missing defaults: [Element]) -> [Element] {
        let ids = Set(map(\.id))
        return self + defaults.filter { !ids.contains($0.id) }
    }
}

final class BackgroundFile<Value: Encodable>: @unchecked Sendable {
    private let url: URL
    private let lock = NSLock()
    private var pending: Value?
    private var scheduled = false
    private static var queue: DispatchQueue { BackgroundFiles.queue }

    init(_ url: URL) {
        self.url = url
        BackgroundFiles.registerExitFlush()
    }

    func save(_ value: Value) {
        lock.lock()
        pending = value
        let schedule = !scheduled
        scheduled = true
        lock.unlock()
        guard schedule else { return }
        Self.queue.async { self.writePending() }
    }

    private func writePending() {
        lock.lock()
        let value = pending
        pending = nil
        scheduled = false
        lock.unlock()
        guard let value, let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

enum BackgroundFiles {
    static let queue = DispatchQueue(label: "com.local.fanyi.files", qos: .utility)
    private static let once: Void = { atexit { BackgroundFiles.flush() } }()

    static func registerExitFlush() { _ = once }

    /// 等排队的写盘都做完。
    static func flush() { queue.sync {} }
}
