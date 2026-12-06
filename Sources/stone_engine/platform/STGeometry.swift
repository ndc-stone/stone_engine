/*
STGeometry.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

// The geometry the engine measures and lays out in, where CoreGraphics is not.
//
// Apple's platforms have it in CoreGraphics. Elsewhere Foundation has it, but
// Foundation is large: most of it is ICU's data, which the engine has no use
// for. The core builds on FoundationEssentials there, which has no geometry,
// and so declares it here, as CoreGraphics has it: the same names, the same
// members, and the same answers, so that the core reads alike everywhere.
//
// A module that imports Foundation as well as the engine — the tests do, by
// XCTest — finds these names twice, and says which it means with typealiases
// of its own, which hide the ones it imports

#if !canImport(Darwin)

/// A length: a Double, as CGFloat is on every 64-bit platform
public typealias CGFloat = Double

/// A point
public struct CGPoint: Hashable, Sendable {
    public var x: CGFloat
    public var y: CGFloat

    public init() {
        self.init(x: 0, y: 0)
    }

    public init(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }

    public init(x: Int, y: Int) {
        self.init(x: CGFloat(x), y: CGFloat(y))
    }

    public static let zero = CGPoint(x: 0, y: 0)
}

/// A size, which may be negative
public struct CGSize: Hashable, Sendable {
    public var width: CGFloat
    public var height: CGFloat

    public init() {
        self.init(width: 0, height: 0)
    }

    public init(width: CGFloat, height: CGFloat) {
        self.width = width
        self.height = height
    }

    public init(width: Int, height: Int) {
        self.init(width: CGFloat(width), height: CGFloat(height))
    }

    public static let zero = CGSize(width: 0, height: 0)
}

/// A rectangle: where it begins and how big it is, either of its sides
/// perhaps negative, and the null rectangle that is nowhere at all
public struct CGRect: Hashable, Sendable {
    public var origin: CGPoint
    public var size: CGSize

    public init() {
        self.init(origin: .zero, size: .zero)
    }

    public init(origin: CGPoint, size: CGSize) {
        self.origin = origin
        self.size = size
    }

    public init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        self.init(origin: CGPoint(x: x, y: y), size: CGSize(width: width, height: height))
    }

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.init(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height))
    }

    public static let zero = CGRect(x: 0, y: 0, width: 0, height: 0)

    /// The rectangle that is nowhere: what two that meet nowhere have in
    /// common, and what a union begins from
    public static let null = CGRect(x: .infinity, y: .infinity, width: 0, height: 0)

    /// The rectangle that is everywhere
    public static let infinite = CGRect(
        x: -CGFloat.greatestFiniteMagnitude / 2, y: -CGFloat.greatestFiniteMagnitude / 2,
        width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude
    )

    //--------------------------------------------------------------//
    // MARK: - Edges
    //--------------------------------------------------------------//

    public var minX: CGFloat { isNull ? .infinity : min(origin.x, origin.x + size.width) }
    public var maxX: CGFloat { isNull ? -.infinity : max(origin.x, origin.x + size.width) }
    public var midX: CGFloat { origin.x + size.width / 2 }
    public var minY: CGFloat { isNull ? .infinity : min(origin.y, origin.y + size.height) }
    public var maxY: CGFloat { isNull ? -.infinity : max(origin.y, origin.y + size.height) }
    public var midY: CGFloat { origin.y + size.height / 2 }
    public var width: CGFloat { isNull ? 0 : abs(size.width) }
    public var height: CGFloat { isNull ? 0 : abs(size.height) }

    public var isNull: Bool { origin.x.isInfinite || origin.y.isInfinite }
    public var isEmpty: Bool { isNull || size.width == 0 || size.height == 0 }
    public var isInfinite: Bool { self == .infinite }

    /// The same rectangle, with a size that is not negative
    public var standardized: CGRect {
        guard !isNull else { return .null }
        return CGRect(x: minX, y: minY, width: width, height: height)
    }

    /// The smallest rectangle on whole numbers that holds this one
    public var integral: CGRect {
        guard !isNull else { return .null }
        let x = minX.rounded(.down)
        let y = minY.rounded(.down)
        return CGRect(x: x, y: y, width: maxX.rounded(.up) - x, height: maxY.rounded(.up) - y)
    }

    //--------------------------------------------------------------//
    // MARK: - Others
    //--------------------------------------------------------------//

    /// The smallest rectangle that holds both
    public func union(_ other: CGRect) -> CGRect {
        if isNull { return other.standardized }
        if other.isNull { return standardized }
        let x = min(minX, other.minX)
        let y = min(minY, other.minY)
        return CGRect(x: x, y: y, width: max(maxX, other.maxX) - x, height: max(maxY, other.maxY) - y)
    }

    /// What the two have in common, null where they meet nowhere. Two that
    /// only meet at an edge have that edge in common
    public func intersection(_ other: CGRect) -> CGRect {
        guard !isNull, !other.isNull else { return .null }
        let x = max(minX, other.minX)
        let y = max(minY, other.minY)
        let right = min(maxX, other.maxX)
        let bottom = min(maxY, other.maxY)
        guard x <= right, y <= bottom else { return .null }
        return CGRect(x: x, y: y, width: right - x, height: bottom - y)
    }

    /// Whether the two have something in common. Those that only meet at an
    /// edge do not
    public func intersects(_ other: CGRect) -> Bool {
        guard !isNull, !other.isNull else { return false }
        return minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
    }

    /// Whether a point is in it: on its left or top edge, and not on its
    /// right or bottom one
    public func contains(_ point: CGPoint) -> Bool {
        guard !isNull else { return false }
        return minX <= point.x && point.x < maxX && minY <= point.y && point.y < maxY
    }

    /// Whether another rectangle is wholly in it
    public func contains(_ other: CGRect) -> Bool {
        guard !isNull, !other.isNull else { return false }
        return minX <= other.minX && other.maxX <= maxX && minY <= other.minY && other.maxY <= maxY
    }

    /// The rectangle moved in on each side, null where nothing is left
    public func insetBy(dx: CGFloat, dy: CGFloat) -> CGRect {
        guard !isNull else { return .null }
        let rect = standardized
        let width = rect.size.width - dx * 2
        let height = rect.size.height - dy * 2
        guard width >= 0, height >= 0 else { return .null }
        return CGRect(x: rect.origin.x + dx, y: rect.origin.y + dy, width: width, height: height)
    }

    /// The rectangle moved
    public func offsetBy(dx: CGFloat, dy: CGFloat) -> CGRect {
        guard !isNull else { return .null }
        return CGRect(x: origin.x + dx, y: origin.y + dy, width: size.width, height: size.height)
    }
}

extension CGPoint: CustomStringConvertible {
    public var description: String { "(\(x), \(y))" }
}

extension CGSize: CustomStringConvertible {
    public var description: String { "(\(width), \(height))" }
}

extension CGRect: CustomStringConvertible {
    public var description: String { "(\(origin), \(size))" }
}
#endif
