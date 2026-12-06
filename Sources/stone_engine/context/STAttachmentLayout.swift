/*
STAttachmentLayout.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

extension STContext {
    /// Where an attachment is drawn: in the em box of its line, centred
    /// across it or sat on its baseline, and in the middle of the room its run
    /// was given along it
    public func rect(of attachmentRun: STAttachmentRun) -> CGRect {
        guard attachmentRun.runId >= 0, attachmentRun.runId < runs.count else { return .zero }
        let run = runs[attachmentRun.runId]
        let frame = run.frame
        let size = run.advance

        // A figure the text runs around is drawn where it was put, which is
        // its frame
        if isFloat(runId: attachmentRun.runId) {
            return frame
        }

        // A block of its own is set in the middle of the room, and of the
        // lines it reaches over: as many as it takes, its own line among them
        if run.flags.contains(.blockAttachment) {
            let em = adjustFontSize
            let pitch = adjustLineHeight
            let length = direction == .tbRl ? size.width : size.height
            let lines = (max(length - em, 0) / pitch - 0.0001).rounded(.up)
            let extent = lines * pitch + em
            switch direction {
            case .lrTb:
                return CGRect(
                    x: frame.midX - size.width * 0.5,
                    y: frame.minY + (extent - size.height) * 0.5,
                    width: size.width, height: size.height
                )
            case .tbRl:
                return CGRect(
                    x: frame.maxX - extent + (extent - size.width) * 0.5,
                    y: frame.midY - size.height * 0.5,
                    width: size.width, height: size.height
                )
            }
        }

        switch direction {
        case .lrTb:
            let y: CGFloat
            switch attachmentRun.attachment.alignment {
            case .center: y = frame.midY - size.height * 0.5
            case .baseline: y = run.position.y - size.height
            }
            return CGRect(x: frame.midX - size.width * 0.5, y: y, width: size.width, height: size.height)
        case .tbRl:
            return CGRect(x: frame.midX - size.width * 0.5, y: frame.midY - size.height * 0.5, width: size.width, height: size.height)
        }
    }

    /// The attachments of the runs given that are shown, each with where it
    /// is drawn
    func shownAttachments(in runRange: Range<Int>? = nil) -> [(attachmentRun: STAttachmentRun, rect: CGRect)] {
        attachments.compactMap { attachmentRun in
            if let runRange = runRange, !runRange.contains(attachmentRun.runId) { return nil }
            guard attachmentRun.runId < runs.count, runs[attachmentRun.runId].visibility == .visible else { return nil }
            return (attachmentRun, rect(of: attachmentRun))
        }
    }
}
