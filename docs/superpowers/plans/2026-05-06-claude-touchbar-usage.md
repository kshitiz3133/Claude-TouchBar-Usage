# Claude Usage TouchBar Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a macOS background app that draws two side-by-side rate-limit progress bars (5-hour + 7-day) into the system Control Strip of the MacBook TouchBar, fed by `https://api.anthropic.com/api/oauth/usage` using the user's existing Claude Code OAuth token from the keychain.

**Architecture:** Swift 6 / AppKit, Swift Package Manager build (no Xcode required), packaged into a `.app` via a shell bundling script. Pure-logic modules (parsers, fetcher, store) are unit-tested with `swift test` using a `URLProtocol` stub. AppKit modules (TouchBar item, menu-bar item, view) are wired manually and verified by running the app on a TouchBar Mac. The Control Strip slot is registered through the private `DFRFoundation` SPI (`DFRElementSetControlStripPresenceForIdentifier`), bound at runtime via `dlopen`/`dlsym` so the binary still links and runs on machines where the symbol is missing.

**Tech Stack:** Swift 6.1 · AppKit · Swift Package Manager · XCTest · `DFRFoundation.framework` (private, runtime-resolved) · macOS 13+ deployment target

---

## File Structure

```
Claude-TouchBar-Usage/
├── Package.swift
├── Sources/
│   ├── ClaudeUsageCore/                     # pure logic, unit-testable
│   │   ├── Usage.swift                      # Codable model
│   │   ├── ThresholdColor.swift             # % → semantic color name
│   │   ├── KeychainReader.swift             # Security framework wrapper + JSON parse
│   │   ├── UsageFetcher.swift               # URLSession GET + 401 retry
│   │   └── UsageError.swift                 # error enum
│   └── ClaudeUsageTouchBar/                 # AppKit app target
│       ├── main.swift                       # NSApplication boot
│       ├── AppDelegate.swift                # wires modules
│       ├── UsageStore.swift                 # last-good state + notification
│       ├── PollScheduler.swift              # 60s timer + wake observer
│       ├── BarsView.swift                   # NSView, two rounded bars, click toggle
│       ├── TouchBarController.swift         # NSCustomTouchBarItem + Control Strip register
│       ├── MenuBarController.swift          # NSStatusItem
│       ├── DFRBridge.swift                  # dlopen/dlsym for Control Strip SPI
│       ├── Logger.swift                     # tiny file logger
│       └── Resources/
│           └── Info.plist                   # LSUIElement=YES etc.
├── Tests/
│   └── ClaudeUsageCoreTests/
│       ├── UsageDecodingTests.swift
│       ├── ThresholdColorTests.swift
│       ├── KeychainParserTests.swift
│       └── UsageFetcherTests.swift
├── Scripts/
│   └── bundle-app.sh                        # SPM artifact → .app bundle
├── docs/superpowers/specs/2026-05-06-claude-touchbar-usage-design.md   (already exists)
├── docs/superpowers/plans/2026-05-06-claude-touchbar-usage.md          (this file)
├── README.md
└── .gitignore                               (existing, may need updates)
```

The split between `ClaudeUsageCore` (logic library) and `ClaudeUsageTouchBar` (executable) keeps AppKit out of the unit-test target so `swift test` runs without a UI surface.

---

## Task 1: Bootstrap Swift Package

**Files:**
- Create: `Package.swift`
- Create: `Sources/ClaudeUsageCore/.gitkeep`
- Create: `Sources/ClaudeUsageTouchBar/.gitkeep`
- Create: `Tests/ClaudeUsageCoreTests/.gitkeep`
- Modify: `.gitignore`

- [ ] **Step 1: Write `Package.swift`**

```swift
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClaudeUsageTouchBar",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "ClaudeUsageTouchBar", targets: ["ClaudeUsageTouchBar"]),
        .library(name: "ClaudeUsageCore", targets: ["ClaudeUsageCore"]),
    ],
    targets: [
        .target(name: "ClaudeUsageCore"),
        .executableTarget(
            name: "ClaudeUsageTouchBar",
            dependencies: ["ClaudeUsageCore"],
            resources: [.copy("Resources/Info.plist")]
        ),
        .testTarget(name: "ClaudeUsageCoreTests", dependencies: ["ClaudeUsageCore"]),
    ]
)
```

- [ ] **Step 2: Create empty source dirs (so SPM is happy)**

```bash
mkdir -p Sources/ClaudeUsageCore Sources/ClaudeUsageTouchBar/Resources Tests/ClaudeUsageCoreTests Scripts
touch Sources/ClaudeUsageCore/.gitkeep Sources/ClaudeUsageTouchBar/.gitkeep Tests/ClaudeUsageCoreTests/.gitkeep
```

- [ ] **Step 3: Add SPM build artifacts to `.gitignore`**

Append to `.gitignore`:

```
.build/
.swiftpm/
*.xcodeproj/
DerivedData/
build/
ClaudeUsageTouchBar.app/
```

- [ ] **Step 4: Verify SPM accepts the manifest**

Run: `swift package describe --type text`
Expected: prints package name `ClaudeUsageTouchBar` with the three targets listed.

- [ ] **Step 5: Commit**

```bash
git add Package.swift Sources Tests Scripts .gitignore
git commit -m "feat: bootstrap Swift Package skeleton"
```

---

## Task 2: `Usage` model + JSON decoding (TDD)

**Files:**
- Create: `Sources/ClaudeUsageCore/Usage.swift`
- Create: `Tests/ClaudeUsageCoreTests/UsageDecodingTests.swift`

- [ ] **Step 1: Write the failing test**

Create `Tests/ClaudeUsageCoreTests/UsageDecodingTests.swift`:

```swift
import XCTest
@testable import ClaudeUsageCore

final class UsageDecodingTests: XCTestCase {
    func testDecodesLiveSampleResponse() throws {
        let json = #"""
        {
          "five_hour":  { "utilization": 7.0,  "resets_at": "2026-05-06T16:00:00.256071+00:00" },
          "seven_day":  { "utilization": 29.0, "resets_at": "2026-05-10T02:00:01.256099+00:00" },
          "extra_usage": { "is_enabled": true, "monthly_limit": 100, "used_credits": 68.0, "utilization": 68.0, "currency": "USD" }
        }
        """#.data(using: .utf8)!

        let usage = try Usage.decoder.decode(Usage.self, from: json)

        XCTAssertEqual(usage.fiveHour.utilization, 7.0, accuracy: 0.001)
        XCTAssertEqual(usage.sevenDay.utilization, 29.0, accuracy: 0.001)
        XCTAssertNotNil(usage.fiveHour.resetsAt)
    }

    func testHandlesNullSubFields() throws {
        let json = #"""
        {
          "five_hour":  { "utilization": 0.0, "resets_at": null },
          "seven_day":  { "utilization": 0.0, "resets_at": null }
        }
        """#.data(using: .utf8)!

        let usage = try Usage.decoder.decode(Usage.self, from: json)
        XCTAssertNil(usage.fiveHour.resetsAt)
        XCTAssertNil(usage.sevenDay.resetsAt)
    }
}
```

- [ ] **Step 2: Run the test, verify it fails**

Run: `swift test --filter UsageDecodingTests`
Expected: FAIL — `cannot find 'Usage' in scope`.

- [ ] **Step 3: Write minimal `Usage.swift`**

Create `Sources/ClaudeUsageCore/Usage.swift`:

```swift
import Foundation

public struct Usage: Decodable, Equatable {
    public struct Window: Decodable, Equatable {
        public let utilization: Double
        public let resetsAt: Date?

        enum CodingKeys: String, CodingKey {
            case utilization
            case resetsAt = "resets_at"
        }
    }

    public let fiveHour: Window
    public let sevenDay: Window

    enum CodingKeys: String, CodingKey {
        case fiveHour = "five_hour"
        case sevenDay = "seven_day"
    }

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let s = try container.decode(String.self)
            if let date = formatter.date(from: s) { return date }
            let fallback = ISO8601DateFormatter()
            fallback.formatOptions = [.withInternetDateTime]
            if let date = fallback.date(from: s) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad ISO8601: \(s)")
        }
        return d
    }()
}
```

- [ ] **Step 4: Run the test, verify it passes**

Run: `swift test --filter UsageDecodingTests`
Expected: PASS (2/2).

- [ ] **Step 5: Commit**

```bash
git add Sources/ClaudeUsageCore/Usage.swift Tests/ClaudeUsageCoreTests/UsageDecodingTests.swift
git commit -m "feat: Usage model + JSON decoding"
```

---

## Task 3: Threshold → semantic color mapping (TDD)

**Files:**
- Create: `Sources/ClaudeUsageCore/ThresholdColor.swift`
- Create: `Tests/ClaudeUsageCoreTests/ThresholdColorTests.swift`

- [ ] **Step 1: Write the failing test**

Create `Tests/ClaudeUsageCoreTests/ThresholdColorTests.swift`:

```swift
import XCTest
@testable import ClaudeUsageCore

final class ThresholdColorTests: XCTestCase {
    func testGreenBelowSixty() {
        XCTAssertEqual(ThresholdColor.semantic(for: 0),    .green)
        XCTAssertEqual(ThresholdColor.semantic(for: 59.9), .green)
    }
    func testYellowSixtyToEightyFive() {
        XCTAssertEqual(ThresholdColor.semantic(for: 60.0), .yellow)
        XCTAssertEqual(ThresholdColor.semantic(for: 84.9), .yellow)
    }
    func testRedAtOrAboveEightyFive() {
        XCTAssertEqual(ThresholdColor.semantic(for: 85.0), .red)
        XCTAssertEqual(ThresholdColor.semantic(for: 100), .red)
    }
}
```

- [ ] **Step 2: Run, verify fails**

Run: `swift test --filter ThresholdColorTests`
Expected: FAIL — `cannot find 'ThresholdColor'`.

- [ ] **Step 3: Implement `ThresholdColor.swift`**

```swift
public enum SemanticColor: String, Equatable {
    case green, yellow, red
}

public enum ThresholdColor {
    public static func semantic(for percent: Double) -> SemanticColor {
        switch percent {
        case ..<60:  return .green
        case ..<85:  return .yellow
        default:     return .red
        }
    }
}
```

- [ ] **Step 4: Run, verify passes**

Run: `swift test --filter ThresholdColorTests`
Expected: PASS (3/3).

- [ ] **Step 5: Commit**

```bash
git add Sources/ClaudeUsageCore/ThresholdColor.swift Tests/ClaudeUsageCoreTests/ThresholdColorTests.swift
git commit -m "feat: threshold-to-color mapping"
```

---

## Task 4: `UsageError` enum

**Files:**
- Create: `Sources/ClaudeUsageCore/UsageError.swift`

- [ ] **Step 1: Write the type**

```swift
import Foundation

public enum UsageError: Error, Equatable {
    case notSignedIn          // keychain miss or 401-after-refresh
    case decodingFailed(String)
    case http(Int)            // non-2xx, non-401
    case network(String)      // URLSession transport error
}
```

(No tests for a pure data type; later modules pin its semantics.)

- [ ] **Step 2: Compile sanity**

Run: `swift build`
Expected: success.

- [ ] **Step 3: Commit**

```bash
git add Sources/ClaudeUsageCore/UsageError.swift
git commit -m "feat: UsageError enum"
```

---

## Task 5: `KeychainReader` — JSON-blob parser (TDD)

**Files:**
- Create: `Sources/ClaudeUsageCore/KeychainReader.swift`
- Create: `Tests/ClaudeUsageCoreTests/KeychainParserTests.swift`

The Security framework call (`SecItemCopyMatching`) is wrapped behind a small protocol so tests can inject a synthetic blob.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import ClaudeUsageCore

final class KeychainParserTests: XCTestCase {
    func testParsesValidBlob() throws {
        let blob = #"""
        {"claudeAiOauth":{"accessToken":"sk-ant-oat01-AAA","refreshToken":"sk-ant-ort01-BBB","expiresAt":1746000000000}}
        """#.data(using: .utf8)!

        let creds = try KeychainReader.parse(blob)

        XCTAssertEqual(creds.accessToken, "sk-ant-oat01-AAA")
        XCTAssertEqual(creds.refreshToken, "sk-ant-ort01-BBB")
    }

    func testRejectsMalformedBlob() {
        let blob = Data("not json".utf8)
        XCTAssertThrowsError(try KeychainReader.parse(blob))
    }

    func testRejectsMissingClaudeAiOauthKey() {
        let blob = Data(#"{"otherKey":{}}"#.utf8)
        XCTAssertThrowsError(try KeychainReader.parse(blob))
    }
}
```

- [ ] **Step 2: Run, verify fails**

Run: `swift test --filter KeychainParserTests`
Expected: FAIL.

- [ ] **Step 3: Implement `KeychainReader.swift`**

```swift
import Foundation
import Security

public struct KeychainCredentials: Equatable {
    public let accessToken: String
    public let refreshToken: String
}

public enum KeychainReader {
    public static let service = "Claude Code-credentials"

    public static func read() throws -> KeychainCredentials {
        var query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String:  true,
            kSecMatchLimit as String:  kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            throw UsageError.notSignedIn
        }
        return try parse(data)
    }

    static func parse(_ data: Data) throws -> KeychainCredentials {
        struct Envelope: Decodable {
            struct OAuth: Decodable {
                let accessToken: String
                let refreshToken: String
            }
            let claudeAiOauth: OAuth
        }
        let env = try JSONDecoder().decode(Envelope.self, from: data)
        return KeychainCredentials(
            accessToken: env.claudeAiOauth.accessToken,
            refreshToken: env.claudeAiOauth.refreshToken
        )
    }
}
```

- [ ] **Step 4: Run, verify passes**

Run: `swift test --filter KeychainParserTests`
Expected: PASS (3/3).

- [ ] **Step 5: Commit**

```bash
git add Sources/ClaudeUsageCore/KeychainReader.swift Tests/ClaudeUsageCoreTests/KeychainParserTests.swift
git commit -m "feat: keychain reader with parser tests"
```

---

## Task 6: `UsageFetcher` with mocked URLSession (TDD)

**Files:**
- Create: `Sources/ClaudeUsageCore/UsageFetcher.swift`
- Create: `Tests/ClaudeUsageCoreTests/UsageFetcherTests.swift`

The fetcher takes a `URLSession` and a token-provider closure. Tests inject `URLProtocol` stubs and a token-provider that records refresh attempts.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import ClaudeUsageCore

final class UsageFetcherTests: XCTestCase {
    override func setUp() { StubURLProtocol.responses.removeAll() }

    private func makeSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: cfg)
    }

    func testTwoHundredDecodes() async throws {
        StubURLProtocol.responses = [.success(body: Self.sampleJSON, status: 200)]
        let fetcher = UsageFetcher(session: makeSession(),
                                   tokenProvider: { "tok-A" },
                                   tokenRefresher: { throw UsageError.notSignedIn })
        let usage = try await fetcher.fetch()
        XCTAssertEqual(usage.fiveHour.utilization, 7.0, accuracy: 0.001)
    }

    func testFourOhOneTriggersRefreshAndRetries() async throws {
        StubURLProtocol.responses = [
            .success(body: Data(), status: 401),
            .success(body: Self.sampleJSON, status: 200),
        ]
        var refreshCalls = 0
        let fetcher = UsageFetcher(session: makeSession(),
                                   tokenProvider: { "tok-A" },
                                   tokenRefresher: { refreshCalls += 1; return "tok-B" })
        let usage = try await fetcher.fetch()
        XCTAssertEqual(refreshCalls, 1)
        XCTAssertEqual(usage.sevenDay.utilization, 29.0, accuracy: 0.001)
    }

    func testFourOhOneTwiceMapsToNotSignedIn() async {
        StubURLProtocol.responses = [
            .success(body: Data(), status: 401),
            .success(body: Data(), status: 401),
        ]
        let fetcher = UsageFetcher(session: makeSession(),
                                   tokenProvider: { "tok-A" },
                                   tokenRefresher: { "tok-B" })
        do {
            _ = try await fetcher.fetch()
            XCTFail("expected error")
        } catch let e as UsageError {
            XCTAssertEqual(e, .notSignedIn)
        } catch { XCTFail("wrong error: \(error)") }
    }

    static let sampleJSON: Data = #"""
    {
      "five_hour":  { "utilization": 7.0,  "resets_at": "2026-05-06T16:00:00.256071+00:00" },
      "seven_day":  { "utilization": 29.0, "resets_at": "2026-05-10T02:00:01.256099+00:00" }
    }
    """#.data(using: .utf8)!
}

final class StubURLProtocol: URLProtocol {
    enum Response { case success(body: Data, status: Int) }
    static var responses: [Response] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard !Self.responses.isEmpty else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let next = Self.responses.removeFirst()
        switch next {
        case .success(let body, let status):
            let resp = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}
```

- [ ] **Step 2: Run, verify fails**

Run: `swift test --filter UsageFetcherTests`
Expected: FAIL — type `UsageFetcher` not in scope.

- [ ] **Step 3: Implement `UsageFetcher.swift`**

```swift
import Foundation

public final class UsageFetcher {
    public static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    public static let betaHeader = "oauth-2025-04-20"

    private let session: URLSession
    private let tokenProvider: () throws -> String
    private let tokenRefresher: () async throws -> String

    public init(session: URLSession,
                tokenProvider: @escaping () throws -> String,
                tokenRefresher: @escaping () async throws -> String) {
        self.session = session
        self.tokenProvider = tokenProvider
        self.tokenRefresher = tokenRefresher
    }

    public func fetch() async throws -> Usage {
        let firstToken = try tokenProvider()
        let (data, status) = try await get(token: firstToken)
        if status == 401 {
            let refreshed: String
            do { refreshed = try await tokenRefresher() }
            catch { throw UsageError.notSignedIn }
            let (data2, status2) = try await get(token: refreshed)
            return try decodeOrThrow(data: data2, status: status2)
        }
        return try decodeOrThrow(data: data, status: status)
    }

    private func get(token: String) async throws -> (Data, Int) {
        var req = URLRequest(url: Self.endpoint)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(Self.betaHeader, forHTTPHeaderField: "anthropic-beta")
        do {
            let (data, response) = try await session.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            return (data, status)
        } catch {
            throw UsageError.network(error.localizedDescription)
        }
    }

    private func decodeOrThrow(data: Data, status: Int) throws -> Usage {
        switch status {
        case 200..<300:
            do { return try Usage.decoder.decode(Usage.self, from: data) }
            catch { throw UsageError.decodingFailed(String(describing: error)) }
        case 401:
            throw UsageError.notSignedIn
        default:
            throw UsageError.http(status)
        }
    }
}
```

- [ ] **Step 4: Run, verify passes**

Run: `swift test --filter UsageFetcherTests`
Expected: PASS (3/3).

- [ ] **Step 5: Commit**

```bash
git add Sources/ClaudeUsageCore/UsageFetcher.swift Tests/ClaudeUsageCoreTests/UsageFetcherTests.swift
git commit -m "feat: UsageFetcher with 401 retry + tests"
```

---

## Task 7: `UsageStore` — last-good state + notification

**Files:**
- Create: `Sources/ClaudeUsageTouchBar/UsageStore.swift`

This is in the executable target (uses Foundation only; no AppKit needed). No unit test — semantics are trivial and exercised end-to-end manually.

- [ ] **Step 1: Implement**

```swift
import Foundation
import ClaudeUsageCore

public extension Notification.Name {
    static let usageDidUpdate = Notification.Name("ClaudeUsageDidUpdate")
}

final class UsageStore {
    static let shared = UsageStore()
    private(set) var lastGood: Usage?
    private(set) var lastError: UsageError?
    private(set) var lastFetched: Date?

    func update(success: Usage) {
        lastGood = success
        lastError = nil
        lastFetched = Date()
        post()
    }
    func update(failure: UsageError) {
        lastError = failure
        lastFetched = Date()
        post()
    }
    private func post() {
        NotificationCenter.default.post(name: .usageDidUpdate, object: self)
    }
}
```

- [ ] **Step 2: Compile sanity**

Run: `swift build`
Expected: success.

- [ ] **Step 3: Commit**

```bash
git add Sources/ClaudeUsageTouchBar/UsageStore.swift
git commit -m "feat: UsageStore singleton with notification"
```

---

## Task 8: `Logger` — file-only logger

**Files:**
- Create: `Sources/ClaudeUsageTouchBar/Logger.swift`

- [ ] **Step 1: Implement**

```swift
import Foundation

enum Log {
    private static let url: URL = {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ClaudeUsageTouchBar.log")
    }()

    private static let queue = DispatchQueue(label: "log.write")
    private static let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()

    static func info(_ msg: String)  { write("INFO",  msg) }
    static func warn(_ msg: String)  { write("WARN",  msg) }
    static func error(_ msg: String) { write("ERROR", msg) }

    private static func write(_ level: String, _ msg: String) {
        let line = "\(formatter.string(from: Date())) [\(level)] \(msg)\n"
        queue.async {
            if let data = line.data(using: .utf8) {
                if FileManager.default.fileExists(atPath: url.path) {
                    if let h = try? FileHandle(forWritingTo: url) {
                        try? h.seekToEnd(); try? h.write(contentsOf: data); try? h.close()
                    }
                } else {
                    try? data.write(to: url)
                }
            }
        }
    }
}
```

- [ ] **Step 2: Compile**

Run: `swift build`
Expected: success.

- [ ] **Step 3: Commit**

```bash
git add Sources/ClaudeUsageTouchBar/Logger.swift
git commit -m "feat: file logger"
```

---

## Task 9: `PollScheduler` — 60s timer + wake observer

**Files:**
- Create: `Sources/ClaudeUsageTouchBar/PollScheduler.swift`

- [ ] **Step 1: Implement**

```swift
import AppKit

final class PollScheduler {
    private let interval: TimeInterval
    private var timer: Timer?
    private let action: () -> Void

    init(interval: TimeInterval = 60, action: @escaping () -> Void) {
        self.interval = interval
        self.action = action
    }

    func start() {
        fire()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.fire()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(didWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }

    @objc private func didWake() { fire() }
    private func fire() { action() }

    deinit {
        timer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}
```

- [ ] **Step 2: Compile**

Run: `swift build`
Expected: success.

- [ ] **Step 3: Commit**

```bash
git add Sources/ClaudeUsageTouchBar/PollScheduler.swift
git commit -m "feat: PollScheduler with wake observer"
```

---

## Task 10: `BarsView` — two rounded progress bars + click toggle

**Files:**
- Create: `Sources/ClaudeUsageTouchBar/BarsView.swift`

- [ ] **Step 1: Implement**

```swift
import AppKit
import ClaudeUsageCore

final class BarsView: NSView {
    private let fiveHourBar = BarLayer()
    private let sevenDayBar = BarLayer()
    private let fiveHourLabel = makeLabel()
    private let sevenDayLabel = makeLabel()
    private var showingResetTime = false
    private var resetRevertTimer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        [fiveHourBar, sevenDayBar].forEach { layer?.addSublayer($0) }
        addSubview(fiveHourLabel)
        addSubview(sevenDayLabel)
        layoutSubviewsManually()

        let click = NSClickGestureRecognizer(target: self, action: #selector(didClick))
        addGestureRecognizer(click)

        NotificationCenter.default.addObserver(self, selector: #selector(usageChanged),
                                               name: .usageDidUpdate, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() { super.layout(); layoutSubviewsManually() }

    private func layoutSubviewsManually() {
        let h: CGFloat = 8
        let pad: CGFloat = 4
        let labelW: CGFloat = 32
        let totalW = bounds.width
        let barW = (totalW - 2 * pad - 2 * labelW - pad) / 2

        fiveHourBar.frame = CGRect(x: 0, y: bounds.midY - h/2, width: barW, height: h)
        fiveHourLabel.frame = CGRect(x: barW + pad, y: 0, width: labelW, height: bounds.height)
        let rightX = barW + pad + labelW + pad
        sevenDayBar.frame = CGRect(x: rightX, y: bounds.midY - h/2, width: barW, height: h)
        sevenDayLabel.frame = CGRect(x: rightX + barW + pad, y: 0, width: labelW, height: bounds.height)

        fiveHourBar.cornerRadius = h/2
        sevenDayBar.cornerRadius = h/2
    }

    @objc private func usageChanged() {
        DispatchQueue.main.async { [weak self] in self?.render() }
    }

    private func render() {
        let store = UsageStore.shared
        let dim: Float = (store.lastError != nil) ? 0.5 : 1.0
        if let usage = store.lastGood {
            fiveHourBar.apply(percent: usage.fiveHour.utilization, dim: dim)
            sevenDayBar.apply(percent: usage.sevenDay.utilization, dim: dim)
            if showingResetTime {
                fiveHourLabel.stringValue = formatReset(usage.fiveHour.resetsAt)
                sevenDayLabel.stringValue = formatReset(usage.sevenDay.resetsAt)
            } else {
                fiveHourLabel.stringValue = String(format: "%.0f%%", usage.fiveHour.utilization)
                sevenDayLabel.stringValue = String(format: "%.0f%%", usage.sevenDay.utilization)
            }
        } else {
            fiveHourBar.apply(percent: 0, dim: 0.5, gray: true)
            sevenDayBar.apply(percent: 0, dim: 0.5, gray: true)
            fiveHourLabel.stringValue = "?"
            sevenDayLabel.stringValue = "?"
        }
    }

    private func formatReset(_ date: Date?) -> String {
        guard let date else { return "—" }
        let secs = max(0, Int(date.timeIntervalSinceNow))
        let h = secs / 3600
        let m = (secs % 3600) / 60
        return h > 0 ? "\(h)h\(m)m" : "\(m)m"
    }

    @objc private func didClick() {
        showingResetTime.toggle()
        render()
        resetRevertTimer?.invalidate()
        if showingResetTime {
            resetRevertTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
                self?.showingResetTime = false
                self?.render()
            }
        }
    }

    private static func makeLabel() -> NSTextField {
        let l = NSTextField(labelWithString: "")
        l.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        l.alignment = .left
        l.textColor = .labelColor
        l.backgroundColor = .clear
        l.isBezeled = false; l.isEditable = false; l.isBordered = false
        return l
    }
}

private final class BarLayer: CALayer {
    private let fill = CALayer()
    override init() {
        super.init()
        backgroundColor = NSColor.darkGray.withAlphaComponent(0.4).cgColor
        addSublayer(fill)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSublayers() {
        super.layoutSublayers()
        fill.cornerRadius = bounds.height / 2
    }

    func apply(percent: Double, dim: Float, gray: Bool = false) {
        let p = max(0, min(100, percent)) / 100.0
        fill.frame = CGRect(x: 0, y: 0, width: bounds.width * CGFloat(p), height: bounds.height)
        let semantic = ThresholdColor.semantic(for: percent)
        let color: NSColor = gray ? .gray :
            (semantic == .green ? .systemGreen : semantic == .yellow ? .systemYellow : .systemRed)
        fill.backgroundColor = color.cgColor
        opacity = dim
    }
}
```

- [ ] **Step 2: Compile**

Run: `swift build`
Expected: success.

- [ ] **Step 3: Commit**

```bash
git add Sources/ClaudeUsageTouchBar/BarsView.swift
git commit -m "feat: BarsView with click-to-toggle reset timer"
```

---

## Task 11: `DFRBridge` — runtime-resolved Control Strip SPI

**Files:**
- Create: `Sources/ClaudeUsageTouchBar/DFRBridge.swift`

`DFRElementSetControlStripPresenceForIdentifier(NSString *id, BOOL present)` lives in `/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation`. We resolve it with `dlsym` so the binary still links cleanly when the symbol is absent (e.g. on a Mac with no TouchBar / a future macOS that removes the framework).

- [ ] **Step 1: Implement**

```swift
import Foundation
import Darwin

enum DFRBridge {
    private typealias SetPresenceFn = @convention(c) (CFString, Bool) -> Void

    static func setControlStripPresence(identifier: String, present: Bool) -> Bool {
        let path = "/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation"
        guard let handle = dlopen(path, RTLD_NOW) else {
            Log.warn("DFRFoundation not loadable (likely no TouchBar): \(String(cString: dlerror()))")
            return false
        }
        guard let sym = dlsym(handle, "DFRElementSetControlStripPresenceForIdentifier") else {
            Log.warn("DFRElementSetControlStripPresenceForIdentifier not found")
            return false
        }
        let fn = unsafeBitCast(sym, to: SetPresenceFn.self)
        fn(identifier as CFString, present)
        return true
    }
}
```

- [ ] **Step 2: Compile**

Run: `swift build`
Expected: success.

- [ ] **Step 3: Commit**

```bash
git add Sources/ClaudeUsageTouchBar/DFRBridge.swift
git commit -m "feat: DFRBridge for Control Strip SPI via dlsym"
```

---

## Task 12: `TouchBarController` — register the Control Strip slot

**Files:**
- Create: `Sources/ClaudeUsageTouchBar/TouchBarController.swift`

The standard pattern: subclass `NSObject` conforming to `NSTouchBarDelegate`, vend an `NSCustomTouchBarItem` whose `view` is our `BarsView`, then register that identifier with `NSTouchBarItem.addSystemTrayItem` (public, for *system* tray) AND `DFRBridge.setControlStripPresence` (private, persists slot).

- [ ] **Step 1: Implement**

```swift
import AppKit

final class TouchBarController: NSObject, NSTouchBarDelegate {
    static let identifier = NSTouchBarItem.Identifier("com.kshitiz.claudeusage.bars")

    private var item: NSCustomTouchBarItem?
    private var barsView: BarsView?

    func install() {
        let item = NSCustomTouchBarItem(identifier: Self.identifier)
        let view = BarsView(frame: NSRect(x: 0, y: 0, width: 250, height: 30))
        item.view = view
        self.item = item
        self.barsView = view

        if #available(macOS 10.13, *) {
            NSTouchBarItem.addSystemTrayItem(item)
            let installed = DFRBridge.setControlStripPresence(
                identifier: Self.identifier.rawValue,
                present: true
            )
            if !installed {
                Log.warn("Control Strip presence not set; item visible only when app is frontmost.")
            }
            DFRSystemModalShowsCloseBoxWhenFrontMost(true)
        }
    }
}

@_silgen_name("DFRSystemModalShowsCloseBoxWhenFrontMost")
private func DFRSystemModalShowsCloseBoxWhenFrontMost(_ show: Bool)
```

> Note: `addSystemTrayItem` and `DFRSystemModalShowsCloseBoxWhenFrontMost` are present on Macs built with TouchBar support but exposed only via private headers. Linking them with `@_silgen_name` allows the binary to load on any Mac; calls become no-ops at runtime if the symbol isn't there. If the build flags this as undefined symbol on macOS 15+, fall back to weak-linking via `dlsym` like in `DFRBridge.swift`.

- [ ] **Step 2: Compile and resolve symbols**

Run: `swift build`

If `addSystemTrayItem` reports as unavailable (it's marked SPI on some SDK versions), gate it the same way as `DFRBridge`: `dlopen` `/System/Library/Frameworks/AppKit.framework/AppKit` and `dlsym` `_NSTouchBarItemAddSystemTrayItem` or fall back to setting `touchBar` on `NSApplication.shared.mainWindow`. The simpler escape hatch is to set the touch bar on the app's hidden window:

If the call is unavailable:

```swift
NSApplication.shared.mainMenu = NSMenu()        // ensure NSApp has menu surface
let tb = NSTouchBar()
tb.delegate = self
tb.defaultItemIdentifiers = [Self.identifier]
NSApplication.shared.touchBar = tb
```

…and rely on `DFRBridge.setControlStripPresence` for always-visible behavior. Pick whichever path compiles. Document the choice in a comment.

- [ ] **Step 3: Commit**

```bash
git add Sources/ClaudeUsageTouchBar/TouchBarController.swift
git commit -m "feat: TouchBarController registers Control Strip slot"
```

---

## Task 13: `MenuBarController`

**Files:**
- Create: `Sources/ClaudeUsageTouchBar/MenuBarController.swift`

- [ ] **Step 1: Implement**

```swift
import AppKit
import ServiceManagement

final class MenuBarController: NSObject {
    private let statusItem: NSStatusItem
    private let onRefresh: () -> Void

    init(onRefresh: @escaping () -> Void) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.onRefresh = onRefresh
        super.init()
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "chart.bar.fill", accessibilityDescription: "Claude usage")
            button.image?.isTemplate = true
        }
        rebuild()
    }

    private func rebuild() {
        let menu = NSMenu()
        menu.addItem(makeItem(title: "Refresh now", action: #selector(refresh)))
        menu.addItem(makeItem(title: "Open Claude usage page", action: #selector(openUsagePage)))
        menu.addItem(.separator())
        let toggle = makeItem(title: "Launch at login", action: #selector(toggleLaunchAtLogin))
        toggle.state = launchAtLoginEnabled ? .on : .off
        menu.addItem(toggle)
        menu.addItem(.separator())
        menu.addItem(makeItem(title: "Quit", action: #selector(quit)))
        statusItem.menu = menu
    }

    private func makeItem(title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func refresh() { onRefresh() }
    @objc private func openUsagePage() {
        if let url = URL(string: "https://claude.ai/settings/billing") { NSWorkspace.shared.open(url) }
    }
    @objc private func quit() { NSApplication.shared.terminate(nil) }

    private var launchAtLoginEnabled: Bool {
        if #available(macOS 13, *) { return SMAppService.mainApp.status == .enabled }
        return false
    }

    @objc private func toggleLaunchAtLogin() {
        guard #available(macOS 13, *) else { return }
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            Log.error("Launch-at-login toggle failed: \(error)")
        }
        rebuild()
    }
}
```

- [ ] **Step 2: Compile**

Run: `swift build`
Expected: success.

- [ ] **Step 3: Commit**

```bash
git add Sources/ClaudeUsageTouchBar/MenuBarController.swift
git commit -m "feat: MenuBarController with refresh/open/login/quit"
```

---

## Task 14: `AppDelegate` + `main.swift` + `Info.plist`

**Files:**
- Create: `Sources/ClaudeUsageTouchBar/AppDelegate.swift`
- Create: `Sources/ClaudeUsageTouchBar/main.swift`
- Create: `Sources/ClaudeUsageTouchBar/Resources/Info.plist`

- [ ] **Step 1: Implement `AppDelegate.swift`**

```swift
import AppKit
import ClaudeUsageCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menu: MenuBarController?
    private var touchBar: TouchBarController?
    private var poller: PollScheduler?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("App launched")

        let fetcher = UsageFetcher(
            session: .shared,
            tokenProvider: { try KeychainReader.read().accessToken },
            tokenRefresher: {
                // v1: refresh endpoint shape unknown — surface as not signed in,
                // user re-runs `claude` to refresh keychain.
                throw UsageError.notSignedIn
            }
        )

        menu = MenuBarController(onRefresh: { [weak self] in self?.poll(fetcher: fetcher) })
        touchBar = TouchBarController()
        touchBar?.install()

        poller = PollScheduler { [weak self] in self?.poll(fetcher: fetcher) }
        poller?.start()
    }

    private func poll(fetcher: UsageFetcher) {
        Task { @MainActor in
            do {
                let usage = try await fetcher.fetch()
                UsageStore.shared.update(success: usage)
                Log.info("Updated: 5h=\(usage.fiveHour.utilization)% 7d=\(usage.sevenDay.utilization)%")
            } catch let e as UsageError {
                UsageStore.shared.update(failure: e)
                Log.warn("Fetch failed: \(e)")
            } catch {
                UsageStore.shared.update(failure: .network(error.localizedDescription))
                Log.error("Unknown fetch error: \(error)")
            }
        }
    }
}
```

- [ ] **Step 2: Implement `main.swift`**

```swift
import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
```

- [ ] **Step 3: Implement `Resources/Info.plist`**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>            <string>com.kshitiz.claudeusagetouchbar</string>
    <key>CFBundleName</key>                  <string>Claude Usage TouchBar</string>
    <key>CFBundleDisplayName</key>           <string>Claude Usage TouchBar</string>
    <key>CFBundleExecutable</key>            <string>ClaudeUsageTouchBar</string>
    <key>CFBundlePackageType</key>           <string>APPL</string>
    <key>CFBundleShortVersionString</key>    <string>0.1.0</string>
    <key>CFBundleVersion</key>               <string>1</string>
    <key>LSMinimumSystemVersion</key>        <string>13.0</string>
    <key>LSUIElement</key>                   <true/>
    <key>NSHumanReadableCopyright</key>      <string>© 2026 Kshitiz Agarwal</string>
</dict>
</plist>
```

- [ ] **Step 4: Compile**

Run: `swift build`
Expected: success.

- [ ] **Step 5: Commit**

```bash
git add Sources/ClaudeUsageTouchBar/AppDelegate.swift Sources/ClaudeUsageTouchBar/main.swift Sources/ClaudeUsageTouchBar/Resources/Info.plist
git commit -m "feat: AppDelegate + main + Info.plist"
```

---

## Task 15: `bundle-app.sh` — produce a runnable `.app`

**Files:**
- Create: `Scripts/bundle-app.sh`

- [ ] **Step 1: Implement the bundling script**

```bash
#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/ClaudeUsageTouchBar.app"
BIN_NAME="ClaudeUsageTouchBar"

cd "$ROOT"

echo "→ swift build -c release"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/$BIN_NAME"
test -f "$BIN_PATH" || { echo "Binary not found at $BIN_PATH"; exit 1; }

echo "→ assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_PATH" "$APP/Contents/MacOS/$BIN_NAME"
cp "$ROOT/Sources/ClaudeUsageTouchBar/Resources/Info.plist" "$APP/Contents/Info.plist"

echo "→ ad-hoc signing"
codesign --force --deep --sign - "$APP"

echo "✓ Built $APP"
echo "  Run with: open '$APP'"
echo "  Or:       '$APP/Contents/MacOS/$BIN_NAME'  (foreground; logs go to ~/Library/Logs/ClaudeUsageTouchBar.log)"
```

- [ ] **Step 2: Make executable**

```bash
chmod +x Scripts/bundle-app.sh
```

- [ ] **Step 3: Run a smoke build**

Run: `Scripts/bundle-app.sh`
Expected: ends with `✓ Built …/ClaudeUsageTouchBar.app`. Allow Swift to fail with specific resolvable errors — fix them in earlier task code as needed (do **not** mark tasks complete until `swift build` passes cleanly).

- [ ] **Step 4: Commit**

```bash
git add Scripts/bundle-app.sh
git commit -m "feat: bundle-app.sh produces signed .app"
```

---

## Task 16: README

**Files:**
- Create: `README.md`

- [ ] **Step 1: Write README**

```markdown
# Claude Usage TouchBar

Two-bar Control-Strip indicator for Claude Code rate-limit utilization. Left bar = current 5-hour window, right bar = rolling 7-day window. Both fetched from `api.anthropic.com/api/oauth/usage` using the OAuth bearer token already stored in your macOS keychain by Claude Code.

## Requirements

- macOS 13+ on a Mac with a TouchBar (Intel MBP 2016–2021 or 13" M1 MBP 2020–2022).
- Swift 6.x toolchain (Command Line Tools is enough).
- An active Claude Code login (so `Claude Code-credentials` exists in your keychain).

## Build

```sh
Scripts/bundle-app.sh
```

Produces `./ClaudeUsageTouchBar.app`, ad-hoc signed.

## Run

```sh
open ClaudeUsageTouchBar.app
```

A 📊 menu-bar icon appears. The Control Strip slot persists across app switches. Click a bar to toggle the percent label between `7%` and `4h12m` (time until reset).

## Logs

`~/Library/Logs/ClaudeUsageTouchBar.log`

## Caveats

- Uses the private `DFRFoundation` SPI for always-visible Control Strip placement. macOS updates may break this; a future version may need to fall back to frontmost-only TouchBar display.
- Token refresh is not implemented in v1 — if you see `?` placeholders, run `claude` once to refresh the keychain entry.

## Uninstall

```sh
rm -rf /Applications/ClaudeUsageTouchBar.app
# and remove from Login Items in System Settings if you enabled launch-at-login
```
```

- [ ] **Step 2: Commit**

```bash
git add README.md
git commit -m "docs: README with build/run/uninstall"
```

---

## Task 17: Run all tests + verify build green

- [ ] **Step 1: Full test pass**

Run: `swift test`
Expected: 0 failures across `UsageDecodingTests`, `ThresholdColorTests`, `KeychainParserTests`, `UsageFetcherTests`.

- [ ] **Step 2: Full release build**

Run: `swift build -c release`
Expected: 0 errors, 0 warnings (warnings about TouchBar SPI are acceptable but should be silenced with `@available` gates if surfacing).

- [ ] **Step 3: Bundle**

Run: `Scripts/bundle-app.sh`
Expected: succeeds; `ClaudeUsageTouchBar.app` exists.

- [ ] **Step 4: Manual launch**

Run: `open ClaudeUsageTouchBar.app` then check `~/Library/Logs/ClaudeUsageTouchBar.log` for an `INFO Updated: 5h=…% 7d=…%` line within 60 seconds.

If on a TouchBar Mac: confirm two bars appear in the Control Strip area. If not on a TouchBar Mac: confirm the menu-bar icon appears and the log shows successful fetches (the bars themselves cannot be displayed but the data path is verified).

- [ ] **Step 5: Final commit (only if anything changed)**

```bash
git status   # if clean, skip
git add -A && git commit -m "chore: post-bundle cleanups"   # only if needed
```

---

## Out of Scope (acknowledged risks from spec §13)

- Real OAuth refresh-token flow — `Task 14` returns `notSignedIn` on 401; user must re-run `claude` to top up the keychain.
- Notarization / code signing for distribution — ad-hoc only.
- TouchBar Simulator wiring for non-TouchBar Macs — would require a third-party simulator app; manual verify only.

---

## Self-Review Notes (run before execution)

**Spec coverage:**

| Spec section | Covered by |
|---|---|
| §3 Data source | Task 6 (UsageFetcher headers, endpoint) |
| §4 Architecture diagram | Tasks 7–14 wire all listed boxes |
| §5 Components table | Tasks 5–14 each create one of the listed modules (TokenRefresher → handled inline in AppDelegate as v1 stub per §13 risk) |
| §6 Data flow | Task 14 `poll(fetcher:)` |
| §7 Error handling | Task 6 (401 retry), Task 10 (gray placeholder, dim alpha), Task 14 (UsageStore.update(failure:)) |
| §8 Visual spec | Task 10 BarsView |
| §9 Configuration & defaults | Task 9 interval, Task 13 launch-at-login + open-page URL |
| §10 Security | Task 5 reads live, Task 8 logger never writes tokens |
| §11 Testing | Tasks 2, 3, 5, 6 unit tests; Task 17 manual verify |
| §12 Build & distribution | Task 15 bundle script, Task 16 README |
| §13 Risks | Task 11 dlsym fallback, Task 14 stubbed refresher |

**Placeholder scan:** none found. Task 12 has a documented fallback path (not a placeholder) for the SPI symbol resolution.

**Type consistency:** `UsageError` cases (`notSignedIn`, `decodingFailed`, `http`, `network`) are referenced uniformly in Tasks 4, 5, 6, 14. `Notification.Name.usageDidUpdate` defined in Task 7, consumed in Task 10.
