import CMigration

// The character handling of the C library, for the locales that are UTF-8 (and for the others, which are taken to
// have only ASCII characters).  Its tables are those of Unicode 15.0.

/// Whether the locale this is run in (the first of `LC_ALL`, `LC_CTYPE` and `LANG` that is set) is one that the system
/// has, with the characters of UTF-8 (`en_US.UTF-8`, and `en_US` which is the same).
let isUTF8Locale: Bool = {
  guard let name = ["LC_ALL", "LC_CTYPE", "LANG"].lazy.compactMap({ Environment[$0] }).first(where: { !$0.isEmpty }),
        !name.contains("/"),
        let table = try? FilePath("/usr/share/locale/" + name + "/LC_CTYPE").realpath() else {
    return false
  }
  return table.string.hasSuffix("UTF-8/LC_CTYPE")
}()

/// MB_CUR_MAX: the longest multibyte character in the current locale
var maxCharacterLength: Int { isUTF8Locale ? 4 : 1 }

/// Whether `iswprint` says a character (or `isprint` a byte) is printable.
func isPrintableCharacter(_ wc: UInt32) -> Bool {
  isUTF8Locale ? isUnicodePrintable(wc) : (0x20...0x7e).contains(wc)
}

/// The bytes of a multibyte character that has been started and is waited on for the rest (`mbstate_t`).
struct MultibyteState {
  var pending: [UInt8] = []
}

/// What the C library's `mbrtowc` makes of the bytes, in a UTF-8 locale: the length of the character (of the bytes
/// given, which may follow bytes that started it), 0 for a NUL, -1 for bytes that are not a character, and -2 for the
/// start of one that is not complete.
func decodeUTF8(_ bytes: [UInt8], _ state: inout MultibyteState) -> (length: Int, scalar: UInt32) {
  let all = state.pending + bytes
  guard let lead = all.first else { return (-2, 0) }
  let want: Int
  var minimum: UInt32
  var value: UInt32
  switch lead {
  case 0..<0x80:
    state.pending = []
    return (lead == 0 ? 0 : 1, UInt32(lead))
  case 0xc2...0xdf: want = 2; minimum = 0x80; value = UInt32(lead & 0x1f)
  case 0xe0...0xef: want = 3; minimum = 0x800; value = UInt32(lead & 0x0f)
  case 0xf0...0xf4: want = 4; minimum = 0x10000; value = UInt32(lead & 0x07)
  default:
    state.pending = []
    return (-1, 0)
  }
  for (i, b) in all.dropFirst().prefix(want - 1).enumerated() {
    // (the second byte of some leads is narrower, so that what is too long or not a scalar is seen at once)
    var low: UInt8 = 0x80, high: UInt8 = 0xbf
    if i == 0 {
      switch lead {
      case 0xe0: low = 0xa0
      case 0xed: high = 0x9f
      case 0xf0: low = 0x90
      case 0xf4: high = 0x8f
      default: break
      }
    }
    guard (low...high).contains(b) else {
      state.pending = []
      return (-1, 0)
    }
    value = value << 6 | UInt32(b & 0x3f)
  }
  if all.count < want {
    state.pending = all
    return (-2, 0)
  }
  let held = state.pending.count
  state.pending = []
  if value < minimum || (0xd800...0xdfff).contains(value) || value > 0x10ffff {
    return (-1, 0)
  }
  return (want - held, value)
}

/// The newest version of Unicode that the C library knows of.
private let knownVersion = (major: 15, minor: 0)

/// Whether the C library's `iswprint` says so, in a UTF-8 locale.
private func isUnicodePrintable(_ wc: UInt32) -> Bool {
  guard let s = Unicode.Scalar(wc), let age = s.properties.age,
        (age.major, age.minor) <= (knownVersion.major, knownVersion.minor) else { return false }
  switch s.properties.generalCategory {
  case .control, .surrogate, .unassigned, .format:
    return false
  default:
    return true
  }
}

/// What the C library's `wcwidth` takes as wide: the ranges of East Asian wide and fullwidth characters.
private let wideRanges: [ClosedRange<UInt32>] = [
  0x1100...0x115f, 0x231a...0x231b, 0x2329...0x232a, 0x23e9...0x23ec, 0x23f0...0x23f0, 0x23f3...0x23f3,
  0x25fd...0x25fe, 0x2614...0x2615, 0x2648...0x2653, 0x267f...0x267f, 0x2693...0x2693, 0x26a1...0x26a1,
  0x26aa...0x26ab, 0x26bd...0x26be, 0x26c4...0x26c5, 0x26ce...0x26ce, 0x26d4...0x26d4, 0x26ea...0x26ea,
  0x26f2...0x26f3, 0x26f5...0x26f5, 0x26fa...0x26fa, 0x26fd...0x26fd, 0x2705...0x2705, 0x270a...0x270b,
  0x2728...0x2728, 0x274c...0x274c, 0x274e...0x274e, 0x2753...0x2755, 0x2757...0x2757, 0x2795...0x2797,
  0x27b0...0x27b0, 0x27bf...0x27bf, 0x2b1b...0x2b1c, 0x2b50...0x2b50, 0x2b55...0x2b55, 0x2e80...0x2e99,
  0x2e9b...0x2ef3, 0x2f00...0x2fd5, 0x2ff0...0x2ffb, 0x3000...0x3029, 0x302e...0x303e, 0x3041...0x3096,
  0x309b...0x30ff, 0x3105...0x312f, 0x3131...0x318e, 0x3190...0x31e3, 0x31f0...0x321e, 0x3220...0x3247,
  0x3250...0x4dbf, 0x4e00...0xa48c, 0xa490...0xa4c6, 0xa960...0xa97c, 0xac00...0xd7a3, 0xf900...0xfa6d,
  0xfa70...0xfad9, 0xfe10...0xfe19, 0xfe30...0xfe52, 0xfe54...0xfe66, 0xfe68...0xfe6b, 0xff01...0xff60,
  0xffe0...0xffe6, 0x16fe0...0x16fe3, 0x16ff0...0x16ff1, 0x17000...0x187f7, 0x18800...0x18cd5,
  0x18d00...0x18d08, 0x1aff0...0x1aff3, 0x1aff5...0x1affb, 0x1affd...0x1affe, 0x1b000...0x1b122,
  0x1b132...0x1b132, 0x1b150...0x1b152, 0x1b155...0x1b155, 0x1b164...0x1b167, 0x1b170...0x1b2fb,
  0x1f004...0x1f004, 0x1f0cf...0x1f0cf, 0x1f18e...0x1f18e, 0x1f191...0x1f19a, 0x1f200...0x1f202,
  0x1f210...0x1f23b, 0x1f240...0x1f248, 0x1f250...0x1f251, 0x1f260...0x1f265, 0x1f300...0x1f320,
  0x1f32d...0x1f335, 0x1f337...0x1f37c, 0x1f37e...0x1f393, 0x1f3a0...0x1f3ca, 0x1f3cf...0x1f3d3,
  0x1f3e0...0x1f3f0, 0x1f3f4...0x1f3f4, 0x1f3f8...0x1f43e, 0x1f440...0x1f440, 0x1f442...0x1f4fc,
  0x1f4ff...0x1f53d, 0x1f54b...0x1f54e, 0x1f550...0x1f567, 0x1f57a...0x1f57a, 0x1f595...0x1f596,
  0x1f5a4...0x1f5a4, 0x1f5fb...0x1f64f, 0x1f680...0x1f6c5, 0x1f6cc...0x1f6cc, 0x1f6d0...0x1f6d2,
  0x1f6d5...0x1f6d7, 0x1f6dc...0x1f6df, 0x1f6eb...0x1f6ec, 0x1f6f4...0x1f6fc, 0x1f7e0...0x1f7eb,
  0x1f7f0...0x1f7f0, 0x1f90c...0x1f93a, 0x1f93c...0x1f945, 0x1f947...0x1f9ff, 0x1fa70...0x1fa7c,
  0x1fa80...0x1fa88, 0x1fa90...0x1fabd, 0x1fabf...0x1fac5, 0x1face...0x1fadb, 0x1fae0...0x1fae8,
  0x1faf0...0x1faf8, 0x20000...0x2a6df, 0x2a700...0x2b739, 0x2b740...0x2b81d, 0x2b820...0x2cea1,
  0x2ceb0...0x2ebe0, 0x2f800...0x2fa1d, 0x30000...0x3134a, 0x31350...0x323af,
]

/// What the C library's `wcwidth` takes as taking no room, besides the marks: some of the format characters, the
/// Hangul jamo that continue a syllable, and the line and paragraph separators.
private let zeroWidthRanges: [ClosedRange<UInt32>] = [
  0x600...0x605, 0x61c...0x61c, 0x6dd...0x6dd, 0x70f...0x70f, 0x890...0x891, 0x8e2...0x8e2, 0x1160...0x11ff,
  0x180e...0x180e, 0x200b...0x200f, 0x2028...0x202e, 0x2060...0x2064, 0x2066...0x206f, 0xfff9...0xfffb,
  0x110bd...0x110bd, 0x110cd...0x110cd, 0x13430...0x1343f, 0x1bca0...0x1bca3, 0x1d173...0x1d17a, 0xe0001...0xe0001,
  0xe0020...0xe007f,
]

/// The number of columns the C library's `wcwidth` says a character takes, in a UTF-8 locale; -1 if it can't be
/// printed.
func columnWidth(_ wc: UInt32) -> Int {
  if wc == 0 || zeroWidthRanges.contains(where: { $0.contains(wc) }) { return 0 }
  guard isUnicodePrintable(wc), let s = Unicode.Scalar(wc) else { return -1 }
  if wideRanges.contains(where: { $0.contains(wc) }) { return 2 }
  switch s.properties.generalCategory {
  case .nonspacingMark, .enclosingMark, .spacingMark: return 0
  default: return 1
  }
}
