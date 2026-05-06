import Foundation
import Darwin

enum DFRBridge {
    private typealias SetPresenceFn = @convention(c) (CFString, Bool) -> Void
    private typealias VoidBoolFn    = @convention(c) (Bool) -> Void

    private static let dfrPath = "/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation"

    @discardableResult
    static func setControlStripPresence(identifier: String, present: Bool) -> Bool {
        guard let handle = dlopen(dfrPath, RTLD_NOW) else {
            let err = String(cString: dlerror() ?? UnsafeMutablePointer(bitPattern: 0)!)
            Log.warn("DFRFoundation not loadable (likely no TouchBar): \(err)")
            return false
        }
        guard let sym = dlsym(handle, "DFRElementSetControlStripPresenceForIdentifier") else {
            Log.warn("DFRElementSetControlStripPresenceForIdentifier not found")
            return false
        }
        let fn = unsafeBitCast(sym, to: SetPresenceFn.self)
        fn(identifier as CFString, present)
        Log.info("Control Strip presence set for \(identifier): \(present)")
        return true
    }

    @discardableResult
    static func setSystemModalCloseBoxFront(_ show: Bool) -> Bool {
        guard let handle = dlopen(dfrPath, RTLD_NOW) else { return false }
        guard let sym = dlsym(handle, "DFRSystemModalShowsCloseBoxWhenFrontMost") else { return false }
        let fn = unsafeBitCast(sym, to: VoidBoolFn.self)
        fn(show)
        return true
    }
}
