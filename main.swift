import Cocoa
import ServiceManagement
import UserNotifications

enum Setup {
  static let home = FileManager.default.homeDirectoryForCurrentUser
  static let userApps = home.appendingPathComponent("Applications")
  static let path =
    [home.path + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
    + ((try? FileManager.default.contentsOfDirectory(atPath: home.path + "/.nvm/versions/node"))
    ?? []).sorted { $0.localizedStandardCompare($1) == .orderedDescending }.map {
      home.path + "/.nvm/versions/node/" + $0 + "/bin"
    }
  static func locate() -> String? {
    var candidates = path.map { $0 + "/codex" }
    for base in ["/Applications", userApps.path] {
      for app in ["Codex", "ChatGPT"] {
        let root = base + "/" + app + ".app/Contents/Resources/"
        candidates += [
          root + "codex", root + "codex-cli/CodexCLI.app/Contents/MacOS/codex",
          root + "codex-cli/bin/codex",
        ]
      }
    }
    return candidates.first {
      FileManager.default.isExecutableFile(atPath: $0)
        && (try? URL(fileURLWithPath: $0).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile)
          == true
        || (FileManager.default.isExecutableFile(atPath: $0)
          && (try? FileManager.default.destinationOfSymbolicLink(atPath: $0)) != nil)
    }
  }
  static func message(_ title: String, _ text: String, _ action: String? = nil) -> Bool {
    let a = NSAlert()
    a.messageText = title
    a.informativeText = text
    a.addButton(withTitle: action ?? "OK")
    if action != nil { a.addButton(withTitle: "Annuler") }
    NSApp.activate(ignoringOtherApps: true)
    return a.runModal() == .alertFirstButtonReturn
  }
  static func installIfNeeded() -> Bool {
    let src = Bundle.main.bundleURL
    guard src.path.hasPrefix("/Volumes/") || src.path.contains("/AppTranslocation/") else {
      return false
    }
    let target = userApps.appendingPathComponent("Quota.app")
    let fm = FileManager.default
    if fm.fileExists(atPath: target.path) {
      _ = message(
        "Quota est déjà installé",
        "Quitte Quota puis remplace l’application dans ton dossier Applications si tu souhaites la mettre à jour."
      )
      NSWorkspace.shared.activateFileViewerSelecting([target])
      NSApp.terminate(nil)
      return true
    }
    guard
      message(
        "Installer Quota ?",
        "Quota sera copié dans tes Applications et démarrera à l’ouverture de ta session. Il lira ton quota via Codex et consultera chatgptresets.com toutes les deux heures.",
        "Installer")
    else {
      NSApp.terminate(nil)
      return true
    }
    do {
      try fm.createDirectory(at: userApps, withIntermediateDirectories: true)
      try fm.copyItem(at: src, to: target)
      let config = NSWorkspace.OpenConfiguration()
      config.createsNewApplicationInstance = true
      NSWorkspace.shared.openApplication(at: target, configuration: config) { _, error in
        DispatchQueue.main.async {
          if let error {
            _ = message("Ouvre Quota dans tes Applications", error.localizedDescription)
          }
          NSApp.terminate(nil)
        }
      }
    } catch {
      _ = message("Installation impossible", error.localizedDescription)
      NSApp.terminate(nil)
    }
    return true
  }
  static func loginItem() {
    let prefs = UserDefaults.standard
    guard !prefs.bool(forKey: "loginConfigured"),
      !FileManager.default.fileExists(
        atPath: home.path + "/Library/LaunchAgents/fr.michaelguez.QuotaCodex.plist")
    else { return }
    let service = SMAppService.mainApp
    if service.status == .notRegistered { try? service.register() }
    if service.status != .enabled {
      if message(
        "Démarrage à autoriser",
        "Autorise Quota dans les éléments d’ouverture de session de macOS pour le retrouver à chaque démarrage.",
        "Ouvrir les réglages")
      {
        SMAppService.openSystemSettingsLoginItems()
      }
    }
    prefs.set(true, forKey: "loginConfigured")
  }
}

func dayLabel(_ date: Date, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> String
{
  if calendar.isDate(date, inSameDayAs: now) { return "Aujourd’hui" }
  if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
    calendar.isDate(date, inSameDayAs: tomorrow)
  {
    return "Demain"
  }
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "fr_FR")
  formatter.timeZone = calendar.timeZone
  formatter.dateFormat = "EEE d MMM"
  return formatter.string(from: date)
}

enum Announcement: Equatable {
  case loading, unavailable, none
  case scheduled(Date)
  static func parse(_ html: String) -> Announcement {
    guard let start = html.range(of: "id=\"reset-status\""),
      let section = html[start.upperBound...].components(separatedBy: "</section>").first,
      let tag = section.firstIndex(of: ">"),
      let end = section.range(of: "</h1>")
    else { return .unavailable }
    let status = section[section.index(after: tag)..<end.lowerBound].trimmingCharacters(
      in: .whitespacesAndNewlines.union(.punctuationCharacters)
    ).lowercased()
    if status == "non" { return .none }
    guard status == "oui", let time = section.range(of: "<time dateTime=\""),
      let raw = section[time.upperBound...].split(separator: "\"").first
    else { return .unavailable }
    let iso = ISO8601DateFormatter()
    if raw.contains(".") { iso.formatOptions.insert(.withFractionalSeconds) }
    guard let date = iso.date(from: String(raw)) else { return .unavailable }
    return .scheduled(date)
  }
}
struct ResetHistory {
  let prefs: UserDefaults
  let key = "observedResetTimes"
  func candidate(_ status: Announcement, now: Date = Date()) -> Date? {
    switch status {
    case .unavailable, .loading: return nil
    case .none:
      if prefs.object(forKey: key) == nil { prefs.set([Double](), forKey: key) }
      return nil
    case .scheduled(let date):
      guard prefs.object(forKey: key) != nil else {
        remember(date)
        return nil
      }
      let known = prefs.array(forKey: key) as? [Double] ?? []
      return date > now && !known.contains(date.timeIntervalSince1970) ? date : nil
    }
  }
  func remember(_ date: Date) {
    let known = prefs.array(forKey: key) as? [Double] ?? []
    prefs.set(Array(known.suffix(31)) + [date.timeIntervalSince1970], forKey: key)
  }
}

final class Alerts: NSObject, UNUserNotificationCenterDelegate {
  let center = UNUserNotificationCenter.current()
  let history = ResetHistory(prefs: .standard)
  var pending = Set<Date>()
  var banner: NSPanel?
  func start() {
    center.delegate = self
    center.requestAuthorization(options: [.alert, .sound]) { _, _ in self.readSettings() }
    readSettings()
  }
  func readSettings() {
    center.getNotificationSettings { settings in
      UserDefaults.standard.set(
        settings.authorizationStatus.rawValue, forKey: "notificationPermission")
    }
  }
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }
  func observe(_ status: Announcement) {
    guard let date = history.candidate(status), pending.insert(date).inserted else { return }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "fr_FR")
    formatter.dateFormat = "EEEE d MMMM 'à' HH'h'mm"
    let content = UNMutableNotificationContent()
    content.title = "Nouveau reset Codex annoncé"
    content.body = "Prévu le " + formatter.string(from: date) + " selon ChatGPT Resets."
    content.sound = .default
    let request = UNNotificationRequest(
      identifier: "reset-\(date.timeIntervalSince1970)", content: content, trigger: nil)
    center.getNotificationSettings { settings in
      let finish: (Error?) -> Void = { error in
        DispatchQueue.main.async {
          if error != nil && date > Date() { self.showFallback(content.title, content.body) }
          self.history.remember(date)
          self.pending.remove(date)
        }
      }
      if settings.authorizationStatus == .authorized && settings.alertSetting == .enabled {
        self.center.add(request, withCompletionHandler: finish)
      } else {
        finish(CocoaError(.userCancelled))
      }
    }
  }
  func showFallback(_ title: String, _ message: String) {
    guard let screen = NSScreen.main else { return }
    banner?.orderOut(nil)
    let box = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 350, height: 98),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    box.backgroundColor = .clear
    box.isOpaque = false
    box.level = .popUpMenu
    box.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    box.hidesOnDeactivate = false
    let view = box.contentView!
    view.wantsLayer = true
    view.layer?.cornerRadius = 16
    view.layer?.backgroundColor = NSColor(white: 0.11, alpha: 1).cgColor
    let header = NSTextField(labelWithString: title)
    header.font = .boldSystemFont(ofSize: 16)
    header.frame = NSRect(x: 18, y: 59, width: 316, height: 24)
    let text = NSTextField(wrappingLabelWithString: message)
    text.frame = NSRect(x: 18, y: 10, width: 316, height: 46)
    for label in [header, text] {
      label.textColor = .white
      view.addSubview(label)
    }
    box.setFrameTopLeftPoint(
      NSPoint(x: screen.visibleFrame.maxX - 364, y: screen.visibleFrame.maxY - 12))
    banner = box
    box.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline: .now() + 12) { box.orderOut(nil) }
  }
}

final class ResetWatch {
  var observed: (Announcement) -> Void = { _ in }
  var status = Announcement.loading
  var next = Date.distantPast
  var busy = false
  let session = URLSession(configuration: .ephemeral)
  func check() {
    guard !busy, Date() >= next else { return }
    busy = true
    let request = URLRequest(
      url: URL(string: "https://chatgptresets.com/fr")!, cachePolicy: .reloadIgnoringLocalCacheData,
      timeoutInterval: 15)
    session.dataTask(with: request) { data, response, _ in
      var value = Announcement.unavailable
      if (response as? HTTPURLResponse)?.statusCode == 200,
        response?.url?.host == "chatgptresets.com",
        let data, let html = String(data: data, encoding: .utf8)
      {
        value = Announcement.parse(html)
      }
      let result = value
      DispatchQueue.main.async {
        self.status = result
        self.observed(result)
        self.next = Date().addingTimeInterval(7200)
        self.busy = false
      }
    }.resume()
  }
}

struct Reading {
  let percent: Int
  let reset: Date
  let date = Date()
  init?(_ data: Data) {
    guard let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let result = msg["result"] as? [String: Any],
      let limits = result["rateLimits"] as? [String: Any]
    else { return nil }
    for key in ["primary", "secondary"] {
      guard let item = limits[key] as? [String: Any], item["windowDurationMins"] as? Int == 10080,
        let used = item["usedPercent"] as? Double, (0...100).contains(used),
        let time = item["resetsAt"] as? Double
      else { continue }
      percent = Int((100 - used).rounded())
      reset = Date(timeIntervalSince1970: time)
      return
    }
    return nil
  }
}

final class Client {
  var process: Process?
  var input: Pipe?
  var buffer = Data()
  var serial = 1
  var pending: Int?
  var report: (Reading?) -> Void = { _ in }
  func stop() {
    pending = nil
    input?.fileHandleForWriting.closeFile()
    input = nil
    if let p = process, p.isRunning { p.terminate() }
    process = nil
    buffer.removeAll()
  }
  func start() throws {
    let p = Process()
    let out = Pipe()
    let writer = Pipe()
    guard let executable = Setup.locate() else { throw CocoaError(.fileNoSuchFile) }
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = Setup.path.joined(separator: ":")
    p.environment = env
    p.currentDirectoryURL = FileManager.default.temporaryDirectory
    p.executableURL = URL(fileURLWithPath: executable)
    p.arguments = ["app-server"]
    p.standardInput = writer
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    try p.run()
    process = p
    input = writer
    DispatchQueue.global(qos: .utility).async { [weak self] in
      while true {
        let chunk = out.fileHandleForReading.availableData
        DispatchQueue.main.async {
          guard let client = self, client.process === p else { return }
          if chunk.isEmpty {
            client.stop()
            client.report(nil)
          } else {
            client.receive(chunk)
          }
        }
        if chunk.isEmpty { break }
      }
    }
    try send(
      #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"quota_mac","version":"1.0"}}}"#
    )
    try send(#"{"jsonrpc":"2.0","method":"initialized"}"#)
  }
  func send(_ line: String) throws {
    try input?.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
  }
  func receive(_ chunk: Data) {
    buffer.append(chunk)
    while let end = buffer.firstIndex(of: 10) {
      let line = Data(buffer[..<end])
      buffer.removeSubrange(...end)
      guard let id = pending,
        let msg = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
        msg["id"] as? Int == id
      else { continue }
      pending = nil
      let value = Reading(line)
      if value == nil { stop() }
      report(value)
    }
  }
  func refresh() {
    guard pending == nil else { return }
    do {
      if process == nil { try start() }
      serial += 1
      let id = serial
      pending = id
      try send(#"{"jsonrpc":"2.0","id":\#(id),"method":"account/rateLimits/read","params":null}"#)
      DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
        guard let c = self, c.pending == id else { return }
        c.stop()
        c.report(nil)
      }
    } catch {
      stop()
      report(nil)
    }
  }
}

final class Widget: NSObject, NSApplicationDelegate {
  let alerts = Alerts()
  let watch = ResetWatch()
  let announcement = NSTextField(labelWithString: ""), countdown = NSTextField(labelWithString: "")
  let client = Client()
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  let panel = NSPanel(
    contentRect: NSRect(x: 0, y: 0, width: 288, height: 306),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  let card = NSView()
  var scheduledDay = NSTextField(), scheduledHour = NSTextField(), weeklyHour = NSTextField()
  let bar = NSView(), fill = NSView()
  var number = NSTextField(), detail = NSTextField(), sync = NSTextField()
  var last: Reading?
  var failed = false
  var signingIn: Process?
  let help = NSButton(title: "Configurer Codex", target: nil, action: nil)
  @objc func configure() {
    guard let executable = Setup.locate() else {
      NSWorkspace.shared.open(URL(string: "https://developers.openai.com/codex/cli/")!)
      return
    }
    guard signingIn == nil,
      Setup.message(
        "Connexion à Codex",
        "Si tu es déjà connecté, vérifie que ton compte propose un quota hebdomadaire. Tu peux aussi ouvrir la connexion officielle Codex dans ton navigateur.",
        "Se connecter")
    else { return }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: executable)
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = Setup.path.joined(separator: ":")
    p.environment = env
    p.arguments = ["login"]
    p.currentDirectoryURL = Setup.home
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    p.terminationHandler = { process in
      DispatchQueue.main.async {
        self.signingIn = nil
        self.client.stop()
        self.poll()
        if process.terminationStatus != 0 {
          _ = Setup.message(
            "Connexion interrompue", "Ouvre Codex, connecte-toi puis actualise Quota.")
        }
      }
    }
    do {
      try p.run()
      signingIn = p
    } catch { _ = Setup.message("Connexion impossible", error.localizedDescription) }
  }
  var next = Date.distantPast
  func label(_ text: String, _ y: Int, _ size: CGFloat, _ weight: NSFont.Weight = .regular)
    -> NSTextField
  {
    let field = NSTextField(labelWithString: text)
    field.frame = NSRect(x: 18, y: y, width: 254, height: Int(size * 1.35) + 2)
    field.font = .systemFont(ofSize: size, weight: weight)
    card.addSubview(field)
    return field
  }
  func button(_ icon: String, _ x: Int, _ y: Int, _ tip: String, _ action: Selector) {
    let b = NSButton(
      image: NSImage(systemSymbolName: icon, accessibilityDescription: tip)!, target: self,
      action: action)
    b.isBordered = false
    b.frame = NSRect(x: x, y: y, width: 26, height: 26)
    b.toolTip = tip
    card.addSubview(b)
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    signal(SIGPIPE, SIG_IGN)
    if Setup.installIfNeeded() { return }
    Setup.loginItem()
    alerts.start()
    watch.observed = alerts.observe
    let b = item.button!
    b.target = self
    b.action = #selector(toggle)
    b.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    b.image = NSImage(
      systemSymbolName: "chevron.left.forwardslash.chevron.right", accessibilityDescription: "Codex"
    )
    b.imagePosition = .imageLeading
    panel.level = .floating
    panel.isMovableByWindowBackground = true
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = true
    panel.isReleasedWhenClosed = false
    card.frame = panel.contentView!.bounds
    card.appearance = NSAppearance(named: .darkAqua)

    card.wantsLayer = true
    card.layer?.backgroundColor = NSColor(srgbRed: 0.09, green: 0.10, blue: 0.13, alpha: 1).cgColor
    card.layer?.cornerRadius = 18
    card.layer?.masksToBounds = true
    panel.contentView = card
    _ = label("Codex  ·  Semaine", 139, 13, .semibold)
    number = label("—", 82, 38, .bold)
    _ = label("restants", 92, 15, .medium).also {
      $0.frame.origin.x = 143
      $0.frame.size.width = 120
    }
    for v in [bar, fill] {
      v.wantsLayer = true
      v.layer?.cornerRadius = 4
    }
    bar.frame = NSRect(x: 18, y: 81, width: 252, height: 8)
    bar.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
    card.addSubview(bar)
    bar.addSubview(fill)
    detail = label("Lecture du quota…", 34, 18, .semibold)
    sync = label("", 9, 12)
    sync.textColor = .secondaryLabelColor
    sync.frame.size.width = 218
    button("xmark.circle.fill", 250, 136, "Masquer le panneau", #selector(toggle))
    button("power", 220, 136, "Quitter Quota", #selector(quit))
    button("arrow.clockwise", 249, 6, "Actualiser", #selector(refresh))
    for v in card.subviews { v.frame.origin.y += 130 }
    _ = label("Reset hebdomadaire", 186, 12, .medium)
    weeklyHour = label("", 162, 21, .bold)
    weeklyHour.alignment = .right
    let line = NSBox(frame: NSRect(x: 18, y: 131, width: 252, height: 1))
    line.boxType = .separator
    card.addSubview(line)
    announcement.frame = NSRect(x: 18, y: 98, width: 254, height: 22)
    announcement.font = .systemFont(ofSize: 14, weight: .medium)
    scheduledDay = label("", 64, 20, .semibold)
    scheduledHour = label("", 60, 27, .bold)
    scheduledHour.alignment = .right
    countdown.frame = NSRect(x: 18, y: 13, width: 254, height: 40)
    countdown.font = .monospacedDigitSystemFont(ofSize: 28, weight: .semibold)
    card.addSubview(announcement)
    card.addSubview(countdown)
    button("arrow.up.right.square", 248, 96, "Voir ChatGPT Resets", #selector(source))
    for v in card.subviews {
      (v as? NSTextField)?.textColor = .white
      (v as? NSButton)?.contentTintColor = .white
    }
    help.target = self
    help.action = #selector(configure)
    help.frame = NSRect(x: 14, y: 135, width: 222, height: 30)
    help.isHidden = true
    card.addSubview(help)
    if let screen = b.window?.screen ?? NSScreen.main {
      let f = screen.visibleFrame
      panel.setFrameTopLeftPoint(NSPoint(x: f.maxX - 302, y: f.maxY - 12))
    }
    panel.setFrameAutosaveName("QuotaPositionV3")
    if UserDefaults.standard.object(forKey: "visible") as? Bool ?? true {
      panel.orderFrontRegardless()
    }
    client.report = { [weak self] value in
      guard let s = self else { return }
      if let value { s.last = value }
      s.help.title = Setup.locate() == nil ? "Installer Codex" : "Connexion à Codex"
      s.help.isHidden = value != nil
      s.sync.isHidden = value == nil
      s.failed = value == nil
      s.render()
    }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(poll), name: NSWorkspace.didWakeNotification, object: nil)
    refresh()
    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
      guard let s = self else { return }
      if Date() >= s.next { s.poll() }
      s.render()
    }
    RunLoop.main.add(timer, forMode: .common)
  }
  func render() {
    let valid = last.flatMap { $0.reset > Date() ? $0 : nil }
    let stale = failed || (last.map { Date().timeIntervalSince($0.date) > 75 } ?? false)
    let str = valid.map { "\($0.percent)%" } ?? "—"
    item.button?.title = " " + str + (stale ? " !" : "")
    number.stringValue = str
    let n = valid?.percent ?? 0
    fill.frame = NSRect(x: 0, y: 0, width: 252 * CGFloat(n) / 100, height: 8)
    fill.layer?.backgroundColor =
      (stale ? NSColor.systemGray : n <= 10 ? .systemRed : n <= 25 ? .systemOrange : .systemTeal)
      .cgColor
    let f = DateFormatter()
    f.locale = Locale(identifier: "fr_FR")
    detail.stringValue =
      valid.map { dayLabel($0.reset) } ?? (failed ? "Quota indisponible" : "Lecture du quota…")
    f.dateFormat = "HH:mm"
    weeklyHour.stringValue = valid.map { f.string(from: $0.reset) } ?? ""
    f.dateFormat = stale ? "dd/MM à HH:mm" : "HH:mm:ss"
    sync.stringValue =
      last.map { (stale ? "Dernière lecture le " : "Actualisé à ") + f.string(from: $0.date) }
      ?? (failed ? "Vérifie ta connexion à Codex" : "Connexion à Codex…")
    item.button?.toolTip =
      "Codex · Quota hebdomadaire restant\n" + detail.stringValue + " " + weeklyHour.stringValue
      + "\n" + sync.stringValue
    countdown.stringValue = ""
    scheduledDay.stringValue = ""
    scheduledHour.stringValue = ""
    switch watch.status {
    case .loading: announcement.stringValue = "Recherche d’un reset…"
    case .unavailable: announcement.stringValue = "Annonce indisponible"
    case .none: announcement.stringValue = "Aucun reset annoncé"
    case .scheduled(let date):
      let seconds = Int(ceil(date.timeIntervalSinceNow))
      if seconds > 0 {
        announcement.stringValue = "Reset annoncé"
        scheduledDay.stringValue = dayLabel(date)
        f.dateFormat = "HH:mm"
        scheduledHour.stringValue = f.string(from: date)
        countdown.stringValue = String(
          format: "Dans %02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        item.button?.title.append(" ↻")
      } else {
        announcement.stringValue = "Heure du reset passée"
      }
    }
    let info = [announcement, scheduledDay, scheduledHour, countdown].map { $0.stringValue }.joined(
      separator: " ")
    item.button?.toolTip?.append("\n" + info)
  }
  @objc func source() { NSWorkspace.shared.open(URL(string: "https://chatgptresets.com/fr#list")!) }
  @objc func refresh() {
    watch.next = .distantPast
    poll()
  }
  @objc func poll() {
    watch.check()
    next = Date().addingTimeInterval(30)
    client.refresh()
    render()
  }
  @objc func toggle() {
    if panel.isVisible {
      panel.orderOut(nil)
    } else {
      panel.orderFrontRegardless()
      poll()
    }
    UserDefaults.standard.set(panel.isVisible, forKey: "visible")
  }
  @objc func quit() { NSApp.terminate(nil) }
  func applicationWillTerminate(_ notification: Notification) {
    signingIn?.terminate()
    client.stop()
  }
}
extension NSTextField {
  func also(_ block: (NSTextField) -> Void) -> NSTextField {
    block(self)
    return self
  }
}
if CommandLine.arguments.contains("--test") {
  let c = Client()
  var count = 0
  c.report = { value in
    guard let value else { exit(1) }
    print(value.percent, value.reset)
    count += 1
    if count == 2 {
      c.stop()
      exit(0)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { c.refresh() }
  }
  c.refresh()
  dispatchMain()
}
if CommandLine.arguments.contains("--self-test") {
  selfTest()
  exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let widget = Widget()
app.delegate = widget
app.run()
