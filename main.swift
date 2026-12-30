import Cocoa
import ServiceManagement
import Sparkle
import UserNotifications

// Use the primary macOS language, including regional variants such as fr-CA.
func usesFrench(_ language: String) -> Bool {
  Locale(identifier: language).language.languageCode?.identifier == "fr"
}
let french = usesFrench(Locale.preferredLanguages.first ?? "en")
func tr(_ english: String, _ français: String) -> String { french ? français : english }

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
    if action != nil { a.addButton(withTitle: tr("Cancel", "Annuler")) }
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
        tr("Quota is already installed", "Quota est déjà installé"),
        tr(
          "To update Quota, quit the app and replace the copy in your Applications folder.",
          "Quitte Quota puis remplace l’application dans ton dossier Applications si tu souhaites la mettre à jour."
        )
      )
      NSWorkspace.shared.activateFileViewerSelecting([target])
      NSApp.terminate(nil)
      return true
    }
    guard
      message(
        tr("Install Quota?", "Installer Quota ?"),
        tr(
          "Quota will be copied to your Applications folder and open at login. It will read your usage via Codex and check chatgptresets.com every two hours.",
          "Quota sera copié dans tes Applications et démarrera à l’ouverture de ta session. Il lira ton quota via Codex et consultera chatgptresets.com toutes les deux heures."
        ),
        tr("Install", "Installer"))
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
            _ = message(
              tr("Open Quota in your Applications folder", "Ouvre Quota dans tes Applications"),
              error.localizedDescription)
          }
          NSApp.terminate(nil)
        }
      }
    } catch {
      _ = message(tr("Installation failed", "Installation impossible"), error.localizedDescription)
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
        tr("Allow Quota to open at login", "Démarrage à autoriser"),
        tr(
          "Enable Quota in Login Items in System Settings to start it automatically when you sign in.",
          "Autorise Quota dans les éléments d’ouverture de session de macOS pour le retrouver à chaque démarrage."
        ),
        tr("Open Settings", "Ouvrir les réglages"))
      {
        SMAppService.openSystemSettingsLoginItems()
      }
    }
    prefs.set(true, forKey: "loginConfigured")
  }
}

func dayLabel(_ date: Date, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> String
{
  if calendar.isDate(date, inSameDayAs: now) { return tr("Today", "Aujourd’hui") }
  if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
    calendar.isDate(date, inSameDayAs: tomorrow)
  {
    return tr("Tomorrow", "Demain")
  }
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: tr("en_US_POSIX", "fr_FR"))
  formatter.timeZone = calendar.timeZone
  formatter.dateFormat = tr("EEE, MMM d", "EEE d MMM")
  return formatter.string(from: date)
}

enum Announcement: Equatable {
  case loading, unavailable, none
  case scheduled(Date)
  static func lastReported(_ html: String) -> Date? {
    let normalized = html.replacingOccurrences(of: #"\""#, with: "\"")
    guard let start = normalized.range(of: "\"lastResetAt\":\""),
      let raw = normalized[start.upperBound...].split(separator: "\"").first
    else { return nil }
    let iso = ISO8601DateFormatter()
    if raw.contains(".") { iso.formatOptions.insert(.withFractionalSeconds) }
    return iso.date(from: String(raw))
  }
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
    formatter.locale = Locale(identifier: tr("en_US_POSIX", "fr_FR"))
    formatter.timeZone = .autoupdatingCurrent
    formatter.dateFormat = tr("EEEE, MMMM d 'at' HH:mm", "EEEE d MMMM 'à' HH'h'mm")
    let content = UNMutableNotificationContent()
    content.title = tr("New Codex reset announced", "Nouveau reset Codex annoncé")
    content.body =
      tr("Estimated for ", "Horaire indicatif le ") + formatter.string(from: date)
      + tr(" according to ChatGPT Resets.", " selon ChatGPT Resets.")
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
  var reported: Date?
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
      var event: Date?
      if (response as? HTTPURLResponse)?.statusCode == 200,
        response?.url?.host == "chatgptresets.com",
        let data, let html = String(data: data, encoding: .utf8)
      {
        value = Announcement.parse(html)
        event = Announcement.lastReported(html)
      }
      let result = value
      let reported = event
      DispatchQueue.main.async {
        self.status = result
        self.reported = reported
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

final class HeightGrip: NSView {
  var resize: ((CGFloat) -> Void)?
  var toggle: (() -> Void)?
  private var start: CGFloat = 0
  private var height: CGFloat = 0
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  private func screenY(_ event: NSEvent) -> CGFloat {
    window?.convertPoint(toScreen: event.locationInWindow).y ?? NSEvent.mouseLocation.y
  }
  override var mouseDownCanMoveWindow: Bool { false }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeUpDown) }
  override func mouseDown(with event: NSEvent) {
    start = screenY(event)
    height = window?.frame.height ?? 306
    if event.clickCount == 2 { toggle?() }
  }
  override func mouseDragged(with event: NSEvent) {
    resize?(height + start - screenY(event))
  }
  override func mouseUp(with event: NSEvent) {
    if event.clickCount == 1 && abs(screenY(event) - start) > 2 {
      resize?(height + start - screenY(event))
    }
  }
  override func draw(_ dirtyRect: NSRect) {
    NSColor(white: 1, alpha: 0.55).setFill()
    NSBezierPath(
      roundedRect: NSRect(x: bounds.midX - 21, y: 6, width: 42, height: 3), xRadius: 1.5,
      yRadius: 1.5
    ).fill()
  }
}

final class Widget: NSObject, NSApplicationDelegate {
  let grip = HeightGrip()
  private var updates: SPUStandardUpdaterController?
  private let updateButton = NSButton()
  @objc private func checkForUpdates(_ sender: Any?) {
    NSApp.activate(ignoringOtherApps: true)
    updates?.checkForUpdates(sender)
  }
  let sizeButton = NSButton()
  var heading = NSTextField(), rest = NSTextField(), week = NSTextField()
  let separator = NSBox()
  var controls: [NSButton] = []
  var wanted: CGFloat = 230
  var isScheduled = false
  @objc func changeHeight() { resizePanel(wanted <= 175 ? 306 : 144) }
  func resizePanel(_ height: CGFloat) {
    wanted = max(144, min(height.rounded(), 306))
    UserDefaults.standard.set(Double(wanted), forKey: "widgetHeight")
    arrange()
  }
  func arrange() {
    let h = max(wanted, isScheduled ? 178 : 144)
    let top = panel.frame.maxY
    var y = top - h
    if let area = panel.screen?.visibleFrame { y = max(area.minY, min(y, area.maxY - h)) }
    panel.setFrame(NSRect(x: panel.frame.minX, y: y, width: 288, height: h), display: true)
    let compact = h < 224
    let extra: CGFloat = isScheduled ? (compact ? 30 : 41) : 0
    let space = h - extra
    func place(_ v: NSView, _ x: CGFloat, _ down: CGFloat, _ w: CGFloat, _ ht: CGFloat) {
      v.frame = NSRect(x: x, y: h - down - ht, width: w, height: ht)
    }
    let small = wanted <= 175
    let hint =
      small ? tr("Expand panel", "Agrandir le panneau") : tr("Shrink panel", "Réduire le panneau")
    sizeButton.image = NSImage(
      systemSymbolName: small ? "arrow.up.and.down" : "arrow.down.to.line",
      accessibilityDescription: hint)
    sizeButton.toolTip = hint
    place(sizeButton, 190, 7, 26, 26)
    place(controls[0], 250, 7, 26, 26)
    place(controls[1], 220, 7, 26, 26)
    place(updateButton, 160, 7, 26, 26)
    place(heading, 15, 11, 143, 20)
    place(grip, 8, h - 16, 272, 16)
    rest.isHidden = compact
    sync.isHidden = compact || failed
    separator.isHidden = compact
    help.isHidden = !failed
    controls[2].isHidden = compact
    number.font = .systemFont(ofSize: compact ? 26 : 38, weight: .bold)
    detail.font = .systemFont(ofSize: compact ? 15 : 18, weight: .semibold)
    weeklyHour.font = .monospacedDigitSystemFont(ofSize: compact ? 16 : 21, weight: .bold)
    scheduledDay.font = .systemFont(ofSize: compact ? 15 : 18, weight: .semibold)
    scheduledHour.font = .monospacedDigitSystemFont(ofSize: compact ? 16 : 21, weight: .bold)
    countdown.font = .monospacedDigitSystemFont(ofSize: compact ? 18 : 24, weight: .semibold)
    if compact {
      let gap = (space - 144) / 4
      place(number, 15, 32, 90, 35)
      place(week, 112, 32, 160, 17)
      place(detail, 112, 47, 105, 22)
      place(weeklyHour, 215, 46, 57, 23)
      place(bar, 18, 70 + gap, 252, 6)
      place(announcement, 15, 81 + gap * 2, 234, 20)
      place(controls[3], 249, 78 + gap * 2, 24, 24)
      place(scheduledDay, 15, 103 + gap * 3, 170, 23)
      place(scheduledHour, 185, 102 + gap * 3, 87, 24)
      place(help, 100, 34, 175, 31)
      place(countdown, 15, h - 44, 258, 26)
    } else {
      let gap = (space - 224) / 6
      place(number, 15, 30, 123, 51)
      place(rest, 140, 51, 124, 23)
      place(bar, 18, 80 + gap, 252, 7)
      place(week, 15, 92 + 2 * gap, 256, 18)
      place(detail, 15, 109 + 2 * gap, 180, 26)
      place(weeklyHour, 190, 106 + 2 * gap, 82, 30)
      place(sync, 15, 134 + 3 * gap, 224, 18)
      place(help, 14, 129 + 3 * gap, 222, 30)
      place(controls[2], 249, 128 + 3 * gap, 26, 26)
      place(separator, 18, 155 + 4 * gap, 252, 1)
      place(announcement, 15, 161 + 5 * gap, 230, 21)
      place(controls[3], 249, 158 + 5 * gap, 26, 26)
      place(scheduledDay, 15, 182 + 6 * gap, 170, 26)
      place(scheduledHour, 185, 179 + 6 * gap, 87, 30)
      place(countdown, 15, h - 52, 258, 34)
    }
    week.isHidden = failed && compact
    detail.isHidden = failed && compact
    weeklyHour.isHidden = failed && compact
    if failed && compact { place(number, 15, 32, 77, 35) }
    fill.frame.size.height = bar.bounds.height
  }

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
  let help = NSButton(title: tr("Set up Codex", "Configurer Codex"), target: nil, action: nil)
  @objc func configure() {
    guard let executable = Setup.locate() else {
      NSWorkspace.shared.open(URL(string: "https://developers.openai.com/codex/cli/")!)
      return
    }
    guard signingIn == nil,
      Setup.message(
        tr("Sign in to Codex", "Connexion à Codex"),
        tr(
          "If you’re already signed in, check that your account has a weekly limit. You can also sign in to Codex in your browser.",
          "Si tu es déjà connecté, vérifie que ton compte propose un quota hebdomadaire. Tu peux aussi ouvrir la connexion officielle Codex dans ton navigateur."
        ),
        tr("Sign in", "Se connecter"))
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
            tr("Sign-in interrupted", "Connexion interrompue"),
            tr(
              "Open Codex, sign in, then refresh Quota.",
              "Ouvre Codex, connecte-toi puis actualise Quota."))
        }
      }
    }
    do {
      try p.run()
      signingIn = p
    } catch {
      _ = Setup.message(tr("Sign-in failed", "Connexion impossible"), error.localizedDescription)
    }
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
    controls.append(b)
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    signal(SIGPIPE, SIG_IGN)
    if Setup.installIfNeeded() { return }
    updates = SPUStandardUpdaterController(
      startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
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
    heading = label(tr("Codex  ·  Weekly", "Codex  ·  Semaine"), 139, 13, .semibold)
    number = label("—", 82, 38, .bold)
    rest = label(tr("left", "restants"), 92, 15, .medium).also {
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
    detail = label(tr("Checking quota…", "Lecture du quota…"), 34, 18, .semibold)
    sync = label("", 9, 12)
    sync.textColor = .secondaryLabelColor
    sync.frame.size.width = 218
    button("xmark.circle.fill", 250, 136, tr("Hide panel", "Masquer le panneau"), #selector(toggle))
    button("power", 220, 136, tr("Quit Quota", "Quitter Quota"), #selector(quit))
    button("arrow.clockwise", 249, 6, tr("Refresh", "Actualiser"), #selector(refresh))
    for v in card.subviews { v.frame.origin.y += 130 }
    week = label(tr("Weekly reset", "Reset hebdomadaire"), 186, 12, .medium)
    weeklyHour = label("", 162, 21, .bold)
    weeklyHour.alignment = .right
    let line = separator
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
    button(
      "arrow.up.right.square", 248, 96, tr("Open ChatGPT Resets", "Voir ChatGPT Resets"),
      #selector(source))
    for v in card.subviews {
      (v as? NSTextField)?.textColor = .white
      (v as? NSButton)?.contentTintColor = .white
    }
    help.target = self
    help.action = #selector(configure)
    help.frame = NSRect(x: 14, y: 135, width: 222, height: 30)
    help.isHidden = true
    card.addSubview(help)
    grip.resize = { [weak self] in self?.resizePanel($0) }
    grip.toggle = { [weak self] in self?.changeHeight() }
    grip.toolTip = tr("Drag to adjust height", "Glisser pour ajuster la hauteur")
    card.addSubview(grip)
    sizeButton.target = self
    sizeButton.action = #selector(changeHeight)
    sizeButton.isBordered = false
    sizeButton.contentTintColor = .white
    card.addSubview(sizeButton)
    let check = tr("Check for updates", "Rechercher des mises à jour")
    updateButton.image = NSImage(
      systemSymbolName: "arrow.down.circle", accessibilityDescription: check)
    updateButton.toolTip = check
    updateButton.isBordered = false
    updateButton.contentTintColor = .white
    updateButton.target = self
    updateButton.action = #selector(checkForUpdates(_:))
    card.addSubview(updateButton)
    if let screen = b.window?.screen ?? NSScreen.main {
      let f = screen.visibleFrame
      panel.setFrameTopLeftPoint(NSPoint(x: f.maxX - 302, y: f.maxY - 12))
    }
    panel.setFrameAutosaveName("QuotaPositionV3")
    wanted = CGFloat(UserDefaults.standard.object(forKey: "widgetHeight") as? Double ?? 192)
    arrange()
    NotificationCenter.default.addObserver(
      self, selector: #selector(clockChanged), name: .NSSystemTimeZoneDidChange, object: nil)
    if UserDefaults.standard.object(forKey: "visible") as? Bool ?? true {
      panel.orderFrontRegardless()
    }
    client.report = { [weak self] value in
      guard let s = self else { return }
      if let value { s.last = value }
      s.help.title =
        Setup.locate() == nil
        ? tr("Install Codex", "Installer Codex") : tr("Sign in to Codex", "Connexion à Codex")
      s.help.isHidden = value != nil
      s.sync.isHidden = value == nil
      let changed = s.failed != (value == nil)
      s.failed = value == nil
      if changed { s.arrange() } else { s.sync.isHidden = s.failed || s.panel.frame.height < 224 }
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
  @objc func clockChanged() {
    NSTimeZone.resetSystemTimeZone()
    render()
  }
  func render() {
    let valid = last.flatMap { $0.reset > Date() ? $0 : nil }
    let stale = failed || (last.map { Date().timeIntervalSince($0.date) > 75 } ?? false)
    let str = valid.map { "\($0.percent)%" } ?? "—"
    item.button?.title = " " + str + (stale ? " !" : "")
    number.stringValue = str
    let n = valid?.percent ?? 0
    fill.frame = NSRect(x: 0, y: 0, width: 252 * CGFloat(n) / 100, height: bar.bounds.height)
    fill.layer?.backgroundColor =
      (stale ? NSColor.systemGray : n <= 10 ? .systemRed : n <= 25 ? .systemOrange : .systemTeal)
      .cgColor
    let f = DateFormatter()
    f.locale = Locale(identifier: tr("en_US_POSIX", "fr_FR"))
    let zone = TimeZone.autoupdatingCurrent
    f.timeZone = zone
    let city = String(zone.identifier.split(separator: "/").last ?? "Local").replacingOccurrences(
      of: "_", with: " ")
    heading.stringValue =
      "Codex  ·  " + (city.count <= 10 ? city : (zone.abbreviation() ?? "Local"))
    heading.toolTip = zone.identifier
    var scheduled = false
    detail.stringValue =
      valid.map { dayLabel($0.reset) }
      ?? (failed
        ? tr("Quota unavailable", "Quota indisponible")
        : tr("Checking quota…", "Lecture du quota…"))
    f.dateFormat = "HH:mm"
    weeklyHour.stringValue = valid.map { f.string(from: $0.reset) } ?? ""
    f.dateFormat = stale ? tr("MMM d 'at' HH:mm", "dd/MM à HH:mm") : "HH:mm:ss"
    sync.stringValue =
      last.map {
        (stale ? tr("Last checked ", "Dernière lecture le ") : tr("Updated at ", "Actualisé à "))
          + f.string(from: $0.date)
      }
      ?? (failed
        ? tr("Check your Codex connection", "Vérifie ta connexion à Codex")
        : tr("Connecting to Codex…", "Connexion à Codex…"))
    item.button?.toolTip =
      tr("Codex · Weekly quota remaining\n", "Codex · Quota hebdomadaire restant\n")
      + detail.stringValue + " " + weeklyHour.stringValue
      + "\n" + sync.stringValue
    countdown.stringValue = ""
    scheduledDay.stringValue = ""
    scheduledHour.stringValue = ""
    switch watch.status {
    case .loading: announcement.stringValue = tr("Checking for resets…", "Recherche d’un reset…")
    case .unavailable:
      announcement.stringValue = tr("Reset status unavailable", "Annonce indisponible")
    case .none:
      announcement.stringValue = tr("No reset announced", "Aucun reset annoncé")
      if let date = watch.reported {
        announcement.stringValue = tr(
          "No reset planned · last report", "Aucun prévu · dernier signalé")
        scheduledDay.stringValue = dayLabel(date)
        f.dateFormat = "HH:mm"
        scheduledHour.stringValue = f.string(from: date)
        scheduledHour.toolTip = tr(
          "Time reported by ChatGPT Resets", "Heure du signalement sur ChatGPT Resets")
      }
    case .scheduled(let date):
      let seconds = Int(ceil(date.timeIntervalSinceNow))
      if seconds > 0 {
        scheduled = true
        scheduledHour.toolTip = tr(
          "ChatGPT Resets estimate in local time", "Estimation de ChatGPT Resets, en heure locale")
        announcement.stringValue = tr("Estimated reset", "Reset · horaire indicatif")
        scheduledDay.stringValue = dayLabel(date)
        f.dateFormat = "HH:mm"
        scheduledHour.stringValue = f.string(from: date)
        countdown.stringValue = String(
          format: tr("In %02d:%02d:%02d", "Dans %02d:%02d:%02d"), seconds / 3600, seconds / 60 % 60,
          seconds % 60)
        item.button?.title.append(" ↻")
      } else {
        announcement.stringValue = tr("Estimated time has passed", "Heure du reset passée")
      }
    }
    if scheduled != isScheduled {
      isScheduled = scheduled
      arrange()
    }
    let info = [announcement, scheduledDay, scheduledHour, countdown].map { $0.stringValue }.joined(
      separator: " ")
    item.button?.toolTip?.append("\n" + info)
  }
  @objc func source() {
    NSWorkspace.shared.open(
      URL(string: tr("https://chatgptresets.com/#list", "https://chatgptresets.com/fr#list"))!)
  }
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
