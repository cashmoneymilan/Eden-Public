import SwiftUI

/// The small SVG subset used by the design source. Invalid input fails instead of looping or guessing.
enum ExerciseSVGPath {
    enum ParseError: Error { case invalidPath }
    static func parse(_ source: String) throws -> Path {
        let regex = try NSRegularExpression(pattern: "[MLHVCZmlhvcz]|[-+]?(?:[0-9]*\\.[0-9]+|[0-9]+\\.?[0-9]*)(?:[eE][-+]?[0-9]+)?")
        let range = NSRange(source.startIndex..., in: source)
        let matches = regex.matches(in: source, range: range)
        let residue = regex.stringByReplacingMatches(in: source, range: range, withTemplate: "")
        guard residue.allSatisfy({ $0.isWhitespace || $0 == "," }) else { throw ParseError.invalidPath }
        let tokens = matches.map { String(source[Range($0.range, in: source)!]) }
        var index = 0, path = Path(), point = CGPoint.zero, start = CGPoint.zero
        var command: String?
        func number() throws -> CGFloat {
            guard index < tokens.count, let value = Double(tokens[index]), value.isFinite else { throw ParseError.invalidPath }
            index += 1
            return CGFloat(value)
        }
        while index < tokens.count {
            if tokens[index].first?.isLetter == true { command = tokens[index]; index += 1 }
            guard let cmd = command else { throw ParseError.invalidPath }
            let relative = cmd == cmd.lowercased()
            let base = relative ? point : .zero
            switch cmd.uppercased() {
            case "M", "L":
                let next = try CGPoint(x: number() + base.x, y: number() + base.y)
                if cmd.uppercased() == "M" {
                    path.move(to: next); start = next; command = relative ? "l" : "L"
                } else { path.addLine(to: next) }
                point = next
            case "H": point.x = try number() + base.x; path.addLine(to: point)
            case "V": point.y = try number() + base.y; path.addLine(to: point)
            case "C":
                let c1 = try CGPoint(x: number() + base.x, y: number() + base.y)
                let c2 = try CGPoint(x: number() + base.x, y: number() + base.y)
                let end = try CGPoint(x: number() + base.x, y: number() + base.y)
                path.addCurve(to: end, control1: c1, control2: c2); point = end
            case "Z": path.closeSubpath(); point = start; command = nil
            default: throw ParseError.invalidPath
            }
        }
        return path
    }
}

struct ExerciseMuscleMap: View {
    enum Side { case front, back }
    var primary: [String]
    var secondary: [String] = []
    var side: Side = .front
    @Environment(\.look) private var look

    static func thumbnailSide(for exercise: LibraryExercise) -> Side {
        let primary = Set(exercise.primaryMuscles.compactMap { ExerciseMuscles.shapes[$0] })
        let frontCount = Set(front.compactMap(\.muscle)).intersection(primary).count
        let backCount = Set(back.compactMap(\.muscle)).intersection(primary).count
        return backCount > frontCount ? .back : .front
    }
    var body: some View {
        let bright = Set(primary.compactMap { ExerciseMuscles.shapes[$0] })
        let soft = Set(secondary.compactMap { ExerciseMuscles.shapes[$0] })
        Canvas { context, size in
            let scale = min(size.width / 120, size.height / 250)
            let transform = CGAffineTransform(translationX: (size.width - 120 * scale) / 2, y: (size.height - 250 * scale) / 2)
                .scaledBy(x: scale, y: scale)
            for shape in side == .front ? Self.front : Self.back {
                let path = shape.path.applying(transform)
                let fill: Color = shape.muscle.map {
                    bright.contains($0) ? look.accentInk : (soft.contains($0) ? look.accentInk.opacity(0.42) : look.track)
                } ?? look.raise
                context.fill(path, with: .color(fill))
                if shape.muscle != nil { context.stroke(path, with: .color(look.faint.opacity(0.35)), lineWidth: 0.8 * scale) }
            }
        }
        .accessibilityLabel("\(side == .front ? "Front" : "Back") muscle map. Primary: \(primary.joined(separator: ", ")). Secondary: \(secondary.joined(separator: ", ")).")
    }
    struct Part {
        var muscle: String?
        var path: Path
        static func svg(_ muscle: String?, _ data: String) -> Part {
            // All paths are copied from the checked-in mockup and covered by parser tests.
            Part(muscle: muscle, path: (try? ExerciseSVGPath.parse(data)) ?? Path())
        }
        static func ellipse(_ muscle: String?, _ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> Part {
            Part(muscle: muscle, path: Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)))
        }
        static func rect(_ muscle: String?, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Part {
            Part(muscle: muscle, path: Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r))
        }
    }
    static let front: [Part] = [
        .ellipse(nil, 60, 18, 13, 13),
        .svg(nil, "M52 30h16l2 10H50z"),
        .svg(nil, "M30 44c10-6 50-6 60 0l8 8 6 60-8 44H24l-8-44 6-60z"),
        .svg(nil, "M38 150h44l4 92H66l-6-60-6 60H34z"),
        .svg("traps", "M46 40l14-4 14 4-6 4H52z"),
        .ellipse("shoulders", 31, 54, 9, 10),
        .ellipse("shoulders", 89, 54, 9, 10),
        .svg("chest", "M40 50c6-4 16-3 19 0v18c-8 4-17 3-22-2-2-7-1-12 3-16z"),
        .svg("chest", "M80 50c-6-4-16-3-19 0v18c8 4 17 3 22-2 2-7 1-12-3-16z"),
        .svg("biceps", "M22 66c4-3 9-2 11 2l-1 22c-4 3-9 2-11-2z"),
        .svg("biceps", "M98 66c-4-3-9-2-11 2l1 22c4 3 9 2 11-2z"),
        .svg("forearms", "M19 94c4-3 9-2 11 1l-4 34c-3 2-6 2-8 0z"),
        .svg("forearms", "M101 94c-4-3-9-2-11 1l4 34c3 2 6 2 8 0z"),
        .rect("abdominals", 50, 74, 9, 12, 3),
        .rect("abdominals", 61, 74, 9, 12, 3),
        .rect("abdominals", 50, 89, 9, 12, 3),
        .rect("abdominals", 61, 89, 9, 12, 3),
        .rect("abdominals", 50, 104, 9, 14, 3),
        .rect("abdominals", 61, 104, 9, 14, 3),
        .svg("obliques", "M40 76l8 2v40l-8-6z"),
        .svg("obliques", "M80 76l-8 2v40l8-6z"),
        .svg("quadriceps", "M40 152c6-4 15-3 18 2l-2 44c-5 4-12 4-16-1z"),
        .svg("quadriceps", "M80 152c-6-4-15-3-18 2l2 44c5 4 12 4 16-1z"),
        .svg("adductors", "M56 154l4 4 4-4-2 22h-4z"),
        .svg("calves", "M40 208c4-3 10-3 13 0l-2 30h-9z"),
        .svg("calves", "M80 208c-4-3-10-3-13 0l2 30h9z"),
    ]
    static let back: [Part] = [
        .ellipse(nil, 60, 18, 13, 13),
        .svg(nil, "M52 30h16l2 10H50z"),
        .svg(nil, "M30 44c10-6 50-6 60 0l8 8 6 60-8 44H24l-8-44 6-60z"),
        .svg(nil, "M38 150h44l4 92H66l-6-60-6 60H34z"),
        .svg("traps", "M44 40l16-6 16 6-6 22-10 6-10-6z"),
        .ellipse("shoulders", 31, 54, 9, 10),
        .ellipse("shoulders", 89, 54, 9, 10),
        .svg("lats", "M40 60l10 4 2 30-10 10c-4-14-5-30-2-44z"),
        .svg("lats", "M80 60l-10 4-2 30 10 10c4-14 5-30 2-44z"),
        .svg("middle-back", "M52 66l8 4 8-4-2 24h-12z"),
        .svg("lower-back", "M50 94h20l-2 22H52z"),
        .svg("triceps", "M22 66c4-3 9-2 11 2l-1 22c-4 3-9 2-11-2z"),
        .svg("triceps", "M98 66c-4-3-9-2-11 2l1 22c4 3 9 2 11-2z"),
        .svg("forearms", "M19 94c4-3 9-2 11 1l-4 34c-3 2-6 2-8 0z"),
        .svg("forearms", "M101 94c-4-3-9-2-11 1l4 34c3 2 6 2 8 0z"),
        .svg("glutes", "M40 124c6-4 16-4 19 2v20c-7 3-15 2-19-3z"),
        .svg("glutes", "M80 124c-6-4-16-4-19 2v20c7 3 15 2 19-3z"),
        .svg("hamstrings", "M40 152c6-2 14-1 17 2l-2 44c-5 4-11 3-15-1z"),
        .svg("hamstrings", "M80 152c-6-2-14-1-17 2l2 44c5 4 11 3 15-1z"),
        .svg("calves", "M39 206c5-4 12-3 14 1l-2 32h-10z"),
        .svg("calves", "M81 206c-5-4-12-3-14 1l2 32h10z"),
    ]
}
