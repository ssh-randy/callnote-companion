import Foundation

final class Fixture: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let payload: String
        let code: Int
        if url.path == "/v1/notes" {
            payload = #"{"notes":[{"id":"not_0123456789ABCD","updated_at":"rev1"}],"hasMore":false,"cursor":null}"#
            code = 200
        } else if url.query?.contains("include=transcript") == true {
            payload = "{}"
            code = 413
        } else if url.path.hasSuffix("/transcript") {
            let first = url.query == nil
            let text = first ? "First" : "Second"
            let cursor = first ? #""page2""# : "null"
            payload = """
            {"transcript":[{"speaker":{"name":"Sam"},"text":"\(text)","start_time":"10:00"}],"hasMore":\(first),"cursor":\(cursor)}
            """
            code = 200
        } else {
            payload = #"{"title":"Fixture","created_at":"today","summary_text":"Summary"}"#
            code = 200
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct Smoke {
    static func main() async throws {
        let prompt: Set<String> = ["huddle detected", "take notes", "dismiss notification"]
        precondition(acceptsPrompt(prompt))
        precondition(!acceptsPrompt(prompt.subtracting(["huddle detected"])))
        precondition(!acceptsPrompt(prompt.union(["auto-starting..."])))
        precondition(isMeetRoom(URL(string: "https://meet.google.com/abc-defg-hij?authuser=1")))
        precondition(!isMeetRoom(URL(string: "https://meet.google.com/")))
        precondition(!isMeetRoom(URL(string: "https://example.com/abc-defg-hij")))
        precondition(roomTitle(URL(string: "https://teams.microsoft.com/l/meetup-join/19%3ameeting_fixture/0")) != nil)
        precondition(roomTitle(URL(string: "https://teams.live.com/meet/1234567890123?p=test")) != nil)
        precondition(roomTitle(URL(string: "https://teams.microsoft.com/v2/chat")) == nil)
        precondition(roomTitle(URL(string: "https://example.com/meet/12345")) == nil)
        precondition(AudioActivity.title(for: "com.tinyspeck.slackmacgap.helper") == "Slack microphone active")
        precondition(AudioActivity.title(for: "com.microsoft.teams2") == "Teams microphone active")
        precondition(AudioActivity.title(for: "com.microsoft.teamsfake") == nil)
        let now = Date()
        var schedule = ReminderSchedule()
        precondition(schedule.due(at: now, interval: 15))
        precondition(!schedule.due(at: now.addingTimeInterval(14), interval: 15))
        precondition(schedule.due(at: now.addingTimeInterval(15), interval: 15))
        precondition(!schedule.due(at: now.addingTimeInterval(999), interval: 0))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Fixture.self]
        let archive = Archive(key: "fixture", session: URLSession(configuration: config))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try await archive.sync(to: folder, since: "2026-01-01")
        let second = try await archive.sync(to: folder, since: "2026-01-01")
        precondition(first == 1 && second == 0)
        let md = try String(contentsOf: folder.appendingPathComponent("not_0123456789ABCD.md"))
        precondition(md.contains("Sam: First\n\n[10:00] Sam: Second"))
        print("Prompt matching, paginated export and repeat sync passed.")
    }
}
