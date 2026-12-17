// 验证用的驱动工具：用真实的鼠标、键盘事件操作指定进程的窗口，并读它的辅助功能树。
// 由 fanyi-verify 编译和调用，用法见 SKILL.md。需要终端所在的 App 有「辅助功能」权限。
import AppKit
import ApplicationServices

func fail(_ message: String) -> Never { FileHandle.standardError.write(Data((message + "\n").utf8)); exit(1) }

struct Node {
    let role: String
    let labels: [String]
    let value: String
    let frame: CGRect
    let depth: Int
}

func attr<T>(_ element: AXUIElement, _ name: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value as? T
}

func frame(of element: AXUIElement) -> CGRect {
    var position = CGPoint.zero, size = CGSize.zero
    if let p: AXValue = attr(element, kAXPositionAttribute) { AXValueGetValue(p, .cgPoint, &position) }
    if let s: AXValue = attr(element, kAXSizeAttribute) { AXValueGetValue(s, .cgSize, &size) }
    return CGRect(origin: position, size: size)
}

func walk(_ element: AXUIElement, depth: Int, into nodes: inout [Node]) {
    let labels = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, kAXPlaceholderValueAttribute, kAXIdentifierAttribute]
        .compactMap { attr(element, $0) as String? }.filter { !$0.isEmpty }
    let raw: Any? = attr(element, kAXValueAttribute)
    let value = (raw as? String) ?? (raw as? NSNumber)?.stringValue ?? ""
    nodes.append(Node(role: attr(element, kAXRoleAttribute) ?? "?", labels: labels, value: value,
                      frame: frame(of: element), depth: depth))
    guard depth < 40, let children: [AXUIElement] = attr(element, kAXChildrenAttribute) else { return }
    for child in children { walk(child, depth: depth + 1, into: &nodes) }
}

func nodes(pid: pid_t) -> [Node] {
    guard AXIsProcessTrusted() else { fail("没有辅助功能权限：给运行这个命令的终端 App 打开 系统设置 → 隐私与安全性 → 辅助功能") }
    let app = AXUIElementCreateApplication(pid)
    var all: [Node] = []
    for window in (attr(app, kAXWindowsAttribute) as [AXUIElement]?) ?? [] { walk(window, depth: 0, into: &all) }
    return all
}

/// 按文字找一个元素：标题、描述、帮助、占位符、标识或值里包含它；可以用「角色:文字」限定角色（如 AXButton:固定）。
func find(pid: pid_t, _ query: String) -> Node {
    var role: String?, text = query
    if query.hasPrefix("AX"), let colon = query.firstIndex(of: ":") {
        role = String(query[..<colon]); text = String(query[query.index(after: colon)...])
    }
    let matches = nodes(pid: pid).filter { node in
        (role == nil || node.role == role) && node.frame.width > 0
            && (node.labels + [node.value]).contains { $0.contains(text) }
    }
    // 同一段文字常同时挂在容器和它里面的控件上：取最里面（最小）的那个
    guard let hit = matches.min(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else {
        fail("没找到包含「\(query)」的元素；先跑 tree 看有哪些")
    }
    return hit
}

func click(at point: CGPoint) {
    for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(80_000)
    }
}

let keyCodes: [String: CGKeyCode] = ["return": 36, "escape": 53, "tab": 48, "delete": 51, "space": 49,
                                     "a": 0, "c": 8, "v": 9, "x": 7, "z": 6, "w": 13, "f": 3, ",": 43,
                                     "up": 126, "down": 125, "left": 123, "right": 124]

func press(_ spec: String) {
    var flags: CGEventFlags = []
    var parts = spec.lowercased().split(separator: "+").map(String.init)
    let key = parts.removeLast()
    for part in parts {
        switch part {
        case "cmd": flags.insert(.maskCommand)
        case "opt": flags.insert(.maskAlternate)
        case "ctrl": flags.insert(.maskControl)
        case "shift": flags.insert(.maskShift)
        default: fail("不认识的修饰键：\(part)")
        }
    }
    guard let code = keyCodes[key] else { fail("不认识的键：\(key)（支持 \(keyCodes.keys.sorted().joined(separator: " "))）") }
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
        usleep(40_000)
    }
}

/// 逐字发出 Unicode 按键事件（不经过输入法，中文也能打）。
func type(_ text: String) {
    for character in text {
        let units = Array(String(character).utf16)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
            event?.flags = []
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            event?.post(tap: .cghidEventTap)
            usleep(12_000)
        }
    }
}

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { fail("用法：axdrive tree|text|frame|click|click-at|type|key …") }
func arg(_ index: Int) -> String {
    guard args.count > index else { fail("缺参数") }
    return args[index]
}
func pid() -> pid_t {
    guard let value = pid_t(arg(1)) else { fail("pid 不对") }
    return value
}

switch command {
case "tree":
    for node in nodes(pid: pid()) {
        let f = node.frame
        let text = (node.labels + (node.value.isEmpty ? [] : ["=" + node.value])).joined(separator: " | ")
        print(String(repeating: "  ", count: node.depth) + "\(node.role) [\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))] \(text.replacingOccurrences(of: "\n", with: "⏎"))")
    }
case "text":
    // 窗口里所有看得见的文字，一行一个：用来断言“出现了什么”
    for node in nodes(pid: pid()) where node.role == "AXStaticText" || node.role == "AXTextField" || node.role == "AXTextArea" {
        let text = node.value.isEmpty ? node.labels.first ?? "" : node.value
        if !text.isEmpty { print(text) }
    }
case "frame":
    // 第一个窗口在屏幕上的位置：x,y,w,h（左上角为原点），给 screencapture -R 用
    guard AXIsProcessTrusted() else { fail("没有辅助功能权限") }
    let windows: [AXUIElement]? = attr(AXUIElementCreateApplication(pid()), kAXWindowsAttribute)
    guard let window = windows?.first else { fail("这个进程没有窗口") }
    let f = frame(of: window)
    print("\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height))")
case "click":
    let node = find(pid: pid(), arg(2))
    click(at: CGPoint(x: node.frame.midX, y: node.frame.midY))
    print("点了 \(node.role) \(node.labels.first ?? node.value) @ \(Int(node.frame.midX)),\(Int(node.frame.midY))")
case "click-at":
    click(at: CGPoint(x: Double(arg(1)) ?? 0, y: Double(arg(2)) ?? 0))
case "type": type(arg(1))
case "key": press(arg(1))
default: fail("不认识的命令：\(command)")
}
