import Foundation
import Network

let tailscaleCLI = { () -> String? in
  ["/opt/homebrew/bin/tailscale", "/usr/local/bin/tailscale", "/Applications/Tailscale.app/Contents/MacOS/Tailscale"]
    .first { FileManager.default.isExecutableFile(atPath: $0) }
}

func runTool(_ args: [String], input: Data? = nil, environment: [String: String]? = nil, timeout: TimeInterval = 15) -> (status: Int32, out: Data, err: String) {
  let p = Process()
  let out = Pipe(), err = Pipe(), stdin = Pipe()
  p.executableURL = URL(fileURLWithPath: args[0])
  p.arguments = Array(args.dropFirst())
  p.standardInput = input == nil ? FileHandle.nullDevice as Any : stdin
  p.standardOutput = out
  p.standardError = err
  if let environment { p.environment = environment }
  do { try p.run() } catch { return (-1, Data(), error.localizedDescription) }
  DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
  if let input {
    _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    try? stdin.fileHandleForWriting.write(contentsOf: input)
    try? stdin.fileHandleForWriting.close()
  }
  let data = out.fileHandleForReading.readDataToEndOfFile()
  let message = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  p.waitUntilExit()
  return (p.terminationStatus, data, message)
}

let serve = { () -> (status: Int32, out: Data, err: String) in
  guard let cli = tailscaleCLI() else { return (-1, Data(), "Tailscale isn't installed") }
  return runTool([cli, "serve", "--bg", "--https=\(servePort)", "http://127.0.0.1:\(approvalPort)"])
}

let randomHex = { () -> String? in
  var bytes = [UInt8](repeating: 0, count: 16)
  guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
  return bytes.map { String(format: "%02x", $0) }.joined()
}

let reauthScript = { () -> String? in
  [homeDir + "/.local/bin/reauth", homeDir + "/.claude/scripts/reauth"].first { FileManager.default.isExecutableFile(atPath: $0) }
}

let reauthFolder = homeDir + "/Library/Application Support/reauth"

let ownItem = { (path: String, type: mode_t) -> mode_t? in
  var info = stat()
  guard lstat(path, &info) == 0, info.st_mode & S_IFMT == type, info.st_uid == getuid() else { return nil }
  return info.st_mode & 0o777
}

struct SignIn {
  let pid: Int32
  let id: String
  let token: String
  let account: String
  let link: String
  let expires: Date

  var live: Bool { expires > Date() && kill(pid, 0) == 0 }
}

let pendingSignIn = { () -> (pid: Int32, account: String, link: String, expires: Date)? in
  let fm = FileManager.default
  let read = { (name: String, limit: Int) -> String? in
    FileHandle(forReadingAtPath: "\(reauthFolder)/\(name)").map { String(decoding: $0.readData(ofLength: limit), as: UTF8.self) }
  }
  guard ownItem(reauthFolder, S_IFDIR) == 0o700, ownItem(reauthFolder + "/in", S_IFIFO) != nil,
        let pid = read("pid", 32).flatMap({ Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }), pid > 1,
        let modified = (try? fm.attributesOfItem(atPath: reauthFolder + "/pid"))?[.modificationDate] as? Date,
        let account = read("account", 512)?.trimmingCharacters(in: .whitespacesAndNewlines),
        isReauthCommand(String(decoding: runTool(["/bin/ps", "-p", String(pid), "-o", "command="]).out, as: UTF8.self), account),
        let link = read("out", 65536).flatMap(reauthLink) else { return nil }
  return (pid, account, link, modified.addingTimeInterval(reauthTTL))
}

final class HTTPServer {
  private var listener: NWListener?
  private let respond: (HTTPRequest?, @escaping (Data) -> Void) -> Void
  private(set) var failed = false

  init(respond: @escaping (HTTPRequest?, @escaping (Data) -> Void) -> Void) { self.respond = respond }

  var running: Bool { listener != nil }

  func start() {
    guard listener == nil, let port = NWEndpoint.Port(rawValue: approvalPort) else { return }
    let params = NWParameters.tcp
    params.requiredInterfaceType = .loopback
    params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
    guard let l = try? NWListener(using: params) else { failed = true; return }
    l.stateUpdateHandler = { [weak self, weak l] state in
      guard let self, let l, listener === l else { return }
      if case .failed = state { l.cancel(); listener = nil; failed = true }
      if case .ready = state { failed = false }
    }
    l.newConnectionHandler = { [weak self] in self?.serve($0) }
    l.start(queue: .main)
    listener = l
  }

  func stop() {
    listener?.cancel()
    listener = nil
  }

  private func serve(_ c: NWConnection) {
    var buffer = Data()
    var done = false
    let finish = { [respond] (request: HTTPRequest?) in
      guard !done else { return }
      done = true
      respond(request) { c.send(content: $0, completion: .contentProcessed { _ in c.cancel() }) }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { if !done { done = true; c.cancel() } }
    func read() {
      c.receive(minimumIncompleteLength: 1, maximumLength: max(1, maxRequestSize - buffer.count)) { data, _, complete, error in
        guard !done else { return }
        if let data = data { buffer.append(data) }
        if let request = httpRequest(buffer) { return finish(request) }
        if complete || error != nil || buffer.count >= maxRequestSize { return finish(nil) }
        read()
      }
    }
    c.start(queue: .main)
    read()
  }
}

final class Approvals {
  let folder: String
  let log: String
  var onNew: (ApprovalRequest) -> Void = { _ in }
  var onSignIn: (SignIn) -> Void = { _ in }
  var onDecision: () -> Void = {}
  private(set) var login: String?
  private(set) var host: String?
  private(set) var last: String?
  private var tokens: [String: String] = [:]
  private(set) var reauth: String?
  private var signIn: SignIn?
  private var usedPid: Int32?
  private var checked = Date.distantPast
  private var watcher: DispatchSourceFileSystemObject?
  private lazy var server = HTTPServer { [unowned self] in self.respond($0, $1) }

  init(stateDir: String) {
    folder = stateDir + "/requests"
    log = stateDir + "/approvals.log"
  }

  var tailscaleOK: Bool { login != nil }
  var serverOK: Bool { !server.failed }

  func start() {
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
    refresh()
    server.start()
    if watcher == nil {
      let fd = open(folder, O_EVTONLY)
      if fd >= 0 {
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in self?.scan() }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
      }
    }
    scan()
  }

  func stop() {
    server.stop()
    watcher?.cancel()
    watcher = nil
    tokens = [:]
    signIn = nil
  }

  func tick() {
    if !server.running { server.start() }
    if Date().timeIntervalSince(checked) >= 60 { refresh() }
    scan()
    scanSignIn()
  }

  private func scanSignIn() {
    reauth = reauthScript()
    guard reauth != nil, let found = pendingSignIn(), found.expires > Date() else { signIn = nil; return }
    guard signIn?.pid != found.pid, usedPid != found.pid, let id = randomHex(), let token = randomHex() else { return }
    let s = SignIn(pid: found.pid, id: id, token: token, account: found.account, link: found.link, expires: found.expires)
    signIn = s
    onSignIn(s)
  }

  func refresh() {
    checked = Date()
    let found = tailscaleCLI().flatMap { tailscaleSelf(runTool([$0, "status", "--json"]).out) }
    login = found?.login
    host = found?.host
  }

  func denyAll() {
    pending().forEach { write($0, allow: false) }
  }

  private func pending() -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).compactMap { name in
      guard name.hasSuffix(".json") else { return nil }
      let id = String(name.dropLast(5))
      return route("/r/" + id) == nil ? nil : id
    }
  }

  private func answered(_ id: String) -> Bool {
    ["allow", "deny"].contains { FileManager.default.fileExists(atPath: "\(folder)/\(id).\($0)") }
  }

  private func load(_ id: String) -> (request: ApprovalRequest, expires: Date)? {
    let fm = FileManager.default
    let path = "\(folder)/\(id).json"
    guard let attributes = try? fm.attributesOfItem(atPath: path),
          attributes[.type] as? FileAttributeType == .typeRegular,
          let modified = attributes[.modificationDate] as? Date else { return nil }
    let expires = modified.addingTimeInterval(approvalWait)
    guard (attributes[.size] as? Int ?? 0) <= 1_048_576, Date().timeIntervalSince(expires) < 60,
          let data = fm.contents(atPath: path), let request = approvalRequest(id, data) else {
      try? fm.removeItem(atPath: path)
      return nil
    }
    return (request, expires)
  }

  private func token(_ id: String) -> String? {
    if let token = tokens[id] { return token }
    guard let token = randomHex() else { return nil }
    tokens[id] = token
    return token
  }

  func scan() {
    let ids = pending()
    tokens = tokens.filter { ids.contains($0.key) }
    for id in ids where tokens[id] == nil && !answered(id) {
      guard let found = load(id), found.expires > Date(), token(id) != nil else { continue }
      onNew(found.request)
    }
  }

  private func write(_ id: String, allow: Bool) {
    FileManager.default.createFile(atPath: "\(folder)/\(id).\(allow ? "allow" : "deny")", contents: nil, attributes: [.posixPermissions: 0o600])
  }

  private func identity(_ header: String?) -> Bool {
    if identityOK(header, login) { return true }
    guard header != nil, Date().timeIntervalSince(checked) >= 10 else { return false }
    refresh()
    return identityOK(header, login)
  }

  private func record(_ text: String, summary: (String) -> String) {
    let line = Data(text.utf8)
    if !FileManager.default.fileExists(atPath: log) {
      FileManager.default.createFile(atPath: log, contents: nil, attributes: [.posixPermissions: 0o600])
    }
    if let handle = FileHandle(forWritingAtPath: log) {
      handle.seekToEndOfFile()
      handle.write(line)
      handle.closeFile()
    }
    let f = DateFormatter()
    f.timeStyle = .short
    last = summary(f.string(from: Date()))
    onDecision()
  }

  private func respond(_ request: HTTPRequest?, _ reply: @escaping (Data) -> Void) {
    guard let request = request else { return reply(badRequest) }
    let header = request.headers["tailscale-user-login"]
    guard identity(header), let login = header, hostOK(request.headers["host"], host),
          fetchSiteOK(request.headers["sec-fetch-site"]) else { return reply(httpResponse(403, messagePage("Not allowed."))) }
    guard let r = route(request.path), ["GET", "POST"].contains(request.method) else { return reply(gone) }
    if r.family == "s" { return respondSignIn(request, r.id, login, reply) }
    reply(respondApproval(request, r.id, login))
  }

  private let gone = httpResponse(404, messagePage("This request has expired or was already answered."))
  private let badRequest = httpResponse(400, messagePage("Bad request."))
  private let outOfDate = httpResponse(403, messagePage("This page is out of date. Open the link from the alert again."))

  private func form(_ request: HTTPRequest) -> [String: String]? {
    (request.headers["content-type"] ?? "").lowercased().hasPrefix("application/x-www-form-urlencoded") ? formValues(request.body) : nil
  }

  private func respondSignIn(_ request: HTTPRequest, _ id: String, _ login: String, _ reply: @escaping (Data) -> Void) {
    guard let s = signIn, s.id == id, s.live, let script = reauth else { return reply(gone) }
    let page = { (error: String?) in signInPage(s.id, s.account, s.link, s.token, s.expires.timeIntervalSinceNow, error) }
    if request.method == "GET" { return reply(httpResponse(200, page(nil))) }
    guard let values = form(request) else { return reply(badRequest) }
    guard sameToken(values["token"] ?? "", s.token) else { return reply(outOfDate) }
    guard let code = values["code"], isSignInCode(code) else {
      return reply(httpResponse(400, page("That doesn't look like a Google sign-in code.")))
    }
    signIn = nil
    usedPid = s.pid
    let input = Data((code + "\n").utf8)
    let environment = ["HOME": homeDir, "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
                       "LANG": ProcessInfo.processInfo.environment["LANG"] ?? "en_US.UTF-8"]
    DispatchQueue.global().async { [weak self] in
      let result = runTool([script, "finish", "--from-app"], input: input, environment: environment, timeout: 90)
      let ok = result.status == 0 && String(decoding: result.out, as: UTF8.self).contains("Signed in: ")
      DispatchQueue.main.async {
        self?.record(signInLogLine(Date(), s.account, ok, login)) { signInLastText(s.account, ok, $0) }
        reply(httpResponse(200, signInResultPage(s.account, ok, result.err)))
      }
    }
  }

  private func respondApproval(_ request: HTTPRequest, _ id: String, _ login: String) -> Data {
    guard !answered(id),
          let found = load(id), found.expires > Date(), let token = token(id) else { return gone }
    if request.method == "GET" {
      return httpResponse(200, approvalPage(found.request, token, found.expires.timeIntervalSinceNow))
    }
    guard let values = form(request) else { return badRequest }
    guard sameToken(values["token"] ?? "", token) else { return outOfDate }
    guard let decision = values["decision"], ["allow", "deny"].contains(decision) else { return badRequest }
    let allow = decision == "allow"
    if allow && found.request.blocked { return httpResponse(403, messagePage("Approve this at your Mac.")) }
    write(id, allow: allow)
    record(approvalLogLine(Date(), found.request, allow, login)) { lastDecisionText(found.request, allow, $0) }
    return httpResponse(200, donePage)
  }
}
