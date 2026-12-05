import SwiftUI

/// Bakkal Amca'nın animasyonlu yüzü: kasket, kaşlar, göz kırpan gözler,
/// bıyık, konuşurken açılıp kapanan ağız ve kocaman sakal.
/// Çizim 200x240'lık sanal bir alanda yapılır ve ekrana ölçeklenir.
struct AmcaFaceView: View {
    var mood: AmcaMood
    var glasses: Bool = false

    private let skin = Color(red: 0.95, green: 0.78, blue: 0.62)
    private let skinShade = Color(red: 0.88, green: 0.66, blue: 0.50)
    private let beardLight = Color(white: 0.93)
    private let beardDark = Color(white: 0.72)
    private let capColor = Color(red: 0.36, green: 0.25, blue: 0.18)

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                let s = min(geo.size.width / 200, geo.size.height / 240)
                face(t: t, s: s)
                    .frame(width: 200 * s, height: 240 * s)
                    .rotationEffect(.degrees(headTilt(t)), anchor: .bottom)
                    .offset(y: mood == .listening ? -3 * s : 0)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
        }
        .accessibilityLabel("Bakkal Amca")
    }

    // MARK: - Animasyon değerleri

    private func headTilt(_ t: Double) -> Double {
        switch mood {
        case .speaking: return sin(t * 3.2) * 2.2
        case .thinking: return -4 + sin(t * 1.3) * 1.5
        case .listening: return 3
        case .idle: return sin(t * 0.8) * 1.2
        case .happy: return sin(t * 6) * 4
        }
    }

    private func isBlinking(_ t: Double) -> Bool {
        let cycle = t.truncatingRemainder(dividingBy: 4.2)
        return cycle < 0.13 || (mood == .idle && cycle > 2.0 && cycle < 2.1 && Int(t / 4.2) % 3 == 0)
    }

    private func mouthOpen(_ t: Double) -> CGFloat {
        switch mood {
        case .speaking:
            let v = abs(sin(t * 11) * 0.6 + sin(t * 7.3 + 1.1) * 0.4)
            return CGFloat(0.15 + 0.85 * v)
        case .thinking: return 0.25
        case .listening: return 0.12
        case .idle: return 0.05
        case .happy: return 0.45
        }
    }

    private func gaze(_ t: Double) -> CGSize {
        switch mood {
        case .thinking: return CGSize(width: 4 * cos(t * 1.7), height: -5)
        case .listening: return .zero
        case .speaking: return CGSize(width: 1.5 * sin(t * 0.9), height: 0)
        case .idle: return CGSize(width: 3.5 * sin(t * 0.6), height: 1.5 * sin(t * 0.37))
        case .happy: return .zero
        }
    }

    // MARK: - Çizim

    private func face(t: Double, s: CGFloat) -> some View {
        let blink = isBlinking(t)
        let open = mouthOpen(t)
        let g = gaze(t)
        return ZStack {
            headLayer(s: s)
            browsAndEyes(blink: blink, gaze: g, s: s)
            beardAndMouth(open: open, s: s)
            if glasses { glassesLayer(s: s) }
        }
    }

    private func headLayer(s: CGFloat) -> some View {
        ZStack {
            // Kulaklar
            place(Ellipse().fill(skinShade), 24, 118, 24, 38, s)
            place(Ellipse().fill(skinShade), 176, 118, 24, 38, s)
            // Kafa
            place(Ellipse().fill(skin), 100, 112, 156, 178, s)
            // Kasketin altından çıkan kır saçlar
            place(Ellipse().fill(beardDark), 30, 86, 22, 34, s)
            place(Ellipse().fill(beardDark), 170, 86, 22, 34, s)
            // Kasket
            place(UnevenRoundedRectangle(cornerRadii: .init(topLeading: 70 * s, bottomLeading: 8 * s,
                                                             bottomTrailing: 8 * s, topTrailing: 70 * s))
                    .fill(capColor), 100, 44, 158, 50, s)
            place(Capsule().fill(capColor.opacity(0.75)), 100, 70, 150, 14, s)
            place(Capsule().fill(Color.white.opacity(0.12)), 82, 34, 60, 8, s)
            // Yanak allığı
            place(Ellipse().fill(Color.red.opacity(0.18)), 52, 128, 24, 14, s)
            place(Ellipse().fill(Color.red.opacity(0.18)), 148, 128, 24, 14, s)
        }
    }

    private func browsAndEyes(blink: Bool, gaze g: CGSize, s: CGFloat) -> some View {
        let lift: CGFloat = mood == .listening ? -5 : (mood == .thinking ? -3 : 0)
        let rightExtra: CGFloat = mood == .thinking ? -4 : 0
        return ZStack {
            Capsule().fill(beardDark)
                .frame(width: 40 * s, height: 11 * s)
                .rotationEffect(.degrees(mood == .thinking ? -12 : -6))
                .position(x: 68 * s, y: (84 + lift) * s)
            Capsule().fill(beardDark)
                .frame(width: 40 * s, height: 11 * s)
                .rotationEffect(.degrees(mood == .thinking ? 14 : 6))
                .position(x: 132 * s, y: (84 + lift + rightExtra) * s)
            eye(x: 68, y: 104, blink: blink, gaze: g, s: s)
            eye(x: 132, y: 104, blink: blink, gaze: g, s: s)
        }
    }

    private func beardAndMouth(open: CGFloat, s: CGFloat) -> some View {
        let mouthH: CGFloat = 4 + open * 22
        return ZStack {
            // Sakal
            BeardShape()
                .fill(LinearGradient(colors: [beardLight, beardDark], startPoint: .top, endPoint: .bottom))
                .overlay(BeardShape().stroke(beardDark.opacity(0.6), lineWidth: 1.2 * s))
                .frame(width: 200 * s, height: 240 * s)

            // Ağız
            ZStack {
                Ellipse().fill(Color(red: 0.35, green: 0.08, blue: 0.08))
                Ellipse()
                    .fill(Color(red: 0.9, green: 0.42, blue: 0.45))
                    .frame(width: 18 * s, height: max(0, mouthH - 8) * 0.55 * s)
                    .offset(y: mouthH * 0.22 * s)
            }
            .frame(width: (30 + open * 6) * s, height: mouthH * s)
            .clipShape(Ellipse())
            .position(x: 100 * s, y: (170 + open * 5) * s)

            // Burun
            place(Ellipse().fill(skinShade), 100, 128, 26, 32, s)
            place(Ellipse().fill(Color.white.opacity(0.25)), 95, 121, 7, 9, s)

            // Bıyık
            MustacheShape()
                .fill(LinearGradient(colors: [beardDark, Color(white: 0.85)], startPoint: .bottom, endPoint: .top))
                .frame(width: 200 * s, height: 240 * s)
                .offset(y: -open * 1.5 * s)
        }
    }

    /// Kamerayla bakarken takılan okuma gözlüğü
    private func glassesLayer(s: CGFloat) -> some View {
        ZStack {
            Circle().stroke(Color.black.opacity(0.75), lineWidth: 3 * s)
                .frame(width: 38 * s, height: 38 * s).position(x: 68 * s, y: 104 * s)
            Circle().stroke(Color.black.opacity(0.75), lineWidth: 3 * s)
                .frame(width: 38 * s, height: 38 * s).position(x: 132 * s, y: 104 * s)
            Capsule().fill(Color.black.opacity(0.75))
                .frame(width: 26 * s, height: 3 * s).position(x: 100 * s, y: 100 * s)
            Circle().fill(Color.white.opacity(0.15))
                .frame(width: 34 * s, height: 34 * s).position(x: 68 * s, y: 104 * s)
            Circle().fill(Color.white.opacity(0.15))
                .frame(width: 34 * s, height: 34 * s).position(x: 132 * s, y: 104 * s)
        }
    }

    private func eye(x: CGFloat, y: CGFloat, blink: Bool, gaze: CGSize, s: CGFloat) -> some View {
        let h: CGFloat = blink ? 3 : (mood == .listening ? 28 : (mood == .happy ? 12 : 24))
        return ZStack {
            Ellipse().fill(Color.white)
            if !blink {
                Circle().fill(Color(red: 0.25, green: 0.17, blue: 0.1))
                    .frame(width: 14 * s, height: 14 * s)
                    .overlay(Circle().fill(Color.black).frame(width: 7 * s, height: 7 * s))
                    .overlay(Circle().fill(Color.white).frame(width: 4 * s, height: 4 * s).offset(x: 2.5 * s, y: -2.5 * s))
                    .offset(x: gaze.width * s, y: gaze.height * s)
            }
        }
        .frame(width: 28 * s, height: h * s)
        .clipShape(Ellipse())
        .overlay(Ellipse().stroke(Color.black.opacity(0.25), lineWidth: 1 * s))
        .position(x: x * s, y: y * s)
    }

    private func place<V: View>(_ v: V, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ s: CGFloat) -> some View {
        v.frame(width: w * s, height: h * s).position(x: x * s, y: y * s)
    }
}

// MARK: - Şekiller (200x240 sanal alana göre)

private func pt(_ r: CGRect, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
    CGPoint(x: r.minX + x * r.width / 200, y: r.minY + y * r.height / 240)
}

struct BeardShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: pt(r, 26, 108))
        p.addCurve(to: pt(r, 100, 238), control1: pt(r, 18, 192), control2: pt(r, 58, 236))
        p.addCurve(to: pt(r, 174, 108), control1: pt(r, 142, 236), control2: pt(r, 182, 192))
        // yanaktan ağız çevresine doğru iç kenar
        p.addCurve(to: pt(r, 146, 146), control1: pt(r, 170, 132), control2: pt(r, 160, 146))
        p.addCurve(to: pt(r, 100, 146), control1: pt(r, 128, 146), control2: pt(r, 116, 140))
        p.addCurve(to: pt(r, 54, 146), control1: pt(r, 84, 140), control2: pt(r, 72, 146))
        p.addCurve(to: pt(r, 26, 108), control1: pt(r, 40, 146), control2: pt(r, 30, 132))
        p.closeSubpath()
        return p
    }
}

struct MustacheShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: pt(r, 100, 146))
        p.addCurve(to: pt(r, 54, 164), control1: pt(r, 86, 134), control2: pt(r, 62, 136))
        p.addCurve(to: pt(r, 100, 158), control1: pt(r, 70, 170), control2: pt(r, 88, 164))
        p.addCurve(to: pt(r, 146, 164), control1: pt(r, 112, 164), control2: pt(r, 130, 170))
        p.addCurve(to: pt(r, 100, 146), control1: pt(r, 138, 136), control2: pt(r, 114, 134))
        p.closeSubpath()
        return p
    }
}
