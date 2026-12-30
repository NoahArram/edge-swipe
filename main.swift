// Either Command + one finger on a trackpad side edge: left = brightness, right = volume.
// Idle cost: one listen-only flagsChanged tap. Multitouch and the second tap run only while Command is held.
import Cocoa

let commandBits: [Int64: UInt64] = [55: 0x8, 54: 0x10] // key code to NX_DEVICE[LR]CMDKEYMASK

func log(_ message: String) {
    FileHandle.standardError.write("\(Date().ISO8601Format()) \(message)\n".data(using: .utf8)!)
}
let debug = UserDefaults.standard.bool(forKey: "debug")

// MARK: - MultitouchSupport (private)

struct MTPoint { var x, y: Float }
struct MTTouch {
    var frame: Int32
    var timestamp: Double
    var identifier, state, fingerID, handID: Int32
    var position, velocity: MTPoint
    var size: Float
    var unused1: Int32
    var angle, majorAxis, minorAxis: Float
    var absolutePosition, absoluteVelocity: MTPoint
    var unused2, unused3: Int32
    var density: Float
}

typealias MTDevice = UnsafeMutableRawPointer
typealias FrameCallback = @convention(c) (MTDevice, UnsafeRawPointer?, Int32, Double, Int32) -> Int32

final class Multitouch {
    private let library = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    private func symbol<T>(_ name: String, _ type: T.Type) -> T {
        guard let pointer = dlsym(library, name) else { fatalError("MultitouchSupport has no \(name)") }
        return unsafeBitCast(pointer, to: type)
    }
    private lazy var createList = symbol("MTDeviceCreateList", (@convention(c) () -> Unmanaged<CFArray>?).self)
    private lazy var register = symbol("MTRegisterContactFrameCallback", (@convention(c) (MTDevice, FrameCallback) -> Void).self)
    private lazy var unregister = symbol("MTUnregisterContactFrameCallback", (@convention(c) (MTDevice, FrameCallback) -> Void).self)
    private lazy var deviceStart = symbol("MTDeviceStart", (@convention(c) (MTDevice, Int32) -> Int32).self)
    private lazy var deviceStop = symbol("MTDeviceStop", (@convention(c) (MTDevice) -> Int32).self)

    private let queue = DispatchQueue(label: "multitouch") // start and stop stay ordered, off the main thread
    private var devices: CFArray?

    private func each(_ list: CFArray, _ body: (MTDevice) -> Void) {
        for i in 0..<CFArrayGetCount(list) { body(MTDevice(mutating: CFArrayGetValueAtIndex(list, i)!)) }
    }

    /// Devices are listed afresh on every start, so trackpads reconnected after sleep are picked up.
    func start(_ callback: @escaping FrameCallback) {
        queue.async { [self] in
            guard devices == nil else { return }
            guard let list = createList()?.takeRetainedValue() else { return log("no multitouch devices") }
            devices = list
            each(list) { register($0, callback); _ = deviceStart($0, 0) }
            if debug { log("multitouch started on \(CFArrayGetCount(list)) device(s)") }
        }
    }

    /// MTDeviceStop has been reported to hang around sleep/wake. If it does, exit and let launchd restart us.
    func stop(_ callback: @escaping FrameCallback) {
        queue.async { [self] in
            guard let list = devices else { return }
            let watchdog = DispatchWorkItem { log("MTDeviceStop hung; restarting"); exit(1) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 2, execute: watchdog)
            each(list) { unregister($0, callback); _ = deviceStop($0) }
            devices = nil
            watchdog.cancel()
        }
    }
}

// MARK: - Levels

/// Posts the same event a media key does, so macOS draws its own overlay.
func press(_ key: Int) {
    for state in [0xA, 0xB] { // down, up
        let event = NSEvent.otherEvent(
            with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)), timestamp: 0,
            windowNumber: 0, context: nil, subtype: 8, data1: key << 16 | state << 8, data2: -1)?.cgEvent
        event?.flags = CGEventFlags(rawValue: UInt64(state << 8)) // without the held Command
        event?.post(tap: .cghidEventTap)
    }
}

// NX_KEYTYPE_*
let soundUp = 0, soundDown = 1, brightnessUp = 2, brightnessDown = 3

// MARK: - Controller

let frameCallback: FrameCallback = { _, pointer, count, _, _ in
    var fingers: [Finger] = []
    if let pointer {
        for i in 0..<Int(count) {
            let touch = pointer.load(fromByteOffset: i * MemoryLayout<MTTouch>.stride, as: MTTouch.self)
            if touch.state == 3 || touch.state == 4 { // making contact, touching
                fingers.append(Finger(id: touch.identifier, x: touch.position.x, y: touch.position.y))
            }
        }
    }
    DispatchQueue.main.async { controller.frame(fingers) }
    return 0
}

final class Controller {
    private let multitouch = Multitouch()
    private var gesture = EdgeGesture()
    private var idleTap: CFMachPort?
    private var activeTap: CFMachPort?
    private var active = false
    private var touching = 0 // only for the debug log
    private var pending: DispatchWorkItem?
    private var frozenAt: CGPoint?
    private var swallowedButtons = Set<Int64>()

    var ready: Bool { idleTap != nil }

    func start() {
        guard idleTap == nil, AXIsProcessTrusted() else { return }
        idleTap = makeTap(.listenOnly, [.flagsChanged]) { _, type, event, _ in
            controller.flags(type, event)
            return Unmanaged.passUnretained(event)
        }
        activeTap = makeTap(.defaultTap, [.keyDown, .flagsChanged, .mouseMoved, .scrollWheel, .leftMouseDown,
                                          .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp,
                                          .rightMouseDragged]) { _, type, event, _ in
            controller.filter(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        if let activeTap { CGEvent.tapEnable(tap: activeTap, enable: false) }
        log(idleTap != nil && activeTap != nil ? "ready" : "could not create event taps (Input Monitoring?)")
    }

    private func makeTap(_ options: CGEventTapOptions, _ types: [CGEventType], _ callback: CGEventTapCallBack) -> CFMachPort? {
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: options,
                                          eventsOfInterest: mask, callback: callback, userInfo: nil) else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        return tap
    }

    private var commandIsDown: Bool { commandBits.keys.contains { CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) } }

    /// Keys and clicks so far. A change means Command is being used for something else (Cmd+C, Cmd+click).
    private var inputCount: UInt32 {
        [CGEventType.keyDown, .leftMouseDown, .rightMouseDown]
            .reduce(0) { $0 &+ CGEventSource.counterForEventType(.hidSystemState, eventType: $1) }
    }

    fileprivate func flags(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let idleTap { CGEvent.tapEnable(tap: idleTap, enable: true) }
            return
        }
        let flags = event.flags
        if debug { log("flags key=\(event.getIntegerValueField(.keyboardEventKeycode)) raw=\(String(flags.rawValue, radix: 16)) active=\(active)") }
        let otherModifiers = !flags.intersection([.maskShift, .maskControl, .maskAlternate]).isEmpty
        if flags.rawValue & 0x18 == 0 || otherModifiers { return deactivate() }
        guard commandBits[event.getIntegerValueField(.keyboardEventKeycode)] != nil, !active else { return }
        pending?.cancel()
        let before = inputCount
        let work = DispatchWorkItem { [self] in
            if debug { log("after 100ms: commandDown=\(commandIsDown) otherInput=\(inputCount != before)") }
            if commandIsDown, inputCount == before { activate() }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    private func activate() {
        let defaults = UserDefaults.standard
        gesture = EdgeGesture()
        if defaults.float(forKey: "edge") > 0 { gesture.edge = defaults.float(forKey: "edge") }
        if defaults.float(forKey: "step") > 0 { gesture.step = defaults.float(forKey: "step") }
        active = true
        if let activeTap { CGEvent.tapEnable(tap: activeTap, enable: true) }
        multitouch.start(frameCallback)
    }

    func deactivate() {
        pending?.cancel()
        guard active else { return }
        active = false
        unfreeze()
        swallowedButtons = []
        if let activeTap { CGEvent.tapEnable(tap: activeTap, enable: false) }
        multitouch.stop(frameCallback)
    }

    fileprivate func frame(_ fingers: [Finger]) {
        guard active else { return }
        guard commandIsDown else { return deactivate() } // a missed release must not leave the pointer stuck
        if debug, fingers.count != touching {
            touching = fingers.count
            log("touches " + fingers.map { String(format: "id=%d x=%.3f y=%.3f", $0.id, $0.x, $0.y) }.joined(separator: " | "))
        }
        let steps = gesture.update(fingers)
        if gesture.side == nil { return unfreeze() }
        freeze()
        guard steps != 0 else { return }
        let key = gesture.side == .left ? (steps > 0 ? brightnessUp : brightnessDown) : (steps > 0 ? soundUp : soundDown)
        if debug { log("\(gesture.side!) \(steps)") }
        for _ in 0..<abs(steps) { press(key) }
    }

    private func freeze() {
        guard frozenAt == nil else { return }
        frozenAt = CGEvent(source: nil)?.location
        CGAssociateMouseAndMouseCursorPosition(0)
    }

    private func unfreeze() {
        guard frozenAt != nil else { return }
        frozenAt = nil
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    /// Returns true to swallow. Only swipes in progress swallow anything.
    fileprivate func filter(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if active, let activeTap { CGEvent.tapEnable(tap: activeTap, enable: true) }
            return false
        case .keyDown:
            deactivate()
            return false
        case .flagsChanged:
            return false
        case .leftMouseDown, .rightMouseDown:
            guard frozenAt != nil else { return false }
            swallowedButtons.insert(event.getIntegerValueField(.mouseEventButtonNumber))
            return true
        case .leftMouseUp, .rightMouseUp:
            return swallowedButtons.remove(event.getIntegerValueField(.mouseEventButtonNumber)) != nil
        default:
            guard let point = frozenAt else { return false }
            if !commandIsDown { deactivate(); return false }
            // Disassociation alone is not honoured for every background app, so also pin the pointer.
            if type != .scrollWheel { CGWarpMouseCursorPosition(point) }
            return true
        }
    }
}

precondition(MemoryLayout<MTTouch>.stride == 96, "MTTouch layout changed")
let controller = Controller()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

// Accessibility granted later: the system announces it, so there is nothing to poll.
DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.accessibility.api"), object: nil, queue: .main) { _ in
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { controller.start() }
}
NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
    controller.deactivate()
}
if !AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) {
    log("waiting for Accessibility")
}
controller.start()
app.run()
