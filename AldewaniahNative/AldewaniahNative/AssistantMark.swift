//
//  AssistantMark.swift
//  AldewaniahNative
//
//  THE ASSISTANT MARK, natively.
//
//  The same drawing the web build ships as an inline SVG: a pointed
//  Dewaniah arch read as a speech bubble, with an AI spark inside it. The
//  two are kept to the SAME 24×24 coordinate space and the SAME control
//  points, so a change to one can be transcribed to the other rather than
//  redrawn by eye — which is how two "identical" marks drift into two
//  different logos.
//
//  Both surfaces used `Image(systemName: "sparkles")` before this: a stock
//  symbol that says "AI" in general and says nothing about the Dewaniah.
//

import SwiftUI

/// The arch-and-spark mark, drawn to fill whatever square it is given.
struct AssistantMark: View {
    /// Stroke weight in the 24×24 design space; scaled with everything else.
    var lineWidth: CGFloat = 1.7

    var body: some View {
        GeometryReader { geo in
            // One scale factor for the whole drawing. Taking `min` keeps the
            // mark square inside a non-square frame instead of shearing it.
            let s = min(geo.size.width, geo.size.height) / 24

            ZStack {
                Self.arch(s)
                    .stroke(style: StrokeStyle(lineWidth: lineWidth * s,
                                               lineCap: .round,
                                               lineJoin: .round))
                Self.spark(s)
                    .fill()
            }
            // Centre the square drawing in the frame it was handed.
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    /// The bubble: apex at top centre, walls down each side, a flat foot,
    /// and the tail dropping bottom-LEFT — the app is Arabic-first and the
    /// launcher is pinned to the leading edge.
    static func arch(_ s: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 12 * s, y: 2.8 * s))
        p.addCurve(to: CGPoint(x: 5.2 * s, y: 10.9 * s),
                   control1: CGPoint(x: 8.3 * s, y: 3.8 * s),
                   control2: CGPoint(x: 5.2 * s, y: 6.9 * s))
        p.addLine(to: CGPoint(x: 5.2 * s, y: 14.6 * s))
        p.addCurve(to: CGPoint(x: 7.5 * s, y: 16.9 * s),
                   control1: CGPoint(x: 5.2 * s, y: 16.0 * s),
                   control2: CGPoint(x: 6.1 * s, y: 16.9 * s))
        p.addLine(to: CGPoint(x: 9.9 * s, y: 16.9 * s))
        p.addLine(to: CGPoint(x: 8.9 * s, y: 20.8 * s))   // tail tip
        p.addLine(to: CGPoint(x: 13.4 * s, y: 16.9 * s))
        p.addLine(to: CGPoint(x: 16.5 * s, y: 16.9 * s))
        p.addCurve(to: CGPoint(x: 18.8 * s, y: 14.6 * s),
                   control1: CGPoint(x: 17.9 * s, y: 16.9 * s),
                   control2: CGPoint(x: 18.8 * s, y: 16.0 * s))
        p.addLine(to: CGPoint(x: 18.8 * s, y: 10.9 * s))
        p.addCurve(to: CGPoint(x: 12 * s, y: 2.8 * s),
                   control1: CGPoint(x: 18.8 * s, y: 6.9 * s),
                   control2: CGPoint(x: 15.7 * s, y: 3.8 * s))
        p.closeSubpath()
        return p
    }

    /// The four-point spark, centred at (12, 10.1) inside the bubble.
    static func spark(_ s: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 12 * s, y: 6.2 * s))
        p.addCurve(to: CGPoint(x: 15.9 * s, y: 10.1 * s),
                   control1: CGPoint(x: 12.45 * s, y: 8.85 * s),
                   control2: CGPoint(x: 13.25 * s, y: 9.65 * s))
        p.addCurve(to: CGPoint(x: 12 * s, y: 14.0 * s),
                   control1: CGPoint(x: 13.25 * s, y: 10.55 * s),
                   control2: CGPoint(x: 12.45 * s, y: 11.35 * s))
        p.addCurve(to: CGPoint(x: 8.1 * s, y: 10.1 * s),
                   control1: CGPoint(x: 11.55 * s, y: 11.35 * s),
                   control2: CGPoint(x: 10.75 * s, y: 10.55 * s))
        p.addCurve(to: CGPoint(x: 12 * s, y: 6.2 * s),
                   control1: CGPoint(x: 10.75 * s, y: 9.65 * s),
                   control2: CGPoint(x: 11.55 * s, y: 8.85 * s))
        p.closeSubpath()
        return p
    }
}

#Preview {
    HStack(spacing: 24) {
        AssistantMark().frame(width: 54, height: 54).foregroundStyle(Theme.gold)
        AssistantMark().frame(width: 28, height: 28).foregroundStyle(Theme.gold)
        AssistantMark().frame(width: 18, height: 18).foregroundStyle(Theme.gold)
    }
    .padding(30)
    .background(Theme.navy)
}
