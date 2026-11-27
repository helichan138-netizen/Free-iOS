// ToolsCalculator.swift —— 工具分区：计算器（基础版，纯本地，无网络）。
// 2026-11-24 新增。照搬暮光 BasicCalculator（aj2.h）：
// 表达式求值 aj2.e0（手写分词 + 求值，不用 NSExpression）；
// 结果格式化 aj2.g0（BigDecimal 保留 15 位有效数字 HALF_UP，去尾零）；
// 阶乘 z51.d（负整数 → “负整数没有阶乘”，参数 >10000 → “阶乘的参数太大了”）。
// 运算符集合照搬暮光，全是 Unicode 字符，键盘符号必须与之一致：
// ( ) ! % √（U+221A） π（U+03C0） + ×（U+00D7） ÷（U+00F7） ^
// −（U+2212）/ -（减号两种写法都认）。
// 注意：结果 0 暮光显示为空串，这里显示“0”（空结果行看起来像坏了）。
import Foundation
import SwiftUI

// MARK: - 求值引擎（纯本地，与界面无关）

/// 求值失败的种类（界面把每种映射成一句中文提示，不闪退）。
private enum CalcError: Error {
    /// 表达式非法：括号不配对、运算符缺操作数、除以 0、开方负数、
    /// 非整数阶乘、幂溢出等。
    case invalid
    /// 阶乘参数是负整数。
    case negativeFactorial
    /// 阶乘参数 > 10000。
    case factorialTooLarge
}

/// token 种类（运算符全部是单字符 token，分词时按字符归类）。
private enum CalcTokenKind {
    case number
    case pi
    case plus
    case minus
    case multiply
    case divide
    case power
    case lparen
    case rparen
    case factorial
    case percent
    case sqrt
}

/// 一个 token：种类 + 数字 token 才有的值。
private struct CalcToken {
    let kind: CalcTokenKind
    let number: NSDecimalNumber?
}

/// 算术统一走这套 behavior：不抛 NSException（溢出 / 除零只回 NaN，
/// 由调用方判 NaN 转“表达式有误”）；scale 38 不截断 Decimal 精度。
private let calcBehavior = NSDecimalNumberHandler(
    roundingMode: .plain,
    scale: 38,
    raiseOnExactness: false,
    raiseOnOverflow: false,
    raiseOnUnderflow: false,
    raiseOnDivideByZero: false
)

/// 取整用的 behavior：scale 0、HALF_UP（.plain 是半值向绝对值大的方向进位）。
private let calcIntHandler = NSDecimalNumberHandler(
    roundingMode: .plain,
    scale: 0,
    raiseOnExactness: false,
    raiseOnOverflow: false,
    raiseOnUnderflow: false,
    raiseOnDivideByZero: false
)

/// 分词：数字（只允许一个小数点）、π、√、括号、阶乘、百分号、四则、
/// 幂、两种减号；非法字符或非法数字字面量回 nil。
private func calcTokenize(_ input: String) -> [CalcToken]? {
    var tokens: [CalcToken] = []
    let chars = Array(input)
    var i = 0
    while i < chars.count {
        let ch = chars[i]
        if ch.isNumber || ch == "." {
            var literal = ""
            var dotCount = 0
            var digitCount = 0
            while i < chars.count && (chars[i].isNumber || chars[i] == ".") {
                if chars[i] == "." {
                    dotCount += 1
                } else {
                    digitCount += 1
                }
                literal.append(chars[i])
                i += 1
            }
            guard dotCount <= 1 && digitCount >= 1 else { return nil }
            let value = NSDecimalNumber(string: literal)
            guard !value.doubleValue.isNaN else { return nil }
            tokens.append(CalcToken(kind: .number, number: value))
        } else if ch == " " {
            i += 1
        } else {
            switch ch {
            case "π":
                tokens.append(CalcToken(kind: .pi, number: nil))
            case "√":
                tokens.append(CalcToken(kind: .sqrt, number: nil))
            case "(":
                tokens.append(CalcToken(kind: .lparen, number: nil))
            case ")":
                tokens.append(CalcToken(kind: .rparen, number: nil))
            case "!":
                tokens.append(CalcToken(kind: .factorial, number: nil))
            case "%":
                tokens.append(CalcToken(kind: .percent, number: nil))
            case "+":
                tokens.append(CalcToken(kind: .plus, number: nil))
            case "×":
                tokens.append(CalcToken(kind: .multiply, number: nil))
            case "÷", "/":
                tokens.append(CalcToken(kind: .divide, number: nil))
            case "^":
                tokens.append(CalcToken(kind: .power, number: nil))
            case "−", "-":
                tokens.append(CalcToken(kind: .minus, number: nil))
            default:
                return nil
            }
            i += 1
        }
    }
    return tokens
}

/// 递归下降求值：表达式（+ −）→ 项（× ÷，含隐式乘法 2π / 2(3) / 2√9）
/// → 幂（右结合）→ 一元（− / √）→ 后缀（! / %）→ 原子（数字 / π / 括号）。
private struct CalcParser {
    private let tokens: [CalcToken]
    private var pos: Int = 0

    init(tokens: [CalcToken]) {
        self.tokens = tokens
    }

    private func peek() -> CalcToken? {
        pos < tokens.count ? tokens[pos] : nil
    }

    private mutating func advance() {
        pos += 1
    }

    mutating func parse() throws -> NSDecimalNumber {
        let value = try parseExpression()
        guard pos == tokens.count else { throw CalcError.invalid }
        guard !value.doubleValue.isNaN else { throw CalcError.invalid }
        return value
    }

    private mutating func parseExpression() throws -> NSDecimalNumber {
        var value = try parseTerm()
        while let tok = peek() {
            switch tok.kind {
            case .plus:
                advance()
                value = value.adding(try parseTerm(), withBehavior: calcBehavior)
            case .minus:
                advance()
                value = value.subtracting(try parseTerm(), withBehavior: calcBehavior)
            default:
                return value
            }
        }
        return value
    }

    private mutating func parseTerm() throws -> NSDecimalNumber {
        var value = try parseFactor()
        while let tok = peek() {
            switch tok.kind {
            case .multiply:
                advance()
                value = value.multiplying(by: try parseFactor(), withBehavior: calcBehavior)
            case .divide:
                advance()
                let rhs = try parseFactor()
                // NSDecimalCompare 对 NaN 回 orderedSame，正好把 NaN 除数也判成非法。
                guard rhs.compare(NSDecimalNumber.zero) != .orderedSame else { throw CalcError.invalid }
                value = value.dividing(by: rhs, withBehavior: calcBehavior)
            case .number, .pi, .lparen, .sqrt:
                // 隐式乘法：2π、2(3+1)、2√9、(2)(3)。
                value = value.multiplying(by: try parseFactor(), withBehavior: calcBehavior)
            default:
                return value
            }
        }
        return value
    }

    private mutating func parseFactor() throws -> NSDecimalNumber {
        let base = try parseUnary()
        guard peek()?.kind == .power else { return base }
        advance()
        let exponent = try parseFactor()
        return try calcPower(base, exponent)
    }

    private mutating func parseUnary() throws -> NSDecimalNumber {
        if let tok = peek() {
            switch tok.kind {
            case .minus:
                advance()
                let value = try parseUnary()
                return value.multiplying(
                    by: NSDecimalNumber(mantissa: 1, exponent: 0, isNegative: true),
                    withBehavior: calcBehavior
                )
            case .sqrt:
                advance()
                let value = try parseUnary()
                guard value.compare(NSDecimalNumber.zero) != .orderedAscending else { throw CalcError.invalid }
                return try calcSqrt(value)
            default:
                break
            }
        }
        return try parsePostfix()
    }

    private mutating func parsePostfix() throws -> NSDecimalNumber {
        var value = try parsePrimary()
        while let tok = peek() {
            switch tok.kind {
            case .factorial:
                advance()
                value = try calcFactorial(value)
            case .percent:
                advance()
                value = value.dividing(
                    by: NSDecimalNumber(mantissa: 100, exponent: 0, isNegative: false),
                    withBehavior: calcBehavior
                )
            default:
                return value
            }
        }
        return value
    }

    private mutating func parsePrimary() throws -> NSDecimalNumber {
        guard let tok = peek() else { throw CalcError.invalid }
        switch tok.kind {
        case .number:
            advance()
            guard let value = tok.number else { throw CalcError.invalid }
            return value
        case .pi:
            advance()
            // π 取 38 位有效数字（Decimal 上限），显示时再按 15 位舍入。
            return NSDecimalNumber(string: "3.14159265358979323846264338327950288")
        case .lparen:
            advance()
            let value = try parseExpression()
            guard peek()?.kind == .rparen else { throw CalcError.invalid }
            advance()
            return value
        default:
            throw CalcError.invalid
        }
    }
}

/// 幂：整数指数走 Decimal 精确乘方；非整数指数走 Double pow 再转回
/// Decimal（显示只取 15 位有效数字，Double 的二进制误差在第 16 位之后）。
/// raising(toPower:) 默认 behavior 溢出会抛 NSException，所以先按
/// Double 估算数量级，超限直接报非法，不调它。
private func calcPower(_ base: NSDecimalNumber, _ exponent: NSDecimalNumber) throws -> NSDecimalNumber {
    guard !base.doubleValue.isNaN && !exponent.doubleValue.isNaN else { throw CalcError.invalid }
    // 指数先看范围（防 intValue 溢出），再判是不是整数。
    guard exponent.doubleValue >= -100000 && exponent.doubleValue <= 100000 else { throw CalcError.invalid }
    let roundedExp = exponent.rounding(accordingToBehavior: calcIntHandler)
    if roundedExp.compare(exponent) == .orderedSame {
        let expInt = exponent.intValue
        if base.compare(NSDecimalNumber.zero) == .orderedSame {
            guard expInt >= 0 else { throw CalcError.invalid }
            return expInt == 0 ? NSDecimalNumber.one : NSDecimalNumber.zero
        }
        // log10(|结果|) ≈ 指数 × log10(|底数|)，Decimal 只能到约 1e127。
        let estimate = Double(expInt) * log10(abs(base.doubleValue))
        guard estimate <= 126 else { throw CalcError.invalid }
        // 下溢到 1e-126 以下：Decimal 装不下这么小的数，直接按 0 算。
        if estimate < -126 { return NSDecimalNumber.zero }
        return base.raising(toPower: expInt)
    }
    let result = pow(base.doubleValue, exponent.doubleValue)
    guard result.isFinite else { throw CalcError.invalid }
    return NSDecimalNumber(value: result)
}

/// 开方：Double sqrt 再转 Decimal（同幂：显示只取 15 位有效数字）。
private func calcSqrt(_ value: NSDecimalNumber) throws -> NSDecimalNumber {
    guard !value.doubleValue.isNaN else { throw CalcError.invalid }
    let result = sqrt(value.doubleValue)
    guard result.isFinite else { throw CalcError.invalid }
    return NSDecimalNumber(value: result)
}

/// 阶乘：负整数 / >10000 按暮光 z51.d 报对应的错；非整数报非法。
/// 10000! 有 35660 位，Decimal 装不下（上限 38 位有效数字），所以用
/// 十进制大整数（每节 9 位）精确算，再转 Decimal：≤38 位直接转，
/// 超过 38 位按 15 位有效数字 HALF_UP 舍入后用 mantissa + exponent 转。
private func calcFactorial(_ value: NSDecimalNumber) throws -> NSDecimalNumber {
    guard !value.doubleValue.isNaN else { throw CalcError.invalid }
    let rounded = value.rounding(accordingToBehavior: calcIntHandler)
    guard rounded.compare(value) == .orderedSame else { throw CalcError.invalid }
    guard value.compare(NSDecimalNumber.zero) != .orderedAscending else { throw CalcError.negativeFactorial }
    let limit = NSDecimalNumber(mantissa: 10000, exponent: 0, isNegative: false)
    guard value.compare(limit) != .orderedDescending else { throw CalcError.factorialTooLarge }
    return factorialDecimal(value.intValue)
}

private func factorialDecimal(_ n: Int) -> NSDecimalNumber {
    // 0! = 1! = 1。
    var limbs: [UInt32] = [1]
    if n >= 2 {
        for m in 2...n {
            var carry: UInt64 = 0
            for i in 0..<limbs.count {
                let prod = UInt64(limbs[i]) * UInt64(m) + carry
                limbs[i] = UInt32(prod % 1_000_000_000)
                carry = prod / 1_000_000_000
            }
            while carry > 0 {
                limbs.append(UInt32(carry % 1_000_000_000))
                carry /= 1_000_000_000
            }
        }
    }
    // 大整数拼成十进制字符串（高位节不补零，其余每节补 9 位）。
    var text = "\(limbs.last ?? 1)"
    if limbs.count >= 2 {
        for i in stride(from: limbs.count - 2, through: 0, by: -1) {
            text += String(format: "%09u", limbs[i])
        }
    }
    let digits = Array(text)
    // ≤38 位：Decimal 精确装得下。
    if digits.count <= 38 {
        return NSDecimalNumber(string: text)
    }
    // >38 位：取前 15 位，看第 16 位 HALF_UP 舍入。
    var keep = String(digits.prefix(15))
    var exponent = digits.count - 15
    if let sixteenth = digits[15].wholeNumberValue, sixteenth >= 5 {
        var chars = Array(keep)
        var i = chars.count - 1
        var carry = true
        while i >= 0 && carry {
            let d = chars[i].wholeNumberValue ?? 0
            if d == 9 {
                chars[i] = "0"
            } else {
                chars[i] = Character(String(d + 1))
                carry = false
            }
            i -= 1
        }
        if carry {
            // 999…9 进位成 1000…0：尾数变回 15 位 100…0，指数 +1。
            keep = "100000000000000"
            exponent += 1
        } else {
            keep = String(chars)
        }
    }
    let mantissa = UInt64(keep) ?? 0
    return NSDecimalNumber(mantissa: mantissa, exponent: Int16(exponent), isNegative: false)
}

/// 结果格式化（照搬暮光 aj2.g0）：保留 15 位有效数字，HALF_UP，去尾零。
/// 实现：先按 Double 只算数量级 e（不碰数值本身），再把值除以 10^(e-14)
/// 舍入到整数（NSDecimalNumberHandler scale 0、.plain = HALF_UP），
/// 最后乘回 10^(e-14)。全程 Decimal 运算，不用 Double 的 %.15g。
/// 0 显示为“0”（暮光显示空串，这里改成 0，见文件头注释）。
private func calcFormat15(_ value: NSDecimalNumber) -> String {
    if value.doubleValue.isNaN { return "表达式有误" }
    if value.compare(NSDecimalNumber.zero) == .orderedSame { return "0" }
    let isNegative = value.compare(NSDecimalNumber.zero) == .orderedAscending
    let absValue: NSDecimalNumber
    if isNegative {
        absValue = value.multiplying(
            by: NSDecimalNumber(mantissa: 1, exponent: 0, isNegative: true),
            withBehavior: calcBehavior
        )
    } else {
        absValue = value
    }
    let magnitude = absValue.doubleValue
    guard magnitude.isFinite && magnitude > 0 else { return "表达式有误" }
    let e = Int(floor(log10(magnitude)))
    // 数量级超出 Decimal 安全范围（<1e-110 或 >1e120）时不做移位舍入，
    // 直接去尾零显示（Decimal 本身只有 38 位有效数字，极端值不精确到 15 位）。
    guard e >= -110 && e <= 120 else {
        return (isNegative ? "-" : "") + calcStripTrailingZeros(absValue.stringValue)
    }
    let shift = NSDecimalNumber(mantissa: 1, exponent: Int16(e - 14), isNegative: false)
    let rounded = absValue
        .dividing(by: shift, withBehavior: calcBehavior)
        .rounding(accordingToBehavior: calcIntHandler)
        .multiplying(by: shift, withBehavior: calcBehavior)
    return (isNegative ? "-" : "") + calcStripTrailingZeros(rounded.stringValue)
}

/// 去尾零：“1.5000”→“1.5”，“2.0”→“2”；无小数点不动。
private func calcStripTrailingZeros(_ s: String) -> String {
    guard s.contains(".") else { return s }
    var out = s
    while out.hasSuffix("0") {
        out.removeLast()
    }
    if out.hasSuffix(".") {
        out.removeLast()
    }
    return out
}

/// 求值入口：分词失败或解析失败按错误种类返回；成功返回格式化后的结果串。
private func calcEvaluate(_ expression: String) -> Result<String, CalcError> {
    guard let tokens = calcTokenize(expression), !tokens.isEmpty else {
        return .failure(.invalid)
    }
    var parser = CalcParser(tokens: tokens)
    do {
        let value = try parser.parse()
        return .success(calcFormat15(value))
    } catch let error as CalcError {
        return .failure(error)
    } catch {
        return .failure(.invalid)
    }
}

// MARK: - 界面

/// 导航 agent 的 ToolsHub.swift 按这个名字引用，必须一字不差。
struct BasicCalculatorView: View {
    @State private var expression = ""
    @State private var resultText = ""
    @State private var lastValidResult: String? = nil
    @State private var justEvaluated = false

    /// 键盘布局（5 列 × 5 行）：数字 0–9、小数点、暮光运算符全集、
    /// =、清除（C）、退格（⌫）。减号用 U+2212 的 −，与暮光一致。
    private static let keyRows: [[String]] = [
        ["C", "(", ")", "⌫", "÷"],
        ["√", "π", "!", "%", "×"],
        ["7", "8", "9", "^", "−"],
        ["4", "5", "6", ".", "+"],
        ["1", "2", "3", "0", "="],
    ]

    /// 结果行颜色：有效结果青色，出错提示粉色。
    private var resultColor: Color {
        if !resultText.isEmpty && lastValidResult == nil {
            return PINK
        }
        return CYAN
    }

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            VStack(spacing: 16) {
                // 顶部：表达式行 + 结果行。
                VStack(alignment: .trailing, spacing: 8) {
                    Text(expression.isEmpty ? "0" : expression)
                        .font(.system(size: 30))
                        .foregroundColor(expression.isEmpty ? SUBTITLE : TEXT)
                        .lineLimit(1)
                        .minimumScaleFactor(0.3)
                        .truncationMode(.head)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text(resultText.isEmpty ? " " : resultText)
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundColor(resultColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(16)
                .background(CARD_BG)
                .cornerRadius(16)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(BORDER, lineWidth: 1)
                )

                Spacer()

                // 键盘。
                VStack(spacing: 10) {
                    ForEach(Self.keyRows, id: \.self) { row in
                        HStack(spacing: 10) {
                            ForEach(row, id: \.self) { label in
                                keyButton(label)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 16)
        }
        .navigationTitle("计算器")
    }

    /// 键盘按钮：数字 SURFACE 底 + 白字；运算符 CARD_BG 底 + 青字；
    /// C / ⌫ 琥珀字；= 青底 + 深字。字号 22，好按（高 60）。
    private func keyButton(_ label: String) -> some View {
        Button(action: { press(label) }) {
            Text(label)
                .font(.system(size: 22, weight: .medium))
                .foregroundColor(keyTextColor(label))
                .frame(maxWidth: .infinity)
                .frame(height: 60)
                .background(keyBackground(label))
                .cornerRadius(12)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(BORDER, lineWidth: 1)
                )
        }
    }

    private func keyTextColor(_ label: String) -> Color {
        switch label {
        case "=":
            return BG
        case "C", "⌫":
            return AMBER
        case "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ".":
            return TEXT
        default:
            return CYAN
        }
    }

    private func keyBackground(_ label: String) -> Color {
        switch label {
        case "=":
            return CYAN
        case "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ".":
            return SURFACE
        default:
            return CARD_BG
        }
    }

    private func press(_ label: String) {
        switch label {
        case "C":
            expression = ""
            resultText = ""
            lastValidResult = nil
            justEvaluated = false
        case "⌫":
            justEvaluated = false
            if !expression.isEmpty {
                expression.removeLast()
            }
            recompute()
        case "=":
            if let last = lastValidResult, !last.isEmpty {
                expression = last
                resultText = ""
                justEvaluated = true
            }
        default:
            append(label)
        }
    }

    /// 追加一个键：刚按过 = 时，数字 / 小数点 / ( / √ / π 开新算式，
    /// 运算符接在上次结果后面继续算。
    private func append(_ symbol: String) {
        if justEvaluated {
            if isFreshStart(symbol) {
                expression = symbol
            } else if let last = lastValidResult, !last.isEmpty {
                expression = last + symbol
            } else {
                expression = symbol
            }
            justEvaluated = false
        } else {
            expression += symbol
        }
        recompute()
    }

    private func isFreshStart(_ symbol: String) -> Bool {
        if symbol == "." || symbol == "(" || symbol == "√" || symbol == "π" {
            return true
        }
        if let first = symbol.first {
            return first.isNumber
        }
        return false
    }

    /// 实时求值：空表达式结果行留空；非法显示“表达式有误”，
    /// 阶乘两条专用提示原样显示，绝不闪退。
    private func recompute() {
        if expression.trimmingCharacters(in: .whitespaces).isEmpty {
            resultText = ""
            lastValidResult = nil
            return
        }
        switch calcEvaluate(expression) {
        case .success(let formatted):
            resultText = formatted
            lastValidResult = formatted
        case .failure(let error):
            switch error {
            case .negativeFactorial:
                resultText = "负整数没有阶乘"
            case .factorialTooLarge:
                resultText = "阶乘的参数太大了"
            case .invalid:
                resultText = "表达式有误"
            }
            lastValidResult = nil
        }
    }
}
