import Foundation

struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct NoteRef: Decodable {
    let id: String
    let updated_at: String
}
struct NotePage: Decodable {
    let notes: [NoteRef]
    let hasMore: Bool
    let cursor: String?
}
struct Segment: Decodable {
    struct Speaker: Decodable {
        let name, attribution, diarization_label: String?
    }
    let speaker: Speaker
    let start_time, text: String
    var line: String {
        let who = speaker.name ?? speaker.diarization_label ?? speaker.attribution ?? "Speaker"
        return "[\(start_time)] \(who): \(text)"
    }
}
struct TranscriptPage: Decodable {
    let transcript: [Segment]
    let hasMore: Bool
    let cursor: String?
}
struct Note: Decodable {
    let title, summary_markdown, private_notes_markdown, private_notes_text: String?
    let summary_text, created_at: String
    var transcript: [Segment]?
    var markdown: String {
        var sections = ["# " + (title ?? "Untitled meeting"), created_at, summary_markdown ?? summary_text]
        if let notes = private_notes_markdown ?? private_notes_text, !notes.isEmpty {
            sections += ["## My notes", notes]
        }
        sections += ["## Transcript", transcript?.map(\.line).joined(separator: "\n\n") ?? "Transcript unavailable from Granola."]
        return sections.joined(separator: "\n\n") + "\n"
    }
}

struct Archive {
    let key: String
    var session = URLSession.shared
    func get<T: Decodable>(_ path: String, _ query: [String: String] = [:]) async throws -> T {
        var url = URLComponents(string: "https://public-api.granola.ai/v1/" + path)!
        url.queryItems = query.isEmpty ? nil : query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var req = URLRequest(url: url.url!)
        req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw APIError(status: status) }
        return try JSONDecoder().decode(T.self, from: data)
    }
    struct APIError: LocalizedError {
        let status: Int
        var errorDescription: String? { "Granola returned HTTP \(status)" }
    }
    func next(_ more: Bool, _ cursor: String?, _ seen: inout Set<String>) throws -> String? {
        guard more else { return nil }
        guard let cursor, !cursor.isEmpty, seen.insert(cursor).inserted else { throw Problem("Invalid page cursor") }
        return cursor
    }
    func fetch(_ id: String) async throws -> Note {
        let path = "notes/" + id
        do { return try await get(path, ["include": "transcript"]) }
        catch let error as APIError where error.status == 413 {
            var note: Note = try await get(path)
            var cursor: String?, seen = Set<String>(), items = [Segment]()
            repeat {
                let page: TranscriptPage = try await get(path + "/transcript", cursor.map { ["cursor": $0] } ?? [:])
                items += page.transcript
                cursor = try next(page.hasMore, page.cursor, &seen)
            } while cursor != nil
            note.transcript = items
            return note
        }
    }
    func sync(to folder: URL, since: String) async throws -> Int {
        let index = folder.appendingPathComponent(".callnote-index.json")
        var revisions = [String: String]()
        if FileManager.default.fileExists(atPath: index.path) {
            revisions = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: index))
        }
        var cursor: String?, seen = Set<String>(), count = 0
        repeat {
            var query = ["created_after": since, "page_size": "30"]
            query["cursor"] = cursor
            let page: NotePage = try await get("notes", query)
            for ref in page.notes {
                guard ref.id.range(of: #"^not_[a-zA-Z0-9]{14}$"#, options: .regularExpression) != nil else {
                    throw Problem("Unexpected Granola note ID")
                }
                let file = folder.appendingPathComponent(ref.id + ".md")
                if revisions[ref.id] == ref.updated_at && FileManager.default.fileExists(atPath: file.path) { continue }
                let note = try await fetch(ref.id)
                try note.markdown.write(to: file, atomically: true, encoding: .utf8)
                revisions[ref.id] = ref.updated_at
                try JSONEncoder().encode(revisions).write(to: index, options: .atomic)
                count += 1
            }
            cursor = try next(page.hasMore, page.cursor, &seen)
        } while cursor != nil
        return count
    }
}
