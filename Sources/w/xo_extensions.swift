// Copyright (c) 1868 Charles Babbage
// Modernized by Robert "r0ml" Lefkowitz <code@liberally.net> in 2026
//
// Swift versions of the variadic functions of libxo, which Swift can't call, after the ones that df has.

import Darwin
import libxo

/// An argument of a libxo format, with the C type it is to be passed as.
enum XOArg {
  case int(Int32)
  case long(Int)
  case ulong(UInt)
  case double(Double)
  case string(String)
  case wide([wchar_t])
}

/// Runs `body` with the arguments as a C va_list: strings are given as pointers that last for as long as it takes.
func withXOArguments<R>(_ args: [XOArg], _ body: (CVaListPointer) -> R) -> R {
  var pointers = [UnsafeMutableRawPointer]()
  defer { for p in pointers { free(p) } }
  let converted: [CVarArg] = args.map { arg in
    switch arg {
    case .int(let v): return v
    case .long(let v): return v
    case .ulong(let v): return v
    case .double(let v): return v
    case .string(let s):
      let p = strdup(s)!
      pointers.append(UnsafeMutableRawPointer(p))
      return UnsafePointer<CChar>(p)
    case .wide(let w):
      let p = UnsafeMutablePointer<wchar_t>.allocate(capacity: w.count + 1)
      for (i, c) in w.enumerated() { p[i] = c }
      p[w.count] = 0
      let raw = UnsafeMutableRawPointer(p)
      pointers.append(raw)
      return UnsafePointer<wchar_t>(p)
    }
  }
  return withVaList(converted, body)
}

@discardableResult
func xo_emit(_ fmt: String, _ args: XOArg...) -> Int {
  withXOArguments(args) { Int(xo_emit_hv(nil, fmt, $0)) }
}

@discardableResult
func xo_attr(_ name: String, _ fmt: String, _ args: XOArg...) -> Int {
  withXOArguments(args) { Int(xo_attr_hv(nil, name, fmt, $0)) }
}

func xo_error(_ fmt: String, _ args: XOArg...) {
  withXOArguments(args) { xo_error_hv(nil, fmt, $0) }
}

func xo_warnx(_ fmt: String, _ args: XOArg...) {
  withXOArguments(args) { xo_warn_hcv(nil, -1, 0, fmt, $0) }
}

/// A warning with the description of the error that was just seen.
func xo_warn(_ fmt: String, _ args: XOArg...) {
  let code = errno
  withXOArguments(args) { xo_warn_hcv(nil, code, 0, fmt, $0) }
}

func xo_errx(_ eval: Int32, _ fmt: String, _ args: XOArg...) -> Never {
  withXOArguments(args) { xo_warn_hcv(nil, -1, 0, fmt, $0) }
  xo_finish()
  exit(eval)
}

func xo_err(_ eval: Int32, _ fmt: String, _ args: XOArg...) -> Never {
  let code = errno
  withXOArguments(args) { xo_warn_hcv(nil, code, 0, fmt, $0) }
  xo_finish()
  exit(eval)
}
