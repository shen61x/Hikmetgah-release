import Foundation
import UserNotifications
@main struct PersonalTasksSmoke {
    static func main() throws {
        var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(identifier:"Europe/Berlin")!
        let now=calendar.date(from:DateComponents(year:2026,month:12,day:23,hour:12,minute:0))!
        precondition(PersonalTasks.parse("Aufgabe: Einkauf planen",now:now,calendar:calendar) == .add("Einkauf planen"))
        precondition(PersonalTasks.parse("Zeige meine Aufgaben",now:now,calendar:calendar) == .list)
        precondition(PersonalTasks.parse("Aufgabe 1 erledigt",now:now,calendar:calendar) == .finish(1))
        guard case .reminder(let title,let date) = PersonalTasks.parse("Erinnere mich morgen um 09:00 an den Termin",now:now,calendar:calendar) else { fatalError("no date") }
        precondition(title=="den Termin" && calendar.component(.day,from:date)==24 && calendar.component(.hour,from:date)==9)
        precondition(PersonalTasks.parse("Erinnere mich am 31.02.2027 um 12:00 an den Termin",now:now,calendar:calendar) == .invalidReminder)
        precondition(PersonalTasks.parse("Erinnere mich heute um 09:00 an den Termin",now:now,calendar:calendar) == .invalidReminder)
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("task-test-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer {try? FileManager.default.removeItem(at:root)}
        let file=root.appendingPathComponent("tasks.json")
        let task=PersonalTask(title:"Test task",reminder:date,now:now)
        try PersonalTasks.save([task],to:file)
        let loaded=try PersonalTasks.load(file);precondition(loaded == [task])
        let req=PersonalTasks.notification(task)!
        precondition(req.identifier == task.notificationID && !req.content.body.contains(task.title))
        precondition((req.trigger as? UNCalendarNotificationTrigger)?.repeats == false)
        print("PASS: fixed task commands, tomorrow date, invalid and past rejection, private persistence, one-time local notification request")
    }
}
