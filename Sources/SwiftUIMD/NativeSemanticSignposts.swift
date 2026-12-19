// SPDX-License-Identifier: Apache-2.0
import os

/// Performance review P0-6: points of interest for Instruments. Subsystem
/// `org.swiftuimd`, category `PointsOfInterest`; intervals for the semantic
/// plan, the display projection and native layout. Signposts cost nothing
/// measurable while Instruments is not recording.
enum NativeSemanticSignposts {
    static let signposter = OSSignposter(subsystem: "org.swiftuimd", category: .pointsOfInterest)

    static func interval<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
        let state = signposter.beginInterval(name, id: signposter.makeSignpostID())
        defer { signposter.endInterval(name, state) }
        return try body()
    }
}
