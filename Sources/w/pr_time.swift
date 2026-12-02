// Copyright (c) 1990, 1993
//	The Regents of the University of California.  All rights reserved.
// (BSD-3-Clause; ported from pr_time.c)

import Darwin
import libxo

/// The style of the output: text, XML, JSON, HTML...
var xoStyle: Int32 { Int32(xo_get_style(nil)) }

/// pr_attime -- Print the time since the user logged in.  Returns the number of columns by which it was too wide.
func pr_attime(_ started: time_t, _ now: time_t, useAmPm: Bool) -> Int {
  var s = started, n = now
  let tp = localtime(&s).pointee
  let tm = localtime(&n).pointee
  let diff = now - started

  let format: String
  if diff > 86400 * 7 {
    /* If more than a week, use day-month-year. */
    format = "%d%b%y"
  } else if tm.tm_mday != tp.tm_mday || tm.tm_mon != tp.tm_mon || tm.tm_year != tp.tm_year {
    /* If not today, use day-hour-am/pm. */
    format = useAmPm ? "%a%I%p" : "%a%H"
  } else {
    /* Default is hh:mm{am,pm}. */
    format = useAmPm ? "%l:%M%p" : "%k:%M"
  }

  var wide = [wchar_t](repeating: 0, count: 256)
  let wformat = format.unicodeScalars.map { wchar_t($0.value) } + [0]
  var tpCopy = tp
  _ = wcsftime(&wide, wide.count, wformat, &tpCopy)
  let len = wide.firstIndex(of: 0) ?? wide.count
  let text = Array(wide[..<len])
  let width = Int(wcswidth(text + [0], len))
  var offset = 0
  if xoStyle == Int32(XO_STYLE_XML) {
    xo_attr("since", "%lu", .ulong(UInt(started)))
    xo_attr("delta", "%lu", .ulong(UInt(diff)))
  } else {
    xo_emit("{e:login-time-since/%lu}{e:login-time-delta/%lu}", .ulong(UInt(started)), .ulong(UInt(diff)))
  }
  if len == width {
    xo_emit("{:login-time/%-7.7ls/%ls}", .wide(text), .wide(text))
  } else if width < 7 {
    xo_emit("{:login-time/%ls}%.*s", .wide(text), .int(Int32(7 - width)), .string("      "))
  } else {
    xo_emit("{:login-time/%ls}", .wide(text))
    offset = width - 7
  }
  return offset
}

/// pr_idle -- Display the idle time.  Returns number of excess characters that were used for long idle time.
func pr_idle(_ idle: time_t) -> Int {
  /* In encoded formats, emit the raw data as well */
  if xoStyle == Int32(XO_STYLE_XML) {
    xo_attr("seconds", "%lu", .ulong(UInt(idle)))
  } else {
    xo_emit("{e:idle-seconds/%lu}", .ulong(UInt(idle)))
  }

  /* If idle more than 36 hours, print as a number of days. */
  if idle >= 36 * 3600 {
    let days = Int32(idle / 86400)
    xo_emit(" {q:idle/%dday%s} ", .int(days), .string(days > 1 ? "s" : " "))
    if days >= 100 {
      return 2
    }
    if days >= 10 {
      return 1
    }
  } else if idle >= 3600 {
    /* If idle more than an hour, print as HH:MM. */
    xo_emit(" {q:idle/%2d:%02d} ", .int(Int32(idle / 3600)), .int(Int32((idle % 3600) / 60)))
  } else if idle / 60 == 0 {
    xo_emit("     - {q:idle//0}")
  } else {
    /* Else print the minutes idle. */
    xo_emit("    {q:idle/%2d} ", .int(Int32(idle / 60)))
  }

  return 0  /* not idle longer than 9 days */
}
