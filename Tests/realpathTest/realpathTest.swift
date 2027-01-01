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

  // MARK: resolving
  @Test(arguments: [("real", "real"), ("real/", "real"), ("real//", "real"), ("./real", "real"),
                    ("real/.", "real"), ("real/./sub", "real/sub"), ("real/sub/..", "real"),
                    ("real/sub/../sub", "real/sub"), ("link", "real"), ("link/", "real"),
                    ("link/sub", "real/sub"), ("linksub", "real/sub"), ("linksub/..", "real"),
                    ("abslink", "real"), ("linklink", "real"), ("linkfile", "real/file"),
                    ("real/file", "real/file"), ("real/sub/up", "real"),
                    ("real/sub/up/sub", "real/sub"), ("sp ace/dir", "sp ace/dir"),
                    ("sp ace/../real", "real"), ("ünï/日本", "ünï/日本"),
                    ("ünï/日本/..", "ünï"), ("real/../real/../real", "real"),
                    ("real/file/", "real/file"), ("real/file/..", "real")])
 func resolvesToThePhysicalPath(_ path: String, _ expected: String) async throws {
 let t = try tmpdir(uuidString())
 defer { rm(t) }
 let real = t.appending("real")
 try real.createDirectory(FilePermissions.ownerReadWriteExecute)
 let link = t.appending("link")
 try link.createSymbolicLink(to: "real")

   let realfile = real.appending("file")
   try realfile.createFile(withString: "test")
   
   let linkfile = t.appending("linkfile")
   try linkfile.createSymbolicLink(to: "real/file")
   
   let realsub = real.appending("sub")
   try realsub.createDirectory(FilePermissions.ownerReadWriteExecute)

   let realsubup = realsub.appending("up")
   try realsubup.createSymbolicLink(to: "..")
   
   
 let linksub = t.appending("linksub")
 try linksub.createSymbolicLink(to: "real/sub")

 let spacedir = t.appending("sp ace/dir")
 try spacedir.createDirectory(FilePermissions.ownerReadWriteExecute)
   
   let uni = t.appending("ünï")
   try uni.createDirectory(FilePermissions.ownerReadWriteExecute)
   
   let linklink = t.appending("linklink")
   try linklink.createSymbolicLink(to: "link")
   
   let abslink = t.appending("abslink")
   try abslink.createSymbolicLink(to: real)
   
   let asian = t.appending("ünï/日本")
   try asian.createFile(withString: "test")
   
   try await run( output: t.appending(expected).realpath().string + "\n", args: path, cd: t)
  }

  
  @Test(arguments: [("real", "real"), ("real/", "real"), ("link", "real"), ("linksub/..", "real"), ("./real", "real"),
                    ("real/sub/..", "real"), ("sp ace/dir", "sp ace/dir"), (".", ""), ("./", "")])
  func relativePathsAreResolvedFromTheWorkingDirectory(_ path: String, _ expected: String) async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let real = t.appending("real")
    try real.createDirectory(FilePermissions.ownerReadWriteExecute)
    let link = t.appending("link")
    try link.createSymbolicLink(to: real)

    let realsub = real.appending("sub")
    try realsub.createDirectory( FilePermissions.ownerReadWriteExecute )
    let linksub = t.appending("linksub")
    try linksub.createSymbolicLink(to: realsub)

    let spacedir = t.appending("sp ace/dir")
    try spacedir.createDirectory(FilePermissions.ownerReadWriteExecute)
    try await run( output: t.appending(expected).realpath().string + "\n", args: path, cd: t)
  }

  @Test func relativePathWithDotDotFromAnotherDirectory() async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let real = t.appending("real")
    try real.createDirectory(FilePermissions.ownerReadWriteExecute)

    let realsub = real.appending("sub")
    try realsub.createDirectory( FilePermissions.ownerReadWriteExecute )

    let spacedir = t.appending("sp ace/dir")
    try spacedir.createDirectory(FilePermissions.ownerReadWriteExecute)

    try await run( output: real.realpath().string + "\n", args: "../../real",cd: spacedir)
    try await run( output: t.realpath().string + "\n", args: "../..", cd: realsub)
  }
  
  func noPathMeansTheWorkingDirectory(_ dir: String) async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let real = t.appending("real")
    try real.createDirectory(FilePermissions.ownerReadWriteExecute)
    let link = t.appending("link")
    try link.createSymbolicLink(to: real)

    let realsub = real.appending("sub")
    try realsub.createDirectory( FilePermissions.ownerReadWriteExecute )
    let linksub = real.appending("linksub")
    try linksub.createSymbolicLink(to: realsub)

    let spacedir = t.appending("sp ace/dir")
    try spacedir.createDirectory(FilePermissions.ownerReadWriteExecute)
    
    for x in [t, real, realsub, link, linksub, spacedir] {
      let y = [link : real, linksub: realsub][x] ?? x
      try await run(output: y.realpath().string + "\n", args: "", cd: x)
    }
  }

  @Test func theRootDirectory() async throws {
    try await run(output: "/\n", args: "/")
    try await run(output: "/\n", args: "//")
    try await run(output: "/\n", args: "///")
    try await run(output: "/\n", args: "/.")
    try await run(output: "/\n", args: "/..")
  }

  @Test func severalPathsAreAllWritten() async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let real = t.appending("real")
    try real.createDirectory(FilePermissions.ownerReadWriteExecute)
    let link = t.appending("link")
    try link.createSymbolicLink(to: real)

    
    let rf = real.appending("file")
    try rf.createFile(withString: "test")
    
    let realsub = real.appending("sub")
    try realsub.createDirectory( FilePermissions.ownerReadWriteExecute )
    let linksub = t.appending("linksub")
    try linksub.createSymbolicLink(to: "real/sub")

    try await run( output: real.realpath().string + "\n" + realsub.realpath().string + "\n" + rf.realpath().string + "\n",
             args: link, linksub, rf)
  }

  // MARK: paths that can't be resolved

  @Test(arguments: [("nonexist", "No such file or directory"),
                    ("nonexist/x", "No such file or directory"),
                    ("real/nonexist", "No such file or directory"),
                    ("real/nonexist/..", "No such file or directory"),
                    ("dangling", "No such file or directory"),
                    ("dangling/x", "No such file or directory"),
                    ("loop1", "Too many levels of symbolic links"),
                    ("loop2/x", "Too many levels of symbolic links"),
                    ("real/file/x", "Not a directory")])
  func unresolvablePaths(_ path: String, _ why: String) async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let real = t.appending("real")
    try real.createDirectory(FilePermissions.ownerReadWriteExecute)

    let loop1 = t.appending("loop1")
    let loop2 = t.appending("loop2")
    try loop1.createSymbolicLink(to: "loop2")
    try loop2.createSymbolicLink(to: "loop1")
    
    let realfile = real.appending("file")
    try realfile.createFile(withString: "test")
    
    try await run(status: 1, output: "", error: "realpath: \(path): \(why)\n", args: path, cd: t)
    // -q says nothing, but it is still a failure
    try await run(status: 1, output: "", error: "", args: "-q", path, cd: t)
  }
  
  @Test func theOthersAreStillResolved() async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let real = t.appending("real")
    try real.createDirectory(FilePermissions.ownerReadWriteExecute)
    let link = t.appending("link")
    try link.createSymbolicLink(to: "real")

    let realsub = real.appending("sub")
    try realsub.createDirectory( FilePermissions.ownerReadWriteExecute )
    let linksub = t.appending("linksub")
    try linksub.createSymbolicLink(to: "real/sub")

    try await run(status: 1,
                  output: real.realpath().string + "\n" + realsub.realpath().string + "\n",
                  error: "realpath: \(t.string)/nonexist: No such file or directory\n", 
                  args: link, t.appending("nonexist").string, linksub)
    try await run(status: 1, output: real.realpath().string+"\n", error: "", args: "-q", t.appending("nonexist").string, link)
  }
  
  @Test func emptyPath() async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let real = t.appending("real")
    try real.createDirectory(FilePermissions.ownerReadWriteExecute)
    let link = t.appending("link")
    try link.createSymbolicLink(to: real)
    try await run(status: 1, output: "", error: "realpath: : No such file or directory\n", args: "")
    try await run(status: 1, output: real.realpath().string + "\n", error: "realpath: : No such file or directory\n", args: "", link)
  }
  
  @Test func namesWithOddCharacters() async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }

    // a message is text: characters that can't be seen are written as they are (the C library would escape them)
    await withKnownIssue("invisible characters are not shown") {
      try await run(status: 1, output: "", error: "realpath: \(t)/a\\ab: No such file or directory\n", args: t.appending("a\u{7}b") )
    }
    await withKnownIssue("invisible characters are not shown") {
      try await run(status: 1, output: "", error: "realpath: \(t)/a\\033b: No such file or directory\n", args: t.appending("a\u{1b}b" ) )
    }
    try await run(status: 1, output: "", error: "realpath: \(t)/é日: No such file or directory\n", args: t.appending("é日") )
  }

  // MARK: options

  @Test func quietDoesNotChangeTheOutput() async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let real = t.appending("real")
    try real.createDirectory(FilePermissions.ownerReadWriteExecute)
    let link = t.appending("link")
    try link.createSymbolicLink(to: real)
    try await run( output: real.realpath().string + "\n", args: "-q", link )
    try await run( output: real.realpath().string + "\n", args: "-q", cd: link)
    try await run( output: real.realpath().string + "\n", args: "-qq", "-q", link)
  }

  
  @Test(arguments: [["-x"], ["-h"], ["-?"], ["--help"], ["-q", "-x"], ["-s", "real"], ["-E", "real"], ["-qx"]])
  func usageErrors(_ args: [String]) async throws {
    try await run(status: 1, output: "", error: /^realpath: illegal option -- .\n/, args: args)
  }

  
  @Test func doubleDashEndsTheOptions() async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let real = t.appending("real")
    try real.createDirectory(FilePermissions.ownerReadWriteExecute)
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
    let real = t.appending("real")
    try real.createDirectory(FilePermissions.ownerReadWriteExecute)
    let link = t.appending("link")
    try link.createSymbolicLink(to: real)
    try await run(status: 1, output: real.realpath().string + "\n", error: "realpath: -q: No such file or directory\n", args: link, "-q")
  }
}
