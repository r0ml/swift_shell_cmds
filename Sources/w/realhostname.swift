// Copyright (c) 1999 Brian Somers <brian@Awfulhak.org>
// (BSD-2-Clause; ported from libutil's realhostname.c and trimdomain.c)

import Darwin

/// Trim the current domain name from fullhost, but only if the result is less than or equal to hostsize in length.
///
/// This function understands $DISPLAY type fullhosts.
func trimdomain(_ fullhost: String, _ hostsize: Int) -> String {
  var buffer = [UInt8](repeating: 0, count: 1024)
  var domain = ""
  if gethostname(&buffer, buffer.count - 1) == 0 {
    let end = buffer.firstIndex(of: 0) ?? buffer.count
    let name = String(decoding: buffer[..<end], as: UTF8.self)
    if let dot = name.firstIndex(of: ".") {
      domain = String(name[name.index(after: dot)...])
    }
  }
  if domain.isEmpty {
    return fullhost
  }

  let host = Array(fullhost.utf8)
  let dom = Array(domain.utf8)
  // the first dot, within the size allowed
  let end = min(host.count, hostsize + 1)
  guard let dot = host[..<end].firstIndex(of: UInt8(ascii: ".")) else {
    return fullhost
  }
  let after = Array(host[(dot + 1)...])
  guard after.count >= dom.count,
        String(decoding: after[..<dom.count], as: UTF8.self).lowercased() == domain.lowercased() else {
    return fullhost
  }
  let rest = Array(after[dom.count...])
  if rest.isEmpty {
    /* Found -- lose the domain. */
    return String(decoding: host[..<dot], as: UTF8.self)
  }
  if rest[0] == UInt8(ascii: ":") && isDISP(Array(rest.dropFirst())) && rest.count < end - dot {
    /* Found -- shuffle the DISPLAY back. */
    return String(decoding: host[..<dot] + rest, as: UTF8.self)
  }
  return fullhost
}

/// Is the given string NN or NN.NN where ``NN'' is an all-numeric string ?
func isDISP(_ disp: [UInt8]) -> Bool {
  let digits = disp.prefix { $0 >= 0x30 && $0 <= 0x39 }
  if digits.isEmpty { return false }
  let rest = disp[digits.count...]
  if rest.isEmpty { return true }  /* NN */
  if rest.first == UInt8(ascii: ".") {
    let more = rest.dropFirst()
    let d2 = more.prefix { $0 >= 0x30 && $0 <= 0x39 }
    return !d2.isEmpty && d2.count == more.count  /* NN.NN */
  }
  return false
}

/// The name of the host with the address, if the name found for it by the resolver leads back to the address (the
/// `HOSTNAME_FOUND` result of realhostname_sa); otherwise nil.
func realhostname(_ sa: UnsafePointer<sockaddr>, _ salen: socklen_t, _ hsize: Int) -> String? {
  let addr = sa
  var addrlen = salen
  var mapped = sockaddr_in()

  /* IPv4 mapped IPv6 addr consideraton, specified in rfc2373. */
  if sa.pointee.sa_family == sa_family_t(AF_INET6) && Int(salen) == MemoryLayout<sockaddr_in6>.size {
    let sin6 = UnsafeRawPointer(sa).assumingMemoryBound(to: sockaddr_in6.self)
    var a6 = sin6.pointee.sin6_addr
    let isMapped = withUnsafeBytes(of: &a6) { b in
      b[0..<10].allSatisfy { $0 == 0 } && b[10] == 0xff && b[11] == 0xff
    }
    if isMapped {
      mapped.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
      mapped.sin_family = sa_family_t(AF_INET)
      mapped.sin_port = sin6.pointee.sin6_port
      withUnsafeBytes(of: &a6) { b in
        withUnsafeMutableBytes(of: &mapped.sin_addr) { $0.copyMemory(from: UnsafeRawBufferPointer(rebasing: b[12..<16])) }
      }
      addrlen = socklen_t(mapped.sin_len)
      return withUnsafePointer(to: &mapped) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { realhostnameResolve($0, addrlen, hsize) }
      }
    }
  }
  return realhostnameResolve(addr, addrlen, hsize)
}

private func realhostnameResolve(_ addr: UnsafePointer<sockaddr>, _ addrlen: socklen_t, _ hsize: Int) -> String? {
  var buf = [UInt8](repeating: 0, count: Int(NI_MAXHOST))
  if getnameinfo(addr, addrlen, &buf, socklen_t(buf.count), nil, 0, NI_NAMEREQD) != 0 {
    return nil
  }
  
  let end = buf.firstIndex(of: 0) ?? buf.count
  let name = String(decoding: buf[..<end], as: UTF8.self)

  var hints = addrinfo()
  hints.ai_family = Int32(addr.pointee.sa_family)
  hints.ai_flags = AI_CANONNAME | AI_PASSIVE
  hints.ai_socktype = SOCK_STREAM
  var res: UnsafeMutablePointer<addrinfo>? = nil
  if getaddrinfo(name, nil, &hints, &res) != 0 {
    return nil
  }
  defer { freeaddrinfo(res) }

  var entry = res
  while let current = entry {
    if let sa = current.pointee.ai_addr, sa.pointee.sa_len == UInt8(truncatingIfNeeded: addrlen), sa.pointee.sa_family == addr.pointee.sa_family {
      // the port is not part of the comparison
      var copy = [UInt8](repeating: 0, count: Int(sa.pointee.sa_len))
      var other = [UInt8](repeating: 0, count: Int(sa.pointee.sa_len))
      memcpy(&copy, sa, copy.count)
      memcpy(&other, addr, other.count)
      copy[2] = other[2]; copy[3] = other[3]   // sin_port / sin6_port
      if sa.pointee.sa_family == sa_family_t(AF_INET6) {
        // sin6_scope_id may not have been filled in by DNS
        if copy[24..<28].allSatisfy({ $0 == 0 }) { copy.replaceSubrange(24..<28, with: other[24..<28]) }
      }
      if copy == other {
        // (found, but the name is not there or is too long: the address, as numbers, is what is given)
        guard let canon = current.pointee.ai_canonname else { return numericHost(addr, addrlen, hsize) }
        let trimmed = trimdomain(String(cString: canon), hsize)
        if trimmed.utf8.count > hsize && addr.pointee.sa_family == sa_family_t(AF_INET) {
          return numericHost(addr, addrlen, hsize)
        }
        return String(trimmed.utf8.prefix(hsize))
      }
    }
    entry = current.pointee.ai_next
  }
  return nil
}

/// The address as text of numbers.
private func numericHost(_ addr: UnsafePointer<sockaddr>, _ addrlen: socklen_t, _ hsize: Int) -> String? {
  var buf = [UInt8](repeating: 0, count: Int(NI_MAXHOST))
  if getnameinfo(addr, addrlen, &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0 {
    return String(decoding: buf[..<hsize], as: UTF8.self)
  }
  return nil
}
