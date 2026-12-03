/*
RichTextAttachments.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

import SwiftUI
import stone_engine

/// The views attachments of a view are shown with, by the value each was
/// given
enum RichTextAttachmentID: String {
    case badge
    case toggle
    case gauge
    case photo
    case card
}

struct RichTextAttachmentView: View {
    let attachment: STAttachment

    var body: some View {
        if case .view(let value) = attachment.content,
           let id = value.base as? String,
           let kind = RichTextAttachmentID(rawValue: id) {
            switch kind {
            case .badge:
                Text("新")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Capsule().fill(.red))
            case .toggle:
                ToggleAttachment()
            case .gauge:
                GaugeAttachment()
            case .photo:
                PhotoAttachment(title: "庭の猫", systemImage: "cat.fill", colors: [.orange, .pink])
            case .card:
                PhotoAttachment(title: "SwiftUI のビュー", systemImage: "swift", colors: [.blue, .purple])
            }
        }
    }
}

/// A switch set in a line, which keeps working as a switch
///
/// It is drawn here rather than with a Toggle, whose switch on iOS keeps
/// its own size and would spill over the letters beside it
private struct ToggleAttachment: View {
    @State private var isOn = true

    var body: some View {
        GeometryReader { proxy in
            let knob = proxy.size.height - 4
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? Color.green : Color.gray.opacity(0.4))
                Circle()
                    .fill(.white)
                    .frame(width: knob, height: knob)
                    .padding(2)
                    .shadow(radius: 0.5)
            }
        }
        .contentShape(Capsule())
        .onTapGesture {
            withAnimation(.snappy) { isOn.toggle() }
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isOn ? "オン" : "オフ")
    }
}

/// A small gauge, filled to a value that moves when it is tapped
private struct GaugeAttachment: View {
    @State private var value = 0.6

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(.green).frame(width: proxy.size.width * value)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation { value = value >= 1 ? 0.2 : min(value + 0.2, 1) }
        }
    }
}

/// A picture made of a symbol on a gradient, with a caption
private struct PhotoAttachment: View {
    let title: String
    let systemImage: String
    let colors: [Color]

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: systemImage)
                .resizable()
                .scaledToFit()
                .foregroundStyle(.white.opacity(0.85))
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(title)
                .font(.caption2.bold())
                .foregroundStyle(.white)
                .padding(6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// Images drawn here rather than read from files, so that the sample needs
/// no assets
enum RichTextImages {
    /// A square of a gradient between two colours, with a circle in it
    static func make(_ from: CGColor, _ to: CGColor, size: Int = 96) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let gradient = CGGradient(colorsSpace: space, colors: [from, to] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(
            gradient, start: .zero, end: CGPoint(x: size, y: size), options: []
        )
        context.setFillColor(CGColor(gray: 1, alpha: 0.75))
        let inset = CGFloat(size) * 0.3
        context.fillEllipse(in: CGRect(x: inset, y: inset, width: CGFloat(size) - inset * 2, height: CGFloat(size) - inset * 2))
        return context.makeImage()!
    }

    static let sky = make(CGColor(srgbRed: 0.35, green: 0.6, blue: 1, alpha: 1), CGColor(srgbRed: 0.1, green: 0.3, blue: 0.8, alpha: 1))
    static let sunset = make(CGColor(srgbRed: 1, green: 0.75, blue: 0.3, alpha: 1), CGColor(srgbRed: 0.9, green: 0.3, blue: 0.35, alpha: 1))
    static let leaf = make(CGColor(srgbRed: 0.55, green: 0.85, blue: 0.4, alpha: 1), CGColor(srgbRed: 0.15, green: 0.55, blue: 0.3, alpha: 1))
}
