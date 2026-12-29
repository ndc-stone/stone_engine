/*
STFontFile.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(WASILibc)
import WASILibc
#elseif canImport(Android)
import Android
#endif

/// A font file, mapped into memory rather than read: a CJK face runs to
/// tens of megabytes, of which a text touches a few pages.
///
/// Where there are no files to map — in a browser — the fonts are handed
/// over as bytes (`register(_:path:)`) and kept, each under a path of its
/// own, for as long as the process runs
final class STFontFile {
    let path: String
    let bytes: STFontBytes
    private let length: Int

    /// Whether the bytes are mapped from the file, and are to be unmapped
    private let isMapped: Bool

    /// The file at the path given, or nil where it cannot be opened
    init?(path: String) {
        if let registered = Self.registered[path] {
            self.path = path
            self.length = registered.count
            self.bytes = STFontBytes(base: UnsafeRawPointer(registered.baseAddress!), count: registered.count)
            self.isMapped = false
            return
        }

        #if os(WASI)
        return nil
        #else
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var status = stat()
        guard fstat(fd, &status) == 0, status.st_size > 12 else { return nil }
        let length = Int(status.st_size)

        // Optional where the C library says nothing of null, and not where it
        // does; MAP_FAILED, which is -1, is not brought into Swift everywhere
        let mapped: UnsafeMutableRawPointer? = mmap(nil, length, PROT_READ, MAP_PRIVATE, fd, 0)
        guard let address = mapped, address != UnsafeMutableRawPointer(bitPattern: -1) else { return nil }

        self.path = path
        self.length = length
        self.bytes = STFontBytes(base: UnsafeRawPointer(address), count: length)
        self.isMapped = true
        #endif
    }

    deinit {
        #if !os(WASI)
        if isMapped {
            munmap(UnsafeMutableRawPointer(mutating: bytes.base), length)
        }
        #endif
    }

    //--------------------------------------------------------------//
    // MARK: - Fonts handed over as bytes
    //--------------------------------------------------------------//

    /// The fonts handed over, by the path each was given under. Never let go:
    /// the faces read from them point into them
    private static var registered = [String: UnsafeMutableRawBufferPointer]()

    /// The paths of the fonts handed over, in the order they were
    static private(set) var registeredPaths = [String]()

    /// Keeps a copy of a font's bytes, to be opened by the path given as a
    /// file would be. False where the bytes are no font, or the path is taken
    @discardableResult
    static func register(_ bytes: UnsafeRawBufferPointer, path: String) -> Bool {
        guard registered[path] == nil, bytes.count > 12 else { return false }
        let copy = UnsafeMutableRawBufferPointer.allocate(byteCount: bytes.count, alignment: 8)
        copy.copyMemory(from: bytes)
        registered[path] = copy
        registeredPaths.append(path)
        return true
    }

    /// Where each face of the file starts: one for a font, as many as it holds
    /// for a collection (`ttcf`)
    var faceOffsets: [Int] {
        guard bytes.tag(at: 0) == STFontTableTag("ttcf") else { return [0] }
        let count = Int(bytes.u32(at: 8))
        return (0 ..< count).map { Int(bytes.u32(at: 12 + $0 * 4)) }
    }
}

/// The bytes of a font file, read big-endian as fonts are written. A read
/// past the end gives nought rather than stopping, so that a damaged font
/// sets as missing glyphs instead of bringing the text down
struct STFontBytes {
    let base: UnsafeRawPointer
    let count: Int

    @inline(__always)
    func u8(at offset: Int) -> UInt8 {
        guard offset >= 0, offset < count else { return 0 }
        return base.load(fromByteOffset: offset, as: UInt8.self)
    }

    @inline(__always)
    func u16(at offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= count else { return 0 }
        return UInt16(base.load(fromByteOffset: offset, as: UInt8.self)) << 8
            | UInt16(base.load(fromByteOffset: offset + 1, as: UInt8.self))
    }

    @inline(__always)
    func i16(at offset: Int) -> Int16 {
        Int16(bitPattern: u16(at: offset))
    }

    @inline(__always)
    func u32(at offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= count else { return 0 }
        return UInt32(u16(at: offset)) << 16 | UInt32(u16(at: offset + 2))
    }

    @inline(__always)
    func tag(at offset: Int) -> UInt32 {
        u32(at: offset)
    }

    /// The bytes of a range, copied out
    func data(in range: Range<Int>) -> Data {
        guard range.lowerBound >= 0, range.upperBound <= count, !range.isEmpty else { return Data() }
        return Data(bytes: base + range.lowerBound, count: range.count)
    }
}
