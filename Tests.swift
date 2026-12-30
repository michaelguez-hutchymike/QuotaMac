import Foundation

func selfTest() {
  let prefs = UserDefaults(suiteName: "quota-test-" + UUID().uuidString)!
  let h = ResetHistory(prefs: prefs)
  let a = Date().addingTimeInterval(3600)
  let b = a.addingTimeInterval(3600)
  precondition(h.candidate(.unavailable) == nil)
  precondition(h.candidate(.scheduled(a)) == nil)
  precondition(h.candidate(.scheduled(b)) == b)
  h.remember(b)
  let h2 = ResetHistory(prefs: prefs)
  for value in [
    Announcement.scheduled(a), .none, .unavailable, .scheduled(b), .scheduled(Date.distantPast),
  ] { precondition(h2.candidate(value) == nil) }
  prefs.removeObject(forKey: h.key)
  precondition(h.candidate(.none) == nil && h.candidate(.scheduled(a)) == a)
  precondition(usesFrench("fr-FR") && usesFrench("fr-CA") && usesFrench("fr_CH"))
  precondition(!usesFrench("en-US") && !usesFrench("ja-JP"))
  print("Interface", french ? "fr" : "en")
  let snapshot =
    #"<h1 id="reset-status">Oui.</h1><time dateTime="2030-01-02T00:00:00Z"></time></section>"#
  precondition(
    Announcement.parse(snapshot)
      == .scheduled(ISO8601DateFormatter().date(from: "2030-01-02T00:00:00Z")!))
  precondition(Announcement.parse(snapshot.replacingOccurrences(of: "Oui.", with: "Non.")) == .none)
  precondition(Announcement.parse("Erreur") == .unavailable)
  for field in ["primary", "secondary"] {
    let data = Data(
      #"{"result":{"rateLimits":{"\#(field)":{"windowDurationMins":10080,"usedPercent":18,"resetsAt":1900000000}}}}"#
        .utf8)
    precondition(Reading(data)?.percent == 82)
  }
  precondition(dayLabel(a, now: a) == (french ? "Aujourd’hui" : "Today"))
  precondition(
    dayLabel(Calendar.current.date(byAdding: .day, value: 1, to: a)!, now: a)
      == (french ? "Demain" : "Tomorrow"))
  let sample = #"{\"lastResetAt\":\"2026-12-30T01:37:03.000Z\"}"#
  let event = Announcement.lastReported(sample)!
  let local = DateFormatter()
  local.locale = Locale(identifier: "fr_FR")
  local.dateFormat = "dd/MM HH:mm"
  local.timeZone = TimeZone(identifier: "Europe/Paris")!
  precondition(local.string(from: event) == "30/12 02:37")
  local.timeZone = TimeZone(identifier: "America/Los_Angeles")!
  precondition(local.string(from: event) == "29/12 17:37")
  print("Date, quota, announcement and notification tests passed")
}
