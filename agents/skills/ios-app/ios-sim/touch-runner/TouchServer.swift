import XCTest

/// A UI test that never ends. It takes one command per connection, as touch.sh sends them.
final class TouchServer: XCTestCase {
    func testServe() throws {
        continueAfterFailure = true
        let environment = ProcessInfo.processInfo.environment
        let port = try XCTUnwrap(environment["IOS_TOUCH_PORT"].flatMap(UInt16.init))
        let device = Device(app: try XCTUnwrap(environment["IOS_TOUCH_APP"]))
        let id = try XCTUnwrap(environment["IOS_TOUCH_ID"])
        let listener = try Listener(port: port)
        Thread.detachNewThread {
            while true {
                let connection = listener.accept()
                let request = connection.readLine()
                let reply: Reply = request == "ping" ? .text(id) : DispatchQueue.main.sync {
                    Command.parse(request).map { $0.run(on: device) } ?? .failure("unknown command: \(request)")
                }
                connection.write(reply.text)
                connection.close()
            }
        }
        while true {
            RunLoop.main.run(mode: .default, before: .distantFuture)
        }
    }
}

struct Device {
    let app: XCUIApplication
    let springboard = XCUIApplication.leavingAlertsOpen("com.apple.springboard")

    init(app bundleIdentifier: String) {
        app = .leavingAlertsOpen(bundleIdentifier)
    }

    var front: XCUIApplication {
        app.state == .runningForeground ? app : springboard
    }

    func shown() throws -> Shown {
        Shown(try (alert.map { [$0] } ?? []).map { try $0.snapshot() } + [front.snapshot()], on: springboard.frame)
    }

    var alert: XCUIElement? {
        let alert = springboard.alerts.firstMatch
        return alert.exists ? alert : nil
    }

    func screen(_ point: Point) -> XCUICoordinate {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: point.x, dy: point.y))
    }
}

private extension XCUIApplication {
    static func leavingAlertsOpen(_ bundleIdentifier: String) -> XCUIApplication {
        let application = XCUIApplication(bundleIdentifier: bundleIdentifier)
        // XCTest would otherwise tap a system alert away before the next touch.
        application.setValue(true, forKey: "doesNotHandleUIInterruptions")
        return application
    }
}

enum Reply {
    case done
    case text(String)
    case failure(String)

    var text: String {
        switch self {
        case .done: return "ok\n"
        case .text(let text): return "ok\n\(text)\n"
        case .failure(let message): return "error: \(message)\n"
        }
    }
}

struct Point {
    let x: Double
    let y: Double
}

enum Command {
    case tap(Point)
    case doubleTap(Point)
    case pinch(scale: Double, seconds: Double)
    case tapLabel(String)
    case type(String)
    case longPress(Point, seconds: Double)
    case swipe(from: Point, to: Point, seconds: Double, hold: Double)
    case turn(UIDeviceOrientation)
    case background(seconds: Double)
    case tree
    case waitFor(String, seconds: Double)
    case waitUntilGone(String, seconds: Double)
    case waitUntilStill(for: Double, seconds: Double)

    static let longestWait = 100.0
    static let orientations: [String: UIDeviceOrientation] = [
        "portrait": .portrait,
        "landscape-left": .landscapeLeft,
        "landscape-right": .landscapeRight,
    ]

    static func parse(_ line: String) -> Command? {
        let words = line.split(separator: " ").map(String.init)
        guard let name = words.first else { return nil }
        let arguments = Array(words.dropFirst())
        let numbers = arguments.compactMap(Double.init)
        guard ["tap-label", "type", "turn", "wait-for", "wait-gone"].contains(name) || numbers.count == arguments.count else { return nil }
        switch (name, numbers.count) {
        case ("tree", 0): return .tree
        case ("background", 1) where numbers[0] >= 0 && numbers[0] <= 60: return .background(seconds: numbers[0])
        case ("tap", 2): return .tap(Point(x: numbers[0], y: numbers[1]))
        case ("double-tap", 2): return .doubleTap(Point(x: numbers[0], y: numbers[1]))
        case ("pinch", 1) where numbers[0] > 0: return .pinch(scale: numbers[0], seconds: 0.5)
        case ("pinch", 2) where numbers[0] > 0: return .pinch(scale: numbers[0], seconds: numbers[1])
        case ("tap-label", _) where !arguments.isEmpty: return .tapLabel(arguments.joined(separator: " "))
        case ("type", _) where !arguments.isEmpty: return .type(String(line.dropFirst("type ".count)).replacingOccurrences(of: "\\n", with: "\n"))
        case ("wait-for", _), ("wait-gone", _):
            guard arguments.count > 1, let seconds = Double(arguments[0]), (0...longestWait).contains(seconds) else { return nil }
            let text = arguments.dropFirst().joined(separator: " ")
            return name == "wait-for" ? .waitFor(text, seconds: seconds) : .waitUntilGone(text, seconds: seconds)
        case ("wait-still", 1...2) where (0...longestWait).contains(numbers[0]):
            return .waitUntilStill(for: numbers.count > 1 ? numbers[1] : 0.4, seconds: numbers[0])
        case ("turn", _) where arguments.count == 1: return orientations[arguments[0]].map(Command.turn)
        case ("long-press", 2): return .longPress(Point(x: numbers[0], y: numbers[1]), seconds: 1)
        case ("long-press", 3): return .longPress(Point(x: numbers[0], y: numbers[1]), seconds: numbers[2])
        case ("swipe", 4...6):
            return .swipe(
                from: Point(x: numbers[0], y: numbers[1]),
                to: Point(x: numbers[2], y: numbers[3]),
                seconds: numbers.count > 4 ? numbers[4] : 0.3,
                hold: numbers.count > 5 ? numbers[5] : 0
            )
        default: return nil
        }
    }

    func run(on device: Device) -> Reply {
        switch self {
        case .tree:
            return .text(device.front.debugDescription)
        case .waitFor(let text, let seconds):
            return device.waits(for: text, seconds: seconds)
        case .waitUntilGone(let text, let seconds):
            return device.waitsUntilGone(text, seconds: seconds)
        case .waitUntilStill(let still, let seconds):
            return device.waitsUntilStill(for: still, seconds: seconds)
        case .background(let seconds):
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: seconds)
            device.app.activate()
            return .done
        case .tap(let point):
            device.screen(point).tap()
            return .done
        case .doubleTap(let point):
            device.screen(point).doubleTap()
            return .done
        case .pinch(let scale, let seconds):
            let rate = max(abs(scale - 1) / max(seconds, 0.01), 0.5)
            device.front.pinch(withScale: CGFloat(scale), velocity: CGFloat(scale >= 1 ? rate : -rate))
            return .done
        case .tapLabel(let label):
            let alert = device.alert
            let element = (alert ?? device.front).descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
            guard element.waitForExistence(timeout: 5) else { return .failure("nothing labeled \(label)\(alert.map { " in the system alert that covers the app: \($0.label)" } ?? "")") }
            element.tap()
            return .done
        case .type(let text):
            device.front.typeText(text)
            return .done
        case .turn(let orientation):
            XCUIDevice.shared.orientation = orientation
            return .done
        case .longPress(let point, let seconds):
            device.screen(point).press(forDuration: seconds)
            return .done
        case .swipe(let from, let to, let seconds, let hold):
            let distance = ((to.x - from.x) * (to.x - from.x) + (to.y - from.y) * (to.y - from.y)).squareRoot()
            device.screen(from).press(
                forDuration: 0.05,
                thenDragTo: device.screen(to),
                withVelocity: XCUIGestureVelocity(CGFloat(distance / max(seconds, 0.01))),
                thenHoldForDuration: hold
            )
            return .done
        }
    }
}

final class Listener {
    private let socket: Int32

    init(port: UInt16) throws {
        socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        var reuse: Int32 = 1
        setsockopt(socket, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(socket, 8) == 0 else {
            throw NSError(domain: "ios-sim", code: Int(errno), userInfo: [NSLocalizedDescriptionKey: "can't listen on \(port)"])
        }
    }

    func accept() -> Connection {
        Connection(socket: Darwin.accept(socket, nil, nil))
    }
}

struct Connection {
    let socket: Int32

    func readLine() -> String {
        var bytes = [UInt8]()
        var byte: UInt8 = 0
        while read(socket, &byte, 1) == 1, byte != UInt8(ascii: "\n") {
            bytes.append(byte)
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    func write(_ text: String) {
        let bytes = Array(text.utf8)
        var sent = 0
        while sent < bytes.count {
            let count = bytes[sent...].withUnsafeBufferPointer { Darwin.write(socket, $0.baseAddress, $0.count) }
            if count <= 0 { return }
            sent += count
        }
    }

    func close() {
        Darwin.close(socket)
    }
}
