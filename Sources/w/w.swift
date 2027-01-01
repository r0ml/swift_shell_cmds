/*-
 * SPDX-License-Identifier: BSD-3-Clause
 *
 * Copyright (c) 1980, 1991, 1993, 1994
 *	The Regents of the University of California.  All rights reserved.
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions
 * are met:
 * 1. Redistributions of source code must retain the above copyright
 *    notice, this list of conditions and the following disclaimer.
 * 2. Redistributions in binary form must reproduce the above copyright
 *    notice, this list of conditions and the following disclaimer in the
 *    documentation and/or other materials provided with the distribution.
 * 3. Neither the name of the University nor the names of its contributors
 *    may be used to endorse or promote products derived from this software
 *    without specific prior written permission.
 *
 * THIS SOFTWARE IS PROVIDED BY THE REGENTS AND CONTRIBUTORS ``AS IS'' AND
 * ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
 * IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
 * ARE DISCLAIMED.  IN NO EVENT SHALL THE REGENTS OR CONTRIBUTORS BE LIABLE
 * FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
 * DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
 * OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
 * HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT
 * LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY
 * OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF
 * SUCH DAMAGE.
 */

// w - display who is logged in and what they are doing; uptime - the first line of w.
// A port of w.c; the output is written through libxo, so --libxo=json, xml, and so on are as the original has them.

import CMigration

import Darwin
import libxo

let W_XO_VERSION = "1"

let W_DISPUSERSIZE = 10
let W_DISPLINESIZE = 8
let W_MAXHOSTSIZE = 40

let HEADER_USER = "USER"
let HEADER_TTY = "TTY"
let HEADER_FROM = "FROM"
let HEADER_LOGIN_IDLE = "LOGIN@  IDLE "
let HEADER_WHAT = "WHAT\n"

/// The device number that means there is no terminal.
let NODEV = dev_t(truncatingIfNeeded: -1)

/// One of these per active utmp entry.
final class Entry {
  var utmp: utmpx
  var tdev: dev_t = 0                // dev_t of terminal
  var idle: time_t = 0               // idle time of terminal in seconds
  var kp: kinfo_proc? = nil          // `most interesting' proc
  var args = ""                      // arg list of interesting process
  var from = ""                      // "from": name or addr
  var saveFrom: String? = nil        // original "from": name or addr

  init(_ u: utmpx) { utmp = u }
}

@main final class W : ShellCommand {
  struct CommandOptions {
    var wcmd = true
    var header = true       // true unless -h flag: don't print heading
    var nflag = 0           // -n flag: don't convert addrs
    var sortidle = false    // sort by idle time
    var users = [String]()  // login names of the users selected
  }

  var options : CommandOptions!

  var usage : String { options?.wcmd ?? true ? "usage: w [-dhin] [user ...]" : "usage: uptime" }

  /// Use AM/PM time: on this system the 24 hour clock is always used.
  let use_ampm = false
  /// Use comma as floats separator: and here it never is.
  let use_comma = false

  func usageExit(_ wcmd: Bool) -> Never {
    xo_error(wcmd ? "usage: w [-dhin] [user ...]\n" : "usage: uptime\n")
    xo_finish()
    exit(1)
  }

  func parseOptions() throws(CmdErr) -> CommandOptions {
    var opts = CommandOptions()

    // libxo takes its own options out of the arguments first
    let argv = CommandLine.unsafeArgv
    let argc = xo_parse_args(CommandLine.argc, argv)
    if argc < 0 {
      throw CmdErr(1, "")
    }
    let arguments = (0..<Int(argc)).map { String(cString: argv[$0]!) }

    if xoStyle == Int32(XO_STYLE_TEXT) {
      setlocale(LC_ALL, "")
    }

    /* Are we w(1) or uptime(1)? */
    let program = arguments[0].split(separator: "/").last.map(String.init) ?? arguments[0]
    let optstring: String
    if program == "uptime" {
      opts.wcmd = false
      optstring = ""
    } else {
      optstring = "dhiflM:N:nsuw"
    }

    let go = BSDGetopt(optstring, args: arguments.dropFirst())
    while true {
      let next: (Character, String)?
      do {
        next = try go.getopt()
      } catch {
        // (the message of a bad option is the library's, which is then followed by the usage)
        fputs("\(programName): \(error.message)\n", stderr)
        usageExit(opts.wcmd)
      }
      guard let (ch, _) = next else { break }
      switch ch {
      case "h":
        opts.header = false
      case "i":
        opts.sortidle = true
      case "n":
        opts.nflag += 1
      case "d", "f", "l", "s", "u", "w", "M", "N":
        xo_warnx("-%c no longer supported", .int(Int32(ch.asciiValue ?? 0)))
        usageExit(opts.wcmd)
      default:
        usageExit(opts.wcmd)
      }
    }
    opts.users = go.remaining
    return opts
  }

  // MARK: the table of processes

  /// The processes: from the kernel.
  func w_getprocs() -> [kinfo_proc]? {
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
    var bufSize = 0
    if sysctl(&mib, 4, nil, &bufSize, nil, 0) < 0 {
      return nil
    }
    let origSize = bufSize
    var buffer = [UInt8](repeating: 0, count: bufSize)
    var retry = 0
    while true {
      bufSize = origSize
      let rc = buffer.withUnsafeMutableBytes { sysctl(&mib, 4, $0.baseAddress, &bufSize, nil, 0) }
      if rc < 0 {
        if retry < 1000 {
          retry += 1
          sleep(1)
          continue
        }
        return nil
      }
      break
    }
    let count = bufSize / MemoryLayout<kinfo_proc>.size
    return buffer.withUnsafeBytes { raw in
      (0..<count).map { raw.loadUnaligned(fromByteOffset: $0 * MemoryLayout<kinfo_proc>.size, as: kinfo_proc.self) }
    }
  }

  /// The command and arguments of a process, from the kernel, with blanks between them.
  func w_getargv(_ kp: kinfo_proc) -> String {
    func command() -> String {
      var comm = kp.kp_proc.p_comm
      return withUnsafeBytes(of: &comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, kp.kp_proc.p_pid]
    var size = 4096
    var procargs = [UInt8](repeating: 0, count: size)

    while true {
      let rc = procargs.withUnsafeMutableBytes { sysctl(&mib, 3, $0.baseAddress, &size, nil, 0) }
      if rc == 0 { break }
      if errno != ENOMEM {
        return command()
      }
      size = procargs.count * 2
      procargs = [UInt8](repeating: 0, count: size)
    }

    /* get argc */
    if size < MemoryLayout<Int32>.size {
      return command()
    }
    let argc = procargs.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }

    /* skip binary path and padding */
    var cp = MemoryLayout<Int32>.size
    while cp < size && procargs[cp] != 0 {
      cp += 1
    }
    while cp < size && procargs[cp] == 0 {
      cp += 1
    }
    if cp == size {
      return command()
    }

    /* iterate over arguments, replacing intervening NULs with blanks */
    let sp = cp
    var c: Int32 = 0
    var np: Int? = nil
    while c < argc && cp < size {
      if procargs[cp] == 0 {
        if let n = np {
          procargs[n] = UInt8(ascii: " ")
        }
        np = cp
        c += 1
      }
      cp += 1
    }

    /* trim leading blanks */
    var start = sp
    while start < size && procargs[start] == UInt8(ascii: " ") {
      start += 1
    }
    let end = procargs[start...].firstIndex(of: 0) ?? size
    return String(decoding: procargs[start..<end], as: UTF8.self)
  }

  func ttystat(_ line: String) -> stat? {
    var sb = stat()
    if stat("/dev/" + line, &sb) == 0 && (sb.st_mode & S_IFMT) == S_IFCHR {
      return sb
    }
    return nil
  }

  func fieldBytes<T>(_ field: T) -> [UInt8] {
    withUnsafeBytes(of: field) { Array($0.prefix { $0 != 0 }) }
  }

  // MARK: the command

  func runCommand() throws(CmdErr) {
    let o = options!
    var fromwidth = 0
    var ehead = [Entry]()
    let now = time(nil)

    setutxent()
    var nusers = 0
    while let utmp = getutxent() {
      if Int32(utmp.pointee.ut_type) != USER_PROCESS {
        continue
      }
      let line = String(decoding: fieldBytes(utmp.pointee.ut_line), as: UTF8.self)
      guard let stp = ttystat(line) else {
        continue  /* corrupted record */
      }
      nusers += 1
      if !o.wcmd {
        continue
      }
      let user = String(decoding: fieldBytes(utmp.pointee.ut_user), as: UTF8.self)
      if !o.users.isEmpty && !o.users.contains(where: { Array($0.utf8) == fieldBytes(utmp.pointee.ut_user) }) {
        continue
      }
      _ = user
      let ep = Entry(utmp.pointee)
      ehead.append(ep)
      ep.tdev = stp.st_rdev
      var touched = stp.st_atimespec.tv_sec
      if touched < ep.utmp.ut_tv.tv_sec {
        /* tty untouched since before login */
        touched = ep.utmp.ut_tv.tv_sec
      }
      ep.idle = now - touched
      if ep.idle < 0 {
        ep.idle = 0
      }

      // the host: a name, or an address that is changed to one
      let hostBytes = fieldBytes(ep.utmp.ut_host)
      let savedHost = hostBytes.isEmpty ? "-" : String(decoding: hostBytes, as: UTF8.self)
      var host = savedHost
      var xSuffix: String? = nil
      if let colon = host.lastIndex(of: ":") {
        let tail = host[colon...]
        if let dot = tail.firstIndex(of: "."), !tail[tail.index(after: dot)...].contains(".") {
          xSuffix = String(host[host.index(after: colon)...])
          host = String(host[..<colon])
        }
      }

      var isaddr = false
      var ss = sockaddr_storage()
      withUnsafeMutablePointer(to: &ss) { p in
        p.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { s6 in
          if inet_pton(AF_INET6, host, &s6.pointee.sin6_addr) == 1 {
            s6.pointee.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            s6.pointee.sin6_family = sa_family_t(AF_INET6)
            isaddr = true
          }
        }
        if !isaddr {
          p.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { s4 in
            if inet_pton(AF_INET, host, &s4.pointee.sin_addr) == 1 {
              s4.pointee.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
              s4.pointee.sin_family = sa_family_t(AF_INET)
              isaddr = true
            }
          }
        }
      }
      var shown = host
      if o.nflag == 0 {
        /* Attempt to change an IP address into a name */
        if isaddr {
          let found: String? = withUnsafePointer(to: &ss) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
              realhostname(sa, socklen_t(sa.pointee.sa_len), Int(MAXHOSTNAMELEN))
            }
          }
          if let found { shown = found }
        }
      } else if !isaddr && o.nflag > 1 {
        // If a host has only one A/AAAA RR, change a name into an IP address
        var hints = addrinfo()
        hints.ai_flags = AI_PASSIVE
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var res: UnsafeMutablePointer<addrinfo>? = nil
        if getaddrinfo(host, nil, &hints, &res) == 0, let r = res {
          if r.pointee.ai_next == nil {
            var buf = [UInt8](repeating: 0, count: Int(MAXHOSTNAMELEN))
            if getnameinfo(r.pointee.ai_addr, r.pointee.ai_addrlen, &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0 {
              let end = buf.firstIndex(of: 0) ?? buf.count
              shown = String(decoding: buf[..<end], as: UTF8.self)
            }
          }
          freeaddrinfo(r)
        }
      }

      if let xSuffix {
        shown = shown + ":" + xSuffix
      }
      ep.from = shown
      if shown.utf8.count > fromwidth {
        fromwidth = shown.utf8.count
      }
      if savedHost != shown {
        ep.saveFrom = savedHost
      }
    }
    endutxent()

    // the width of the heading, including spaces
    func wused() -> Int { W_DISPUSERSIZE + W_DISPLINESIZE + fromwidth + HEADER_LOGIN_IDLE.utf8.count + 1 + 3 }

    if HEADER_FROM.utf8.count + 1 > fromwidth {
      fromwidth = HEADER_FROM.utf8.count + 1
    }
    fromwidth += 1
    if fromwidth > W_MAXHOSTSIZE {
      fromwidth = W_MAXHOSTSIZE
    }

    xo_set_version(W_XO_VERSION)
    xo_open_container("uptime-information")

    if o.header || !o.wcmd {
      pr_header(now, nusers)
      if !o.wcmd {
        xo_close_container("uptime-information")
        if xo_finish() < 0 {
          xo_err(1, "stdout")
        }
        return
      }

      xo_emit("{T:/%-*.*s} {T:/%-*.*s} {T:/%-*.*s}  {T:/%s}",
              .int(Int32(W_DISPUSERSIZE)), .int(Int32(W_DISPUSERSIZE)), .string(HEADER_USER),
              .int(Int32(W_DISPLINESIZE)), .int(Int32(W_DISPLINESIZE)), .string(HEADER_TTY),
              .int(Int32(fromwidth)), .int(Int32(fromwidth)), .string(HEADER_FROM),
              .string(HEADER_LOGIN_IDLE + HEADER_WHAT))
    }

    guard let procs = w_getprocs() else {
      xo_err(1, "failed to get processes")
    }

    for kp in procs {
      if Int32(kp.kp_proc.p_stat) == SIDL || Int32(kp.kp_proc.p_stat) == SZOMB || kp.kp_eproc.e_tdev == NODEV {
        continue
      }
      for ep in ehead where ep.tdev == kp.kp_eproc.e_tdev {
        /* proc is associated with this terminal */
        if ep.kp == nil && kp.kp_eproc.e_pgid == kp.kp_eproc.e_tpgid {
          /* Proc is 'most interesting' */
          if proc_compare(ep.kp, kp) {
            ep.kp = kp
          }
        }
      }
    }

    var ws = winsize()
    var ttywidth: UInt
    if (ioctl(STDOUT_FILENO, UInt(0x4008_7468), &ws) == -1 && ioctl(STDERR_FILENO, UInt(0x4008_7468), &ws) == -1
        && ioctl(STDIN_FILENO, UInt(0x4008_7468), &ws) == -1) || ws.ws_col == 0 {
      ttywidth = 79
    } else {
      ttywidth = UInt(ws.ws_col) - 1
    }
    // (unsigned arithmetic, as in the original)
    var argwidth = ttywidth &- UInt(wused())
    if argwidth < 4 {
      argwidth = 8
    }
    /* Don't truncate if we're outputting json or XML. */
    if xoStyle != Int32(XO_STYLE_TEXT) {
      argwidth = UInt(sysconf(_SC_ARG_MAX))
    }
    for ep in ehead {
      if let kp = ep.kp {
        ep.args = w_getargv(kp)
      } else {
        ep.args = "-"
      }
    }

    /* sort by idle time */
    if o.sortidle && !ehead.isEmpty {
      var sorted = [Entry]()
      for from in ehead {
        var index = 0
        while index < sorted.count && from.idle >= sorted[index].idle {
          index += 1
        }
        sorted.insert(from, at: index)
      }
      ehead = sorted
    }

    xo_open_container("user-table")
    xo_open_list("user-entry")

    for ep in ehead {
      xo_open_instance("user-entry")

      let line = fieldBytes(ep.utmp.ut_line)
      var ttyname = "-"
      if !line.isEmpty {
        let text = String(decoding: line, as: UTF8.self)
        ttyname = (text.hasPrefix("tty") || text.hasPrefix("cua")) ? String(text.dropFirst(3)) : text
      }
      xo_emit("{:user/%-*.*s/%@**@s} {:tty/%-*.*s/%@**@s} ",
              .int(Int32(W_DISPUSERSIZE)), .int(Int32(W_DISPUSERSIZE)), .string(String(decoding: fieldBytes(ep.utmp.ut_user), as: UTF8.self)),
              .int(Int32(W_DISPLINESIZE)), .int(Int32(W_DISPLINESIZE)), .string(ttyname))

      if let saved = ep.saveFrom {
        xo_attr("address", "%s", .string(saved))
      }
      xo_emit("{:from/%-*.*s/%@**@s} ", .int(Int32(fromwidth)), .int(Int32(fromwidth)), .string(ep.from))
      let longattime = pr_attime(ep.utmp.ut_tv.tv_sec, now, useAmPm: use_ampm)
      let longidle = pr_idle(ep.idle)
      xo_emit("{:command/%.*hs/%@*@hs}\n", .int(Int32(truncatingIfNeeded: Int(truncatingIfNeeded: argwidth) - longidle - longattime)), .string(ep.args))

      xo_close_instance("user-entry")
    }

    xo_close_list("user-entry")
    xo_close_container("user-table")
    xo_close_container("uptime-information")
    if xo_finish() < 0 {
      xo_err(1, "stdout")
    }
    return
  }

  /// The line that says what time it is, how long the system has been up, who is on, and the load.
  func pr_header(_ now: time_t, _ nusers: Int) {
    var nowCopy = now
    var buf = [UInt8](repeating: 0, count: 64)

    /* Print time of day. */
    if strftime(&buf, buf.count, use_ampm ? "%l:%M%p" : "%k:%M", localtime(&nowCopy)) != 0 {
      let end = buf.firstIndex(of: 0) ?? buf.count
      let bb = String(decoding: buf[..<end], as: UTF8.self)

      xo_emit("{:time-of-day/%s} ", .string(bb))
    }

    /* Print how long system has been up. */
    var uptimeHuman = ""
    var boottime = timeval()
    var size = MemoryLayout<timeval>.size
    var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
    var realtime = timeval()
    if sysctl(&mib, 2, &boottime, &size, nil, 0) == 0 && size == MemoryLayout<timeval>.size
        && gettimeofday(&realtime, nil) == 0 && realtime.tv_sec > boottime.tv_sec {
      var tvSec = realtime.tv_sec - boottime.tv_sec
      var tvNsec = Int(realtime.tv_usec) - Int(boottime.tv_usec)
      if tvNsec < 0 {
        tvSec -= 1
        tvNsec += 1000000
      }
      tvNsec *= 1000

      xo_emit(" up")
      var secs = UInt(tvSec)
      xo_emit("{e:uptime/%lu}", .ulong(secs))
      var mins = secs / 60
      secs %= 60
      var hrs = mins / 60
      mins %= 60
      var days = hrs / 24
      hrs %= 24
      xo_emit("{e:days/%ld}{e:hours/%ld}{e:minutes/%ld}{e:seconds/%ld}", .long(Int(days)), .long(Int(hrs)), .long(Int(mins)), .long(Int(secs)))

      /* If we've been up longer than 60 s, round to nearest min */
      if tvSec > 60 {
        secs = UInt(tvSec) + 30
        mins = secs / 60
        secs = 0
        hrs = mins / 60
        mins %= 60
        days = hrs / 24
        hrs %= 24
      }

      func two(_ n: UInt) -> String { n < 10 ? "0\(n)" : "\(n)" }
      func plural(_ n: UInt) -> String { n > 1 ? "s" : "" }
      if days > 0 {
        uptimeHuman += " \(days) day\(plural(days)),"
      }
      if hrs > 0 && mins > 0 {
        uptimeHuman += " \(hrs < 10 ? " " : "")\(hrs):\(two(mins)),"
      } else if hrs > 0 {
        uptimeHuman += " \(hrs) hr\(plural(hrs)),"
      } else if mins > 0 {
        uptimeHuman += " \(mins) min\(plural(mins)),"
      } else {
        uptimeHuman += " \(secs) sec\(plural(secs)),"
      }
      xo_emit("{:uptime-human/%s}", .string(uptimeHuman))
    }

    /* Print number of users logged in to system */
    xo_emit(" {:users/%d} {Np:user,users}", .int(Int32(nusers)))

    /* Print 1, 5, and 15 minute load averages. */
    var avenrun = [Double](repeating: 0, count: 3)
    if getloadavg(&avenrun, 3) == -1 {
      xo_emit(", no load average information available\n")
    } else {
      let format = [" {:load-average-1/%.2f}", " {:load-average-5/%.2f}", " {:load-average-15/%.2f}"]
      xo_emit(", load averages:")
      for i in 0..<3 {
        if use_comma && i > 0 {
          xo_emit(",")
        }
        xo_emit(format[i], .double(avenrun[i]))
      }
      xo_emit("\n")
    }
  }
}
