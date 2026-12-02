// Copyright (c) 1990, 1993
//	The Regents of the University of California.  All rights reserved.
// (BSD-3-Clause; ported from proc_compare.c)

import Darwin

/// Returns true if p2 is "better" than p1
///
/// The algorithm for picking the "interesting" process is thus:
///
///   1) Only foreground processes are eligible - implied.
///   2) Runnable processes are favored over anything else.  The runner with the highest cpu utilization is picked
///      (p_estcpu).  Ties are broken by picking the highest pid.
///   3) The sleeper with the shortest sleep time is next.  With ties, we pick out just "short-term" sleepers.
///   4) Further ties are broken by picking the highest pid.
func proc_compare(_ arg1: kinfo_proc?, _ arg2: kinfo_proc) -> Bool {
  guard let arg1 else {
    return true
  }
  let p1 = arg1.kp_proc
  let p2 = arg2.kp_proc

  func isRun(_ p: extern_proc) -> Bool { Int32(p.p_stat) == SRUN || Int32(p.p_stat) == SIDL }

  /* see if at least one of them is runnable */
  switch (isRun(p1), isRun(p2)) {
  case (true, false):
    return false
  case (false, true):
    return true
  case (true, true):
    /* tie - favor one with highest recent cpu utilization */
    if p2.p_estcpu > p1.p_estcpu {
      return true
    }
    if p1.p_estcpu > p2.p_estcpu {
      return false
    }
    return p2.p_pid > p1.p_pid  /* tie - return highest pid */
  default:
    break
  }

  /* weed out zombies */
  switch (Int32(p1.p_stat) == SZOMB, Int32(p2.p_stat) == SZOMB) {
  case (true, false):
    return true
  case (false, true):
    return false
  case (true, true):
    return p2.p_pid > p1.p_pid  /* tie - return highest pid */
  default:
    break
  }

  /* pick the one with the smallest sleep time */
  if p2.p_slptime > p1.p_slptime {
    return false
  }
  if p1.p_slptime > p2.p_slptime {
    return true
  }
  return p2.p_pid > p1.p_pid  /* tie - return highest pid */
}
