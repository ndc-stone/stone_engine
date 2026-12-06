/*
STWordRanges.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

// Apple's Foundation finds the words of a text itself
#if !STONE_APPLE
#if os(Android)
import CStoneAndroid
#endif

/// The words of a text, as a reader of Japanese finds them: by a dictionary
/// where no spaces set them apart. Spaces and punctuation between them are no
/// words.
///
/// Found by the ICU of the system on Android, and nil where there is none to
/// ask
func STWordRanges(in text: String) -> [Range<String.Index>]? {
    #if os(Android)
    // Ask ICU, in the UTF-16 it reads
    let units = Array(text.utf16)
    guard !units.isEmpty else { return [] }
    var bounds = [Int32](repeating: 0, count: units.count * 2 + 2)
    let count = units.withUnsafeBufferPointer { unitBuffer in
        bounds.withUnsafeMutableBufferPointer { boundBuffer in
            stone_word_ranges(unitBuffer.baseAddress, Int32(units.count), boundBuffer.baseAddress, Int32(boundBuffer.count))
        }
    }
    guard count >= 0 else { return nil }

    // And turn its offsets into places in the text. They are taken in
    // order, so the walk along the text goes on from the last
    var ranges = [Range<String.Index>]()
    ranges.reserveCapacity(Int(count) / 2)
    let utf16 = text.utf16
    var index = utf16.startIndex
    var offset = 0
    func place(_ target: Int) -> String.Index {
        index = utf16.index(index, offsetBy: target - offset)
        offset = target
        return index
    }
    for pair in stride(from: 0, to: Int(count), by: 2) {
        let lower = place(Int(bounds[pair]))
        let upper = place(Int(bounds[pair + 1]))
        ranges.append(lower ..< upper)
    }
    return ranges
    #else
    return nil
    #endif
}
#endif
