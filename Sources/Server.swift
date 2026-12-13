import Foundation
import Network

let tailscaleCLI = { () -> String? in
  ["/opt/homebrew/bin/tailscale", "/usr/local/bin/tailscale", "/Applications/Tailscale.app/Contents/MacOS/Tailscale"]
    .first { FileManager.default.isExecutableFile(atPath: $0) }
}

let runTool = { (args: [String]) -> (status: Int32, out: Data, err: String) in
  let p = Process()
  let out = Pipe(), err = Pipe()
  p.executableURL = URL(fileURLWithPath: args[0])
  p.arguments = Array(args.dropFirst())
  p.standardInput = FileHandle.nullDevice
  p.standardOutput = out
  p.standardError = err
  do { try p.run() } catch { return (-1, Data(), error.localizedDescription) }
  DispatchQueue.global().asyncAfter(deadline: .now() + 15) { if p.isRunning { p.terminate() } }
  let data = out.fileHandleForReading.readDataToEndOfFile()
  let message = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  p.waitUntilExit()
  return (p.terminationStatus, data, message)
}

final class HTTPServer {
  private var listener: NWListener?
  private let respond: (HTTPRequest?) -> Data
  private(set) var failed = false

  init(respond: @escaping (HTTPRequest?) -> Data) { self.respond = respond }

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
      c.send(content: respond(request), completion: .contentProcessed { _ in c.cancel() })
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
  var onDecision: () -> Void = {}
  private(set) var login: String?
  private(set) var host: String?
  private(set) var last: String?
  private var tokens: [String: String] = [:]
  private var checked = Date.distantPast
  private var watcher: DispatchSourceFileSystemObject?
  private lazy var server = HTTPServer { [unowned self] in self.respond($0) }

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
  }

  func tick() {
    if !server.running { server.start() }
    if Date().timeIntervalSince(checked) >= 60 { refresh() }
    scan()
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
    var bytes = [UInt8](repeating: 0, count: 16)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
    let token = bytes.map { String(format: "%02x", $0) }.joined()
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

  private func record(_ r: ApprovalRequest, allowed: Bool, login: String) {
    let line = Data(approvalLogLine(Date(), r, allowed, login).utf8)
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
    last = lastDecisionText(r, allowed, f.string(from: Date()))
    onDecision()
  }

  private func respond(_ request: HTTPRequest?) -> Data {
    guard let request = request else { return httpResponse(400, messagePage("Bad request.")) }
    let header = request.headers["tailscale-user-login"]
    guard identity(header), let login = header else { return httpResponse(403, messagePage("Not allowed.")) }
    let gone = httpResponse(404, messagePage("This request has expired or was already answered."))
    guard let r = route(request.path), ["GET", "POST"].contains(request.method), !answered(r.id),
          let found = load(r.id), found.expires > Date(), let token = token(r.id) else { return gone }
    if request.method == "GET" {
      return httpResponse(200, approvalPage(found.request, token, found.expires.timeIntervalSinceNow))
    }
    guard (request.headers["content-type"] ?? "").lowercased().hasPrefix("application/x-www-form-urlencoded") else {
      return httpResponse(400, messagePage("Bad request."))
    }
    let form = formValues(request.body)
    guard sameToken(form["token"] ?? "", token) else {
      return httpResponse(403, messagePage("This page is out of date. Open the link from the alert again."))
    }
    guard let decision = form["decision"], ["allow", "deny"].contains(decision) else {
      return httpResponse(400, messagePage("Bad request."))
    }
    let allow = decision == "allow"
    if allow && found.request.blocked { return httpResponse(403, messagePage("Approve this at your Mac.")) }
    write(r.id, allow: allow)
    record(found.request, allowed: allow, login: login)
    return httpResponse(200, donePage)
  }
}
