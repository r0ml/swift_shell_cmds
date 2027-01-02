// Written by Robert M. Lefkowitz <r0ml@liberal.software> in 2026

import ShellTesting

@Suite("pwd tests") final class pwdTest : ShellTest {
  let cmd = "pwd"
  let suiteBundle = "shell_cmds_pwdTest"
  
  static let usageText = "usage: pwd [-L | -P]\n"
  
  // MARK: the physical path
  

   @Test(arguments: ["", "real", "real/sub", "sp ace", "ünï/日本", "link", "linksub", "abslink", "linklink"])
   func physicalPathResolvesLinks(_ dir: String) async throws {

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
     try asian.createDirectory(FilePermissions.ownerReadWriteExecute)
     

   let expected: [String: String] = ["link": "real", "linksub": "real/sub", "abslink": "real", "linklink": "real"]
     let rr = expected[dir] != nil ? t.appending(expected[dir]!) : t.appending(dir)
     try await run(output: rr.realpath().string + "\n", args: "-P", cd: t.appending(dir) )
     try await run(output: rr.realpath().string + "\n", args: "-P", env: ["PWD" : t.appending(dir).string], cd: t.appending(dir) )
   }
  
  
  @Test func physicalPathOfTheRoot() async throws {
    try await run(output: "/\n", args: "-P", cd: FilePath("/"))
    try await run(output: "/\n", args: [String](), cd: FilePath("/"))
  }
  
  // MARK: the logical path
  
   /// $PWD is used as it is when it names the working directory, links and all.
   @Test(arguments: ["link", "linksub", "abslink", "linklink", "real", "sp ace"])
   func logicalPathIsWhatPwdSays(_ dir: String) async throws {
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

     let linklink = t.appending("linklink")
     try linklink.createSymbolicLink(to: "link")
     
     let abslink = t.appending("abslink")
     try abslink.createSymbolicLink(to: real)
     

     
     try await run(output: t.appending(dir).string + "\n", 
                   env: ["PWD" : t.appending(dir).string],
                   cd: t.appending(dir) )
     try await run( output: t.appending(dir).string + "\n",
                   args: "-L",
                    env: ["PWD" : t.appending(dir).string],
                    cd: t.appending(dir) )
   }
   
   @Test func linkAndRealNameAreTheSameDirectory() async throws {
    
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let real = t.appending("real")
    try real.createDirectory(FilePermissions.ownerReadWriteExecute)
    let link = t.appending("link")
    try link.createSymbolicLink(to: "real")
    let abslink = t.appending("abslink")
    try abslink.createSymbolicLink(to: real)

   // the working directory is real, and $PWD names it through a link
     try await run(output: link.string + "\n",
                   env: ["PWD" : link.string],
                   cd: real )
     try await run(output: real.string + "\n",  
                   env: ["PWD" : real.string], cd: link)
     try await run( output: abslink.string + "\n",
                    env: ["PWD" : abslink.string ], cd: real)
   }
  
  /// Slashes at the end or doubled are left alone.
  @Test(arguments: ["real/", "real//", "//real", "real///"])
  func logicalPathIsNotCleanedUp(_ value: String) async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let real = t.appending("real")
    try real.createDirectory(FilePermissions.ownerReadWriteExecute)
    let v = t.appending(value)
    try await run(output: v.string + "\n", 
                  env: ["PWD" : v.string],
                  cd: real)
  }
  
  
  @Test func physicalOptionIgnoresPwd() async throws {
    let t = try tmpdir(uuidString())
    defer { rm(t) }
    let real = t.appending("real")
    try real.createDirectory(FilePermissions.ownerReadWriteExecute)
    let link = t.appending("link")
    try link.createSymbolicLink(to: "real")
    
    try await run(output: real.realpath().string + "\n",
                  args: "-P", 
                  env: ["PWD": link.string], cd: link)
    try await run(output: real.realpath().string + "\n", args: "-P", 
                  env: ["PWD" : t.appending("link").string], cd: t.appending("real") )
  }
  
  // MARK: a $PWD that can't be used
  
  /// A $PWD that isn't an absolute path to the working directory is no good: the physical path is used.
  @Test(arguments: [("link", ""), ("link", "real"), ("link", "."), ("link", "/nonexistent"),
                    ("link", "/tmp"), ("link", "/"), ("link", "//"),
                    ("real", "@/sp ace"), ("link", "@/real/sub"), ("link", "@/linksub"),
                    ("real", "@/link/sub"), ("sp ace", "@/ünï")])
  func uselessPwdFallsBackToThePhysicalPath(_ dir: String, _ value: String) async throws {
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
    
    
    let val = value.first == "@" ? t.appending(String(value.dropFirst(2))) : FilePath(value)
    let r = ["link": "real", "linksub": "real/sub"][dir] ?? dir
    try await run(output: t.appending(r).realpath().string+"\n",
                  env: ["PWD": val.string],
                  cd: t.appending(dir) )
  }
  
   /// Paths with "." or ".." in them aren't logical paths, even if they lead to the working directory.
   @Test(arguments: ["real/.", "./real", "real/./", "real/sub/..", "linksub/..", "real/../real", "link/sub/..", "link/."])
   func dotsDisqualifyPwd(_ value: String) async throws {
   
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
   
 
   
     try await run(output: real.realpath().string + "\n", env: ["PWD" : t.appending(value).string ],
                   cd: real)
   }
   

   @Test func unsetPwd() async throws {
     let t = try tmpdir(uuidString())
     defer { rm(t) }
     let real = t.appending("real")
     try real.createDirectory(FilePermissions.ownerReadWriteExecute)
     let link = t.appending("link")
     try link.createSymbolicLink(to: "real")
     try await run(output: real.realpath().string + "\n",
                   cd: link)
   }
   
   @Test func veryLongPwd() async throws {
     let t = try tmpdir(uuidString())
     defer { rm(t) }
     let real = t.appending("real")
     try real.createDirectory(FilePermissions.ownerReadWriteExecute)
     let link = t.appending("link")
     try link.createSymbolicLink(to: "real")

     try await run(output: real.realpath().string + "\n",
                   env: ["PWD" : "/" + String(repeating: "a", count: 5000)], cd: link)
   }
  
   // MARK: options
   
   @Test(arguments: [(["-L"], true), (["-P"], false), (["-LP"], false), (["-PL"], true), (["-L", "-P"], false), (["-P", "-L"], true),
   (["-LL"], true), (["-PP"], false), ([], true)])
   func lastOptionWins(_ args: [String], _ logical: Bool) async throws {

     let t = try tmpdir(uuidString())
     defer { rm(t) }
     let real = t.appending("real")
     try real.createDirectory(FilePermissions.ownerReadWriteExecute)
     let link = t.appending("link")
     try link.createSymbolicLink(to: "real")
     
     let expected = try logical ? link.string : real.realpath().string
     try await run(output: expected + "\n", args: args, env: ["PWD" : link.string], cd: link)
   }
   
  
  @Test(arguments: [["x"], ["-x"], ["-L", "x"], ["-P", "--", "x"], ["-"], ["-LPx"], ["-?"], ["-h"], ["--", "-P"], ["a", "b"]])
  func usageErrors(_ args: [String]) async throws {
    try await run(status: 1, output: "", error: Regex<Substring>(verbatim: Self.usageText), args: args)
  }
  
  
   @Test func doubleDashEndsTheOptions() async throws {
     let t = try tmpdir(uuidString())
     defer { rm(t) }
     let real = t.appending("real")
     try real.createDirectory(FilePermissions.ownerReadWriteExecute)
     let link = t.appending("link")
     try link.createSymbolicLink(to: "real")
     

     try await run(output: real.string + "\n", args: "--", env: ["PWD": real.string], cd: real)
     try await run(output: real.realpath().string + "\n",
                   args: "-P", "--", env: ["PWD": link.string], cd: link)
   }
   
  
   // MARK: a directory that is gone
   
   @Test(arguments: [[String](), ["-P"], ["-L"]])
   func workingDirectoryThatNoLongerExists(_ args: [String]) async throws {
     let t = try tmpdir(uuidString())
     defer { rm(t) }

     let doomed = t.appending("doomed")
     try doomed.makeDirectory(FilePermissions.ownerReadWriteExecute)

     let dd = try doomed.realpath()
     
   let path = try commandPath()
   let script = "rmdir \"$PWD\" && exec \"$0\" \"$@\""
     let result = try await DarwinProcess().run("/bin/sh", args: ["-c", script, path] + args, env: ["PWD" : doomed.string],
                                                cd: dd )
   #expect(result.code == 1)
   #expect(result.data.isEmpty)
     let ds = dd.string
     #expect(result.error == "pwd: \(ds): No such file or directory\n")
   }
}
