import Foundation
import UserNotifications

struct PersonalTask: Codable, Identifiable, Equatable {
    let id: UUID
    let title: String
    let created: Date
    let reminder: Date?
    var done: Bool
    init(title: String, reminder: Date? = nil, now: Date = Date()) {
        id = UUID(); self.title = title; created = now; self.reminder = reminder; done = false
    }
    var notificationID: String { "hikmetgah-personal-reminder-" + id.uuidString }
}
enum PersonalTaskIntent: Equatable {
    case list, add(String), finish(Int), reminder(String, Date), invalidReminder
}
enum PersonalTasks {
    static var file: URL { ChatDisk.url.deletingLastPathComponent().appendingPathComponent("AgentTasks.json") }
    static func parse(_ question: String, now: Date = Date(), calendar input: Calendar = .current) -> PersonalTaskIntent? {
        let q = question.trimmingCharacters(in:.whitespacesAndNewlines)
        let lower = q.lowercased()
        if ["zeige meine aufgaben","aufgabenliste","meine aufgaben","zeige aufgaben","erinnerungen anzeigen","show tasks"].contains(lower.trimmingCharacters(in:CharacterSet(charactersIn:"?!. "))) { return .list }
        for prefix in ["aufgabe:","merke aufgabe ","notiere aufgabe ","add task:"] where lower.hasPrefix(prefix) {
            let title = String(q.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines)
            guard !title.isEmpty,title.utf8.count <= 512 else { return nil }
            return .add(title)
        }
        if let m = try? NSRegularExpression(pattern:#"(?i)^aufgabe\s+(\d+)\s+erledigt[.!]?$"#),
           let r = m.firstMatch(in:q,range:NSRange(q.startIndex...,in:q)),let n = Range(r.range(at:1),in:q),let index = Int(q[n]),index > 0 { return .finish(index) }
        guard lower.hasPrefix("erinnere mich ") else { return nil }
        var calendar = input
        calendar.locale = Locale(identifier:"de_DE")
        let regex = try! NSRegularExpression(pattern:#"(?i)^erinnere mich (?:am (\d{1,2})\.(\d{1,2})\.(\d{4})|(heute|morgen)) um (\d{1,2}):(\d{2})\s*(?:uhr\s*)?an (.+)$"#)
        guard let match = regex.firstMatch(in:q,range:NSRange(q.startIndex...,in:q)) else { return .invalidReminder }
        func part(_ i:Int)->String { Range(match.range(at:i),in:q).map{String(q[$0])} ?? "" }
        let title = part(7).trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.isEmpty,title.utf8.count <= 512,let h=Int(part(5)),let min=Int(part(6)),(0...23).contains(h),(0...59).contains(min) else { return .invalidReminder }
        var dateParts: DateComponents
        if !part(4).isEmpty {
            let day = calendar.date(byAdding:.day,value:part(4).lowercased() == "morgen" ? 1 : 0,to:now) ?? now
            dateParts = calendar.dateComponents([.year,.month,.day],from:day)
        } else {
            guard let d=Int(part(1)),let m=Int(part(2)),let y=Int(part(3)) else { return .invalidReminder }
            dateParts = DateComponents(year:y,month:m,day:d)
        }
        dateParts.hour=h; dateParts.minute=min; dateParts.second=0
        guard let date=calendar.date(from:dateParts), date>now,
              calendar.dateComponents([.year,.month,.day,.hour,.minute],from:date) == DateComponents(year:dateParts.year,month:dateParts.month,day:dateParts.day,hour:h,minute:min) else { return .invalidReminder }
        return .reminder(title,date)
    }
    static func load(_ url: URL = file) throws -> [PersonalTask] {
        let fm=FileManager.default
        if !fm.fileExists(atPath:url.path) { return [] }
        let meta=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard meta.isRegularFile == true, meta.isSymbolicLink != true, (meta.fileSize ?? 1_000_001) <= 1_000_000 else { throw LocalError.file(T("Die Aufgabenliste konnte nicht sicher gelesen werden.")) }
        let tasks=try JSONDecoder().decode([PersonalTask].self,from:Data(contentsOf:url))
        guard tasks.count<=500,Set(tasks.map(\.id)).count == tasks.count else { throw LocalError.file(T("Die Aufgabenliste konnte nicht sicher gelesen werden.")) }
        return tasks
    }
    static func save(_ items:[PersonalTask],to url:URL = file) throws {
        guard items.count<=500,items.allSatisfy({!$0.title.isEmpty && $0.title.utf8.count<=512}) else { throw LocalError.file(T("Aufgabenlimit erreicht oder ungültiger Text.")) }
        let fm=FileManager.default
        if fm.fileExists(atPath:url.path) { _ = try load(url) }
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try JSONEncoder().encode(items).write(to:url,options:.atomic)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
    }
    static func format(_ date:Date) -> String {
        let f=DateFormatter();f.locale=HikLanguage.selected.resolved.locale;f.dateStyle = .medium;f.timeStyle = .short
        return f.string(from:date)
    }
    static func notification(_ item: PersonalTask) -> UNNotificationRequest? {
        guard let date=item.reminder else {return nil}
        let content=UNMutableNotificationContent()
        content.title=T("Hikmetgâh-Erinnerung")
        // Keep private task text out of lock screen notifications.
        content.body=T("Eine persönliche Erinnerung ist fällig. Öffne deine Aufgabenliste.")
        content.sound = .default
        var parts=Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second],from:date)
        parts.timeZone = TimeZone.current
        return UNNotificationRequest(identifier:item.notificationID,content:content,trigger:UNCalendarNotificationTrigger(dateMatching:parts,repeats:false))
    }
}
final class PersonalReminderPresentation: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PersonalReminderPresentation()
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping(UNNotificationPresentationOptions)->Void) {
        completionHandler([.banner,.sound])
    }
}
