// Written by Robert M. Lefkowitz <r0ml@liberal.software> in 2026

import ShellTesting
// import Darwin

@Suite("realpath tests") final class realpathTest : ShellTest {

  /// Make a temporary populated directory for performing tests
/*  func makeTree() -> FilePath {
    let t = tmpdir(uuidString())

    directory("real")
    directory("real/sub")
    directory("sp ace/dir")
    directory("ünï/日本")
    file("real/file")
    symlink("link", to: "real")
    symlink("linksub", to: "real/sub")
    symlink("abslink", to: root + "/real")
    symlink("linklink", to: "link")
    symlink("linkfile", to: "real/file")
    symlink("dangling", to: "nowhere")
    symlink("loop1", to: "loop2")
    symlink("loop2", to: "loop1")
    symlink("real/sub/up", to: "..")
  }
*/
  
  let cmd = "realpath"
  let suiteBundle = "shell_cmds_realpathTest"

  static let usageText = "usage: realpath [-q] [path ...]\n"

/*  func resolve(_ t: RealpathTree, _ args: [String], in dir: String = "", output: String, error: String = "", status: Int = 0) async throws {
    try await run(status: status, output: output, error: error, args: args.map { t.expand($0) }, cd: FilePath(t.path(dir)))
  }
*/
  
  // MARK: resolving
/*
  @Test(arguments: [("@/real", "real"), ("@/real/", "real"), ("@/real//", "real"), ("@//real", "real"), ("@/real/.", "real"),
                    ("@/real/./sub", "real/sub"), ("@/real/sub/..", "real"), ("@/real/sub/../sub", "real/sub"), ("@/link", "real"),
                    ("@/link/", "real"), ("@/link/sub", "real/sub"), ("@/linksub", "real/sub"), ("@/linksub/..", "real"),
                    ("@/abslink", "real"), ("@/linklink", "real"), ("@/linkfile", "real/file"), ("@/real/file", "real/file"),
                    ("@/real/sub/up", "real"), ("@/real/sub/up/sub", "real/sub"), ("@/sp ace/dir", "sp ace/dir"),
                    ("@/sp ace/../real", "real"), ("@/ünï/日本", "ünï/日本"), ("@/ünï/日本/..", "ünï"), ("@/real/../real/../real", "real"),
                    ("@/real/file/", "real/file"), ("@/real/file/..", "real")])
  func resolvesToThePhysicalPath(_ path: String, _ expected: String) async throws {
    let t = RealpathTree()
    defer { t.remove() }
    try await resolve(t, [path], output: t.path(expected) + "\n")
  }

  @Test(arguments: [("real", "real"), ("real/", "real"), ("link", "real"), ("linksub/..", "real"), ("./real", "real"),
                    ("real/sub/..", "real"), ("sp ace/dir", "sp ace/dir"), (".", ""), ("./", "")])
  func relativePathsAreResolvedFromTheWorkingDirectory(_ path: String, _ expected: String) async throws {
    let t = RealpathTree()
    defer { rm(t) }
    try await resolve(t, [path], output: t.path(expected) + "\n")
  }

  @Test func relativePathWithDotDotFromAnotherDirectory() async throws {
    let t = RealpathTree()
    defer { t.remove() }
    try await resolve(t, ["../real"], in: "sp ace", output: t.path("real") + "\n")
    try await resolve(t, ["../.."], in: "real/sub", output: t.root + "\n")
  }

  @Test(arguments: ["", "real", "real/sub", "link", "linksub", "sp ace/dir"])
  func noPathMeansTheWorkingDirectory(_ dir: String) async throws {
    let t = RealpathTree()
    defer { t.remove() }
    let physical = ["link": "real", "linksub": "real/sub"][dir] ?? dir
    try await resolve(t, [], in: dir, output: t.path(physical) + "\n")
  }

  @Test func theRootDirectory() async throws {
    try await run(output: "/\n", args: "/")
    try await run(output: "/\n", args: "//")
    try await run(output: "/\n", args: "///")
    try await run(output: "/\n", args: "/.")
    try await run(output: "/\n", args: "/..")
  }

  @Test func severalPathsAreAllWritten() async throws {
    let t = RealpathTree()
    defer { t.remove() }
    try await resolve(t, ["@/link", "@/linksub", "@/real/file"], output: t.path("real") + "\n" + t.path("real/sub") + "\n" + t.path("real/file") + "\n")
  }

  // MARK: paths that can't be resolved

  @Test(arguments: [("@/nonexist", "No such file or directory"), ("@/nonexist/x", "No such file or directory"),
                    ("@/real/nonexist", "No such file or directory"), ("@/real/nonexist/..", "No such file or directory"),
                    ("@/dangling", "No such file or directory"), ("@/dangling/x", "No such file or directory"),
                    ("@/loop1", "Too many levels of symbolic links"), ("@/loop2/x", "Too many levels of symbolic links"),
                    ("@/real/file/x", "Not a directory")])
  func unresolvablePaths(_ path: String, _ why: String) async throws {
    let t = RealpathTree()
    defer { t.remove() }
    let expanded = t.expand(path)
    try await resolve(t, [path], output: "", error: "realpath: \(expanded): \(why)\n", status: 1)
    // -q says nothing, but it is still a failure
    try await resolve(t, ["-q", path], output: "", error: "", status: 1)
  }

  @Test func theOthersAreStillResolved() async throws {
    let t = RealpathTree()
    defer { t.remove() }
    try await resolve(t, ["@/link", "@/nonexist", "@/linksub"], output: t.path("real") + "\n" + t.path("real/sub") + "\n",
                      error: "realpath: \(t.root)/nonexist: No such file or directory\n", status: 1)
    try await resolve(t, ["-q", "@/nonexist", "@/link"], output: t.path("real") + "\n", error: "", status: 1)
  }

  @Test func emptyPath() async throws {
    let t = RealpathTree()
    defer { t.remove() }
    try await resolve(t, [""], output: "", error: "realpath: : No such file or directory\n", status: 1)
    try await resolve(t, ["", "@/link"], output: t.path("real") + "\n", error: "realpath: : No such file or directory\n", status: 1)
  }

  @Test func namesWithOddCharacters() async throws {
    let t = RealpathTree()
    defer { t.remove() }
    // a message is text: characters that can't be seen are written as they are (the C library would escape them)
    try await resolve(t, ["@/a\u{7}b"], output: "", error: "realpath: \(t.root)/a\u{7}b: No such file or directory\n", status: 1)
    try await resolve(t, ["@/a\u{1b}b"], output: "", error: "realpath: \(t.root)/a\u{1b}b: No such file or directory\n", status: 1)
    try await resolve(t, ["@/é日"], output: "", error: "realpath: \(t.root)/é日: No such file or directory\n", status: 1)
  }

  // MARK: options

  @Test func quietDoesNotChangeTheOutput() async throws {
    let t = RealpathTree()
    defer { t.remove() }
    try await resolve(t, ["-q", "@/link"], output: t.path("real") + "\n")
    try await resolve(t, ["-q"], in: "link", output: t.path("real") + "\n")
    try await resolve(t, ["-qq", "-q", "@/link"], output: t.path("real") + "\n")
  }
*/
  
  @Test(arguments: [["-x"], ["-h"], ["-?"], ["--help"], ["-q", "-x"], ["-s", "real"], ["-E", "real"], ["-qx"]])
  func usageErrors(_ args: [String]) async throws {
    try await run(status: 1, output: "", error: /^realpath: illegal option -- .\n/, args: args)
  }

  
  @Test func doubleDashEndsTheOptions() async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let real = try tmpfile(t.appending("real").string, "")
    let link = t.appending("link")
    try link.createSymbolicLink(to: real)
    
    try await run(output: real.realpath().string + "\n", args: "--", link )
    try await run(status: 1, output: "", error: "", args: "-q", "--", "-q")
    try await run(status: 1, error: "realpath: -q: No such file or directory\n", args: "--", "-q")
  }
  
  @Test func aLoneDashIsAPath() async throws {
    try await run(status: 1, error: "realpath: -: No such file or directory\n", args: "-", cd: tmpdir() )
  }

  /// A path after the first one that looks like an option is still a path.
  @Test func optionsAfterAPathAreAPaths() async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let file = try tmpfile(t.appending("real").string, "")
    let link = t.appending("link")
    try link.createSymbolicLink(to: file)
    try await run(status: 1, output: file.realpath().string + "\n", error: "realpath: -q: No such file or directory\n", args: link, "-q")
  }
}
