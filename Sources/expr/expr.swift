/*
 * Written by Pace Willisson (pace@blitz.com)
 * and placed in the public domain.
 *
 * Largely rewritten by J.T. Conklin (jtc@wimsey.com)
 *
 * The Swift version is a port of expr.y: the grammar is parsed by a shift-reduce parser that reduces at the same
 * points a yacc parser does (an operator is applied as soon as the next token cannot bind tighter), so that what is
 * reported first is the same.
 */

import CMigration

import Darwin

/// POSIX specifies a specific error code for syntax errors.  We exit with this code for all errors.
let ERR_EXIT = 2

/// A value: an integer, a string that is made of the digits of one, or any other string.
final class Val {
  enum Kind { case integer, numericString, string }

  var kind: Kind
  /// The text, as the bytes it is made of.
  var s: [UInt8]
  var i: Int

  init(integer: Int) {
    kind = .integer
    i = integer
    s = []
  }

  init(bytes text: [UInt8]) {
    s = text
    i = 0
    kind = Val.isInteger(text) ? .numericString : .string
  }

  convenience init(string text: String) {
    self.init(bytes: Array(text.utf8))
  }

  var text: String { String(decoding: s, as: UTF8.self) }

  /// Whether the text is an optional minus sign and at least one digit, and nothing else.
  static func isInteger(_ text: [UInt8]) -> Bool {
    var bytes = text[...]
    if bytes.first == UInt8(ascii: "-") { bytes = bytes.dropFirst() }
    if bytes.isEmpty { return false }
    return bytes.allSatisfy { $0 >= 0x30 && $0 <= 0x39 }
  }

  /// A string of digits becomes the integer it is, unless it is too large for one, in which case it stays as it is.
  @discardableResult
  func toInteger() -> Bool {
    if kind == .numericString {
      errno = 0
      let value = (s + [0]).withUnsafeBufferPointer { b in
        b.baseAddress!.withMemoryRebound(to: CChar.self, capacity: b.count) { strtoimax($0, nil, 10) }
      }
      if errno != ERANGE {
        i = Int(value)
        kind = .integer
      }
    }
    return kind == .integer
  }

  func assertToInteger() {
    if kind == .string {
      errx(ERR_EXIT, "not a decimal number: '\(text)'")
    }
    if !toInteger() {
      errx(ERR_EXIT, "operand too large: '\(text)'")
    }
  }

  func toString() {
    if kind == .string || kind == .numericString { return }
    s = Array(String(i).utf8)
    kind = .string
  }

  func isZeroOrNull() -> Bool {
    if kind == .integer { return i == 0 }
    return s.first == nil || s.first == 0 || (toInteger() && i == 0)
  }
}

/// A C string's bytes: up to the first NUL.
func cstring(_ b: [UInt8]) -> [UInt8] {
  if let nul = b.firstIndex(of: 0) { return Array(b[..<nul]) }
  return b
}

/// What the arguments are, to the grammar.
enum Token {
  case operand(Val)
  case op(UInt8)       // | & = > < + - * / % : ( )
  case ge, le, ne
  case end
}

@main final class Expr : ShellCommand {
  struct CommandOptions {
    var args = [String]()
  }

  var options : CommandOptions!

  let usage = "usage: expr expression"

  func parseOptions() throws(CmdErr) -> CommandOptions {
    var args = Array(CommandLine.arguments.dropFirst())
    if args.first == "--" { args.removeFirst() }
    return CommandOptions(args: args)
  }

  // MARK: the grammar

  /// The precedence of an operator (all are left associative).
  enum Operator: Equatable {
    case or, and, eq, gt, lt, ge, le, ne, plus, minus, times, div, rem, colon

    var precedence: Int {
      switch self {
      case .or: return 1
      case .and: return 2
      case .eq, .gt, .lt, .ge, .le, .ne: return 3
      case .plus, .minus: return 4
      case .times, .div, .rem: return 5
      case .colon: return 6
      }
    }
  }

  /// What is on the operator stack: an operator, or a parenthesis that has been opened.
  enum Pending {
    case binary(Operator)
    case open
  }

  var argv = [String]()
  var position = 0
  var values = [Val]()
  var pending = [Pending]()

  func nextToken() -> Token {
    if position >= argv.count { return .end }
    let p = argv[position]
    position += 1
    let bytes = Array(p.utf8)
    if bytes.count == 1 {
      if "|&=<>+-*/%:()".utf8.contains(bytes[0]) {
        return .op(bytes[0])
      }
    } else if bytes.count == 2 && bytes[1] == UInt8(ascii: "=") {
      switch bytes[0] {
      case UInt8(ascii: ">"): return .ge
      case UInt8(ascii: "<"): return .le
      case UInt8(ascii: "!"): return .ne
      default: break
      }
    }
    return .operand(Val(string: p))
  }

  func binaryOperator(_ token: Token) -> Operator? {
    switch token {
    case .ge: return .ge
    case .le: return .le
    case .ne: return .ne
    case .op(let c):
      switch c {
      case UInt8(ascii: "|"): return .or
      case UInt8(ascii: "&"): return .and
      case UInt8(ascii: "="): return .eq
      case UInt8(ascii: ">"): return .gt
      case UInt8(ascii: "<"): return .lt
      case UInt8(ascii: "+"): return .plus
      case UInt8(ascii: "-"): return .minus
      case UInt8(ascii: "*"): return .times
      case UInt8(ascii: "/"): return .div
      case UInt8(ascii: "%"): return .rem
      case UInt8(ascii: ":"): return .colon
      default: return nil
      }
    default: return nil
    }
  }

  func syntaxError() -> Never {
    errx(ERR_EXIT, "syntax error")
  }

  /// Applies the operator on top of the stack to the two values on top of the other.
  func reduce() {
    guard case .binary(let op)? = pending.popLast() else { syntaxError() }
    let b = values.removeLast()
    let a = values.removeLast()
    values.append(apply(op, a, b))
  }

  /// Applies every operator down to the nearest open parenthesis (or all of them).
  func reduceToParenthesis() {
    while case .binary? = pending.last {
      reduce()
    }
  }

  /// Parses and evaluates.  Operators are applied as soon as the next token cannot bind tighter than they do; when the
  /// next token cannot follow, they are applied before it is complained about (as a yacc parser does with a default
  /// reduction).
  func evaluate() -> Val {
    var expectOperand = true
    while true {
      let token = nextToken()
      if expectOperand {
        switch token {
        case .operand(let v):
          values.append(v)
          expectOperand = false
        case .op(let c) where c == UInt8(ascii: "("):
          pending.append(.open)
        default:
          syntaxError()
        }
        continue
      }
      if let op = binaryOperator(token) {
        // equal precedence is applied first too: they associate to the left
        while case .binary(let top)? = pending.last, top.precedence >= op.precedence {
          reduce()
        }
        pending.append(.binary(op))
        expectOperand = true
        continue
      }
      switch token {
      case .op(let c) where c == UInt8(ascii: ")"):
        reduceToParenthesis()
        guard case .open? = pending.last else { syntaxError() }
        pending.removeLast()
      case .end:
        reduceToParenthesis()
        if !pending.isEmpty { syntaxError() }
        return values[0]
      default:
        // something that cannot follow a value
        reduceToParenthesis()
        syntaxError()
      }
    }
  }

  // MARK: the operations

  func apply(_ op: Operator, _ a: Val, _ b: Val) -> Val {
    switch op {
    case .or: return opOr(a, b)
    case .and: return opAnd(a, b)
    case .eq: return Val(integer: compare(a, b) == 0 ? 1 : 0)
    case .gt: return Val(integer: compare(a, b) > 0 ? 1 : 0)
    case .lt: return Val(integer: compare(a, b) < 0 ? 1 : 0)
    case .ge: return Val(integer: compare(a, b) >= 0 ? 1 : 0)
    case .le: return Val(integer: compare(a, b) <= 0 ? 1 : 0)
    case .ne: return Val(integer: compare(a, b) != 0 ? 1 : 0)
    case .plus: return opPlus(a, b)
    case .minus: return opMinus(a, b)
    case .times: return opTimes(a, b)
    case .div: return opDiv(a, b)
    case .rem: return opRem(a, b)
    case .colon: return opColon(a, b)
    }
  }

  func opOr(_ a: Val, _ b: Val) -> Val {
    if !a.isZeroOrNull() {
      return a
    }
    if !b.isZeroOrNull() {
      return b
    }
    return Val(integer: 0)
  }

  func opAnd(_ a: Val, _ b: Val) -> Val {
    if a.isZeroOrNull() || b.isZeroOrNull() {
      return Val(integer: 0)
    }
    return a
  }

  func compare(_ a: Val, _ b: Val) -> Int {
    if a.kind == .string || b.kind == .string {
      a.toString()
      b.toString()
      return Int((a.s + [0]).withUnsafeBufferPointer { x in
        (b.s + [0]).withUnsafeBufferPointer { y in
          x.baseAddress!.withMemoryRebound(to: CChar.self, capacity: x.count) { xp in
            y.baseAddress!.withMemoryRebound(to: CChar.self, capacity: y.count) { strcoll(xp, $0) }
          }
        }
      })
    }
    a.assertToInteger()
    b.assertToInteger()
    if a.i > b.i { return 1 }
    if a.i < b.i { return -1 }
    return 0
  }

  func opPlus(_ a: Val, _ b: Val) -> Val {
    a.assertToInteger()
    b.assertToInteger()
    let (r, overflow) = a.i.addingReportingOverflow(b.i)
    // the sum of two positive numbers must be positive, the sum of two negative numbers must be negative
    if overflow { errx(ERR_EXIT, "overflow") }
    return Val(integer: r)
  }

  func opMinus(_ a: Val, _ b: Val) -> Val {
    a.assertToInteger()
    b.assertToInteger()
    let (r, overflow) = a.i.subtractingReportingOverflow(b.i)
    if overflow { errx(ERR_EXIT, "overflow") }
    return Val(integer: r)
  }

  func opTimes(_ a: Val, _ b: Val) -> Val {
    a.assertToInteger()
    b.assertToInteger()
    let (r, overflow) = a.i.multipliedReportingOverflow(by: b.i)
    if overflow { errx(ERR_EXIT, "overflow") }
    return Val(integer: r)
  }

  func assertDiv(_ a: Int, _ b: Int) {
    if b == 0 {
      errx(ERR_EXIT, "division by zero")
    }
    /* only INTMAX_MIN / -1 causes overflow */
    if a == Int.min && b == -1 {
      errx(ERR_EXIT, "overflow")
    }
  }

  func opDiv(_ a: Val, _ b: Val) -> Val {
    a.assertToInteger()
    b.assertToInteger()
    /* assert based on operands only, not on result */
    assertDiv(a.i, b.i)
    return Val(integer: a.i / b.i)
  }

  func opRem(_ a: Val, _ b: Val) -> Val {
    a.assertToInteger()
    b.assertToInteger()
    /* pass a=1 to only check for div by zero */
    assertDiv(1, b.i)
    return Val(integer: b.i == -1 ? 0 : a.i % b.i)
  }

  /// The match of a pattern at the start of a string: what is matched by the first group, or else how much was matched.
  func opColon(_ a: Val, _ b: Val) -> Val {
    /* coerce both arguments to strings */
    a.toString()
    b.toString()

    /* compile regular expression */
    var rp = regex_t()
    let pattern = cstring(b.s) + [0]
    let eval = pattern.withUnsafeBufferPointer { p in
      p.baseAddress!.withMemoryRebound(to: CChar.self, capacity: p.count) { regcomp(&rp, $0, 0) }
    }
    if eval != 0 {
      var errbuf = [CChar](repeating: 0, count: 256)
      regerror(eval, &rp, &errbuf, errbuf.count)
      errx(ERR_EXIT, String(cString: errbuf))
    }
    defer { regfree(&rp) }

    /* compare string against pattern */
    /* remember that patterns are anchored to the beginning of the line */
    var rm = [regmatch_t](repeating: regmatch_t(), count: 2)
    let subject = cstring(a.s) + [0]
    let matched = subject.withUnsafeBufferPointer { p in
      p.baseAddress!.withMemoryRebound(to: CChar.self, capacity: p.count) { regexec(&rp, $0, 2, &rm, 0) }
    } == 0 && rm[0].rm_so == 0
    if matched {
      if rm[1].rm_so >= 0 {
        let v = Val(bytes: Array(subject[Int(rm[1].rm_so)..<Int(rm[1].rm_eo)]))
        v.kind = .string  /* 8319378 */
        return v
      }
      return Val(integer: Int(rm[0].rm_eo))
    }
    if rp.re_nsub == 0 {
      return Val(integer: 0)
    }
    return Val(string: "")
  }

  // MARK: the command

  func runCommand() throws(CmdErr) {
    setlocale(LC_ALL, "")
    argv = options.args

    let result = evaluate()

    if result.toInteger() {
      fputs("\(result.i)\n", stdout)
    } else {
      let line = cstring(result.s) + [10]
      line.withUnsafeBufferPointer { _ = fwrite($0.baseAddress, 1, $0.count, stdout) }
    }

    let zero = result.isZeroOrNull()
    if ferror(stdout) != 0 || fflush(stdout) != 0 {
      err(1, "stdout")
    }
    if zero {
      throw CmdErr(1)
    }
  }
}
