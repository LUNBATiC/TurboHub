import Foundation
import NodeMobile

/// Tiny Swift shim around the NodeMobile C API so the app links and embeds the framework through SwiftPM.
public enum NodeMobileLink {
    public typealias StartFunction = @convention(c) (Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32

    public static var isSupported: Bool { true }

    public static var start: StartFunction {
        node_start
    }
}
