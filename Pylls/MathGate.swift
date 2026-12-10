import SwiftUI

/// Grown-ups and older siblings unlock with a math problem instead of a PIN.
/// Grown-ups: 7th grade and up (equations, negatives, percents, exponents).
/// Older siblings: 4th grade and up (multi-digit multiplying, dividing, fractions of a number).
enum MathLevel {
    case grownUp, sibling
}

enum ParentUnlock {
    /// On by default: the Grown-ups area asks a math problem; the Parent PIN is the backup.
    static let mathKey = "pylls.parent.unlock-math.v1"
    static var usesMath: Bool { UserDefaults.standard.object(forKey: mathKey) as? Bool ?? true }
    /// Something protects the Grown-ups area (a math problem or a saved PIN).
    static var isConfigured: Bool { usesMath || ParentPINStore.read() != nil }
}

struct MathProblem: Equatable {
    let question: String
    let answer: Int

    static func make(_ level: MathLevel) -> MathProblem {
        switch level {
        case .grownUp: return grownUp()
        case .sibling: return sibling()
        }
    }

    private static func grownUp() -> MathProblem {
        switch Int.random(in: 0..<6) {
        case 0: // two-step equation
            let x = Int.random(in: 3...15), a = Int.random(in: 3...9), b = Int.random(in: 4...30)
            return MathProblem(question: "Solve for x:  \(a)x + \(b) = \(a * x + b)", answer: x)
        case 1: // equation with a negative
            let x = Int.random(in: 2...12), a = Int.random(in: 2...8), b = Int.random(in: 5...40)
            return MathProblem(question: "Solve for x:  \(a)x − \(b) = \(a * x - b)", answer: x)
        case 2: // integers
            let a = Int.random(in: 4...12), b = Int.random(in: 3...9), c = Int.random(in: 10...60)
            return MathProblem(question: "(−\(a)) × (−\(b)) − \(c) = ?", answer: a * b - c)
        case 3: // percent
            let pct = [15, 25, 35, 45, 60, 75].randomElement()!
            let n = 20 * Int.random(in: 3...20)
            return MathProblem(question: "What is \(pct)% of \(n)?", answer: pct * n / 100)
        case 4: // exponents and order of operations
            let a = Int.random(in: 3...6), b = Int.random(in: 2...9), c = Int.random(in: 2...5)
            return MathProblem(question: "\(a)³ − \(b)² ÷ 1 + \(c) × 4 = ?", answer: a * a * a - b * b + c * 4)
        default: // distributive property
            let x = Int.random(in: 2...9), a = Int.random(in: 3...7), b = Int.random(in: 2...8), c = Int.random(in: 2...6)
            let total = a * (x + b) - c * x
            return MathProblem(question: "Solve for x:  \(a)(x + \(b)) − \(c)x = \(total)", answer: x)
        }
    }

    private static func sibling() -> MathProblem {
        switch Int.random(in: 0..<4) {
        case 0:
            let a = Int.random(in: 23...89), b = Int.random(in: 4...9)
            return MathProblem(question: "\(a) × \(b) = ?", answer: a * b)
        case 1:
            let b = Int.random(in: 4...12), q = Int.random(in: 12...40)
            return MathProblem(question: "\(b * q) ÷ \(b) = ?", answer: q)
        case 2:
            let d = [3, 4, 5, 6, 8].randomElement()!, n = Int.random(in: 2...(d - 1)), k = Int.random(in: 4...12)
            return MathProblem(question: "What is \(n)/\(d) of \(d * k)?", answer: n * k)
        default:
            let a = Int.random(in: 120...899), b = Int.random(in: 100...a)
            let c = Int.random(in: 11...99)
            return MathProblem(question: "\(a) − \(b) + \(c) = ?", answer: a - b + c)
        }
    }
}

/// Shows one problem; a right answer unlocks, a wrong one brings a new problem.
struct MathChallengeView: View {
    let level: MathLevel
    let onSolved: () -> Void
    @State private var problem: MathProblem
    @State private var answer = ""
    @State private var message: String?

    init(level: MathLevel, onSolved: @escaping () -> Void) {
        self.level = level
        self.onSolved = onSolved
        _problem = State(initialValue: MathProblem.make(level))
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(problem.question)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.6)
                .padding(.vertical, 6)
                .accessibilityLabel("Math problem: \(problem.question)")
            TextField("Answer", text: $answer)
                .font(.title2.monospacedDigit())
                .multilineTextAlignment(.center)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 220)
#if os(iOS)
                .keyboardType(.numbersAndPunctuation)
#endif
                .onChange(of: answer) { v in
                    let f = String(v.filter { $0.isNumber || $0 == "-" || $0 == "−" }.prefix(7))
                    if f != v { answer = f }
                }
                .onSubmit(check)
            if let message {
                Text(message).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            HStack {
                Button("New problem") { next(nil) }
                    .buttonStyle(.bordered)
                Button("Check", action: check)
                    .buttonStyle(.borderedProminent)
                    .disabled(answer.isEmpty)
            }
            .controlSize(.large)
        }
    }

    private func check() {
        let cleaned = answer.replacingOccurrences(of: "−", with: "-")
        if Int(cleaned) == problem.answer {
            answer = ""
            onSolved()
        } else {
            next("Not quite. Try this one.")
        }
    }

    private func next(_ msg: String?) {
        answer = ""
        message = msg
        problem = MathProblem.make(level)
    }
}
