// Written by Robert M. Lefkowitz <r0ml@liberal.software> in 2026

import ShellTesting
import Darwin

/// w and uptime report what is going on in the system as it is, which a test can't arrange.  So these tests compare
/// them with the ones the system has, which are run at the same time (and again, if the time moved on in between).
@Suite("w", .serialized) final class wTest : ShellTest {
  let cmd = "w"
  let suiteBundle = "shell_cmds_wTest"

  let environment = ["LC_ALL": "C", "TZ": "UTC"]

  /// The path of the w under test, found the way `run` finds it.
  func wExecutable() throws -> String {
    if let wd = Environment["XCTestBundlePath"] {
      let p = Environment["PATH"] ?? ""
      try Environment.setenv("PATH", "\(FilePath(wd).removingLastComponent().string):\(p)")
    }
    guard let path = searchPath(for: cmd) else { throw POSIXErrno(ENOENT) }
    return path
  }

  /// What a run came to: status, output and error output.
  struct Outcome: Equatable {
    var status: Int32
    var output: String
    var error: String
  }

  func outcome(of executable: String, _ args: [String]) async throws -> Outcome {
    let process = try await DarwinProcess().run(executable, withStdin: "", args: args, env: environment)
    // (the name in a message of a bad option is whatever the program was called)
    var error = process.error.replacing(executable, with: "PROG")
    for name in ["w: ", "uptime: "] where error.hasPrefix(name) {
      error = "PROG: " + error.dropFirst(name.count)
    }
    return Outcome(status: process.code, output: String(decoding: process.data, as: UTF8.self), error: error)
  }

  /// The same arguments to ours and to the system's: what they say is the same.
  func sameAsTheSystem(_ args: [String], system: String = "/usr/bin/w", ours: String? = nil) async throws {
    let path = try ours ?? wExecutable()
    var last: (Outcome, Outcome)? = nil
    for _ in 0..<4 {
      let a = try await outcome(of: system, args)
      let b = try await outcome(of: path, args)
      if a == b { return }
      last = (a, b)
      try await Task.sleep(for: .milliseconds(50))
    }
    #expect(last?.0 == last?.1, "\(args)")
  }

  // MARK: text

  @Test(arguments: [[String](), ["-h"], ["-i"], ["-n"], ["-nn"], ["-hi"], ["-in"], ["--"], ["-h", "--"]])
  func textOutput(_ args: [String]) async throws {
    try await sameAsTheSystem(args)
  }

  @Test func selectedUsers() async throws {
    let me = String(cString: getlogin() ?? strdup("root"))
    try await sameAsTheSystem([me])
    try await sameAsTheSystem(["nosuchuser_zz"])
    try await sameAsTheSystem([me, "nosuchuser_zz"])
    try await sameAsTheSystem(["-h", "nosuchuser_zz"])
  }

  @Test func theHeadings() async throws {
    try await run(withStdin: "", env: environment) { po in
      let lines = String(decoding: po.data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
      #expect(lines.count >= 2)
      #expect(lines[0].contains(" up ") || lines[0].contains(" up,") || lines[0].contains("user"))
      #expect(lines[0].contains("load averages:"))
      #expect(lines[1].hasPrefix("USER       TTY      FROM"))
      #expect(lines[1].hasSuffix("LOGIN@  IDLE WHAT"))
    }
  }

  @Test func withoutTheHeadings() async throws {
    try await run(withStdin: "", args: "-h", env: environment) { po in
      let text = String(decoding: po.data, as: UTF8.self)
      #expect(!text.contains("USER       TTY"))
      #expect(!text.contains("load averages"))
    }
  }

  // MARK: other styles, from libxo

  @Test(arguments: ["json", "json,pretty", "xml", "xml,pretty", "html", "html,pretty", "text", "warn"])
  func styles(_ style: String) async throws {
    try await sameAsTheSystem(["--libxo=\(style)"])
    try await sameAsTheSystem(["--libxo=\(style)", "-h"])
  }

  @Test func jsonHasWhatIsInTheText() async throws {
    try await run(withStdin: "", args: "--libxo=json", env: environment) { po in
      let text = String(decoding: po.data, as: UTF8.self)
      #expect(text.hasPrefix("{\"__version\": \"1\", \"uptime-information\": {\"time-of-day\":"))
      #expect(text.contains("\"user-table\": {\"user-entry\": ["))
      #expect(text.contains("\"login-time-since\":"))
      #expect(text.contains("\"load-average-15\":"))
      #expect(text.hasSuffix("}}}\n") || text.hasSuffix("}}}"))
    }
  }

  @Test func xmlIsXml() async throws {
    try await run(withStdin: "", args: "--libxo=xml", env: environment) { po in
      let text = String(decoding: po.data, as: UTF8.self)
      #expect(text.hasPrefix("<uptime-information version=\"1\"><time-of-day>"))
      #expect(text.contains("<user-table><user-entry><user>"))
      #expect(text.contains("</user-entry></user-table></uptime-information>"))
    }
  }

  @Test(arguments: ["json", "xml,pretty", "bogus"])
  func optionsFromTheEnvironment(_ options: String) async throws {
    let path = try wExecutable()
    for _ in 0..<4 {
      var a = environment
      a["LIBXO_OPTIONS"] = options
      let x = try await DarwinProcess().run("/usr/bin/w", withStdin: "", args: [], env: a)
      let y = try await DarwinProcess().run(path, withStdin: "", args: [], env: a)
      if x.data == y.data && x.code == y.code { return }
      try await Task.sleep(for: .milliseconds(50))
    }
    Issue.record("LIBXO_OPTIONS=\(options) differs")
  }

  // MARK: usage

  @Test(arguments: ["-d", "-f", "-l", "-s", "-u", "-w", "-x", "-z"])
  func unsupportedOptions(_ option: String) async throws {
    let message = ["-d", "-f", "-l", "-s", "-u", "-w"].contains(option) ? "w: \(option) no longer supported\n" : ""
    try await run(withStdin: "", status: 1, output: "", error: .init(message + (message.isEmpty ? "w: illegal option -- \(option.dropFirst())\n" : "") + "usage: w [-dhin] [user ...]\n"), args: option, env: environment)
  }

  // MARK: uptime

  /// Called by the name uptime, it is only the first line.
  @Test func uptime() async throws {
    let directory = "/tmp/wtest\(getpid())"
    mkdir(directory, 0o755)
    defer { unlink(directory + "/uptime"); rmdir(directory) }
    let link = directory + "/uptime"
    #expect(symlink(try wExecutable(), link) == 0)
    try await sameAsTheSystem([], system: "/usr/bin/uptime", ours: link)
    try await sameAsTheSystem(["--libxo=json"], system: "/usr/bin/uptime", ours: link)
    try await sameAsTheSystem(["--libxo=xml,pretty"], system: "/usr/bin/uptime", ours: link)
    // (it has no options of its own)
    let r = try await DarwinProcess().run(link, withStdin: "", args: ["-h"], env: environment)
    #expect(r.code == 1)
    #expect(r.error.hasSuffix("usage: uptime\n"))
    let first = try await DarwinProcess().run(link, withStdin: "", args: [], env: environment)
    let text = String(decoding: first.data, as: UTF8.self)
    #expect(text.split(separator: "\n").count == 1)
    #expect(text.contains(" up "))
    #expect(text.contains("load averages:"))
  }
}
