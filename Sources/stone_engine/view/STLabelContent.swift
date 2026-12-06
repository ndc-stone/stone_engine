/*
STLabelContent.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// The document a text parser last read a label's text as.
///
/// A label is parsed again for every size it is fitted to, and a markup is
/// read the same way each time. Kept here, it is read once for each text
struct STTextParserCache {
    private var text: String?
    private var document: STDocument?

    /// The document the text reads as, read again only where the text is not
    /// the one last read
    mutating func document(for text: String?, parser: STTextParser) -> STDocument {
        if let document = document, self.text == text {
            return document
        }
        let document = parser.document(from: text ?? "")
        self.text = text
        self.document = document
        return document
    }
}

extension STParser {
    /// Parses what a label was given to set: the document where it was given
    /// one, the text read by its parser where it was given one of those, and
    /// the text as it stands otherwise
    func parse(
        text: String?,
        document: STDocument?,
        textParser: STTextParser?,
        cache: inout STTextParserCache
    ) {
        // For a document
        if let document = document {
            parse(document: document)
        }
        // For a text read by a parser
        else if let textParser = textParser {
            parse(document: cache.document(for: text, parser: textParser))
        }
        // For a plain text
        else {
            parse(text: text)
        }
    }
}
