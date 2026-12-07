/// What `atoi(3)` makes of text: the number at the beginning of it (after white space and a sign), or zero.
func atoi(_ text: String) -> Int {
  var rest = text.utf8.drop { $0 == 32 || (9...13).contains($0) }
  var negative = false
  if let first = rest.first, first == UInt8(ascii: "+") || first == UInt8(ascii: "-") {
    negative = first == UInt8(ascii: "-")
    rest = rest.dropFirst()
  }
  var value = 0
  for c in rest {
    guard (48...57).contains(c) else { break }
    value = value &* 10 &+ Int(c - 48)
  }
  // as the C function: the result is an int
  return Int(Int32(truncatingIfNeeded: negative ? 0 &- value : value))
}
