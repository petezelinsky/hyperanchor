import Foundation

// Speak's call on the server (`POST /api/voice/speak`; src/lib/speak.ts, src/lib/speakWork.ts): each phrase goes there at
// the pause after it, as a recording or as words, and the answer comes line by line, so that a task is in the list the
// moment it is known.

/// What a request says besides the recording (`readAsk`).
struct SpeakAsk: Encodable, Equatable, Sendable {
    /// The most tasks of one talk the server is told about: far more than a minute holds.
    static let listMax = 60
    /// The most `words` it takes at once (`DRAFT_TEXT_MAX`, in the web's characters).
    static let wordsMax = 6000

    /// The person's own date and the first day of their week.
    var today: DayKey
    var weekStart: Int
    /// The day of a task said without one.
    var day: DayKey
    /// The person's latest task titles: their names and terms, for the speech model to write the same way.
    var context = ""
    /// What was said before, already worked into `list`.
    var earlier = ""
    /// Words that stopped in the middle of a thought and made no task yet: they are read again, before the new ones.
    var open = ""
    /// What has just been said, when it is written down already (otherwise the recording holds it).
    var words = ""
    /// The tasks this talk has made so far, in order: the answer counts them from 1.
    var list: [TaskDraft] = []
    /// Nothing more will come.
    var last = false
    /// Sort the words into the list, or only write the recording down.
    var sort = true
    /// What this device made of the recording: the server sorts that while it still hears the recording, and where the
    /// two agree the tasks come that much sooner.
    var guess = ""
    /// The recording's length and how much of it was a voice, in seconds (0: there was no telling).
    var seconds: Double = 0
    var voice: Double = 0
}

/// One line of the answer, sent as soon as it is known (`SpeakEvent`).
enum SpeakEvent: Equatable, Sendable {
    /// What was heard in the recording ("": nothing).
    case text(String)
    case add(TaskDraft)
    /// `n`: the task's number in the list the request gave, from 1.
    case change(n: Int, TaskDraft)
    case remove(n: Int)
    /// The end: the tokens left today, and the last words when they stop in the middle of a thought ("" when they don't).
    case done(left: Int, open: String)

    /// A line of the answer; nil when it says nothing (the blanks the answer begins with). Throws `AIFailure`: the one the
    /// line names, or `offline` for a line that can't be read (it was cut off on the way).
    static func read(_ line: String) throws -> SpeakEvent? {
        struct Line: Decodable {
            let type: String
            var text: String?, task: TaskDraft?, n: Int?, left: Int?, open: String?, error: String?
        }
        guard line.contains(where: { !$0.isWhitespace }) else { return nil }
        guard let line = try? JSONDecoder().decode(Line.self, from: Data(line.utf8)) else { throw AIFailure.offline }
        switch line.type {
        case "text": return .text(line.text ?? "")
        case "add": return line.task.map { .add($0) }
        case "change":
            guard let n = line.n, let task = line.task else { return nil }
            return .change(n: n, task)
        case "remove": return line.n.map { .remove(n: $0) }
        case "done": return .done(left: line.left ?? 0, open: line.open ?? "")
        case "error":
            let failure = line.error.flatMap(AIFailure.init)
            throw [.refused, .notConfigured, .busy].contains(failure) ? failure! : AIFailure.failed
        default: return nil
        }
    }
}

extension HTTPBackend {
    /// Returns once the server has begun to answer; the events then come as they are worked out.
    func speak(_ ask: SpeakAsk, audio: Recording?) async throws -> AsyncThrowingStream<SpeakEvent, Error> {
        // Nothing goes to the AI before the person allows it (AIConsent).
        try AIGate.check()
        var form = FormBody()
        form.add("talk", try JSONEncoder().encode(ask))
        if let audio { form.add("audio", audio.data, file: "speech", type: Recording.mimeType) }
        var r = URLRequest(url: baseURL.appending(path: "api/voice/speak"))
        r.httpMethod = "POST"
        r.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        r.setValue("application/x-ndjson, application/json", forHTTPHeaderField: "Accept")
        r.httpBody = form.data
        // (the talk itself gives up on a silent server, and sooner: `Talk`)
        r.timeoutInterval = 60
        if let token = token.withLock({ $0 }) { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: r)
        } catch let e where !e.isCancellation {
            throw AIFailure.offline
        }
        // A Wi-Fi's sign-in page answering in the server's place is no connection, as for every other request.
        guard let status = (response as? HTTPURLResponse)?.statusCode, !(300..<400).contains(status), response.mimeType != "text/html" else {
            throw AIFailure.offline
        }
        if status == 401 { throw APIError.unauthorized }
        guard (200..<300).contains(status) else {
            struct Problem: Decodable { let error: String }
            var body = Data()
            for try await byte in bytes.prefix(4096) { body.append(byte) }
            let code = (try? JSONDecoder().decode(Problem.self, from: body))?.error
            if let failure = code.flatMap(AIFailure.init), failure == .limit || failure == .notConfigured { throw failure }
            // (429 or 403 without a word of our own is the site's firewall: a moment, and again)
            throw code != nil && status < 500 ? AIFailure.failed : .busy
        }
        return AsyncThrowingStream { continuation in
            let reading = Task {
                do {
                    for try await line in bytes.lines {
                        if let event = try SpeakEvent.read(line) { continuation.yield(event) }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error as? AIFailure ?? .offline)
                }
            }
            continuation.onTermination = { _ in reading.cancel() }
        }
    }

    func speakLeft() async throws -> Int {
        struct Answer: Decodable { let left: Int }
        return try JSONDecoder().decode(Answer.self, from: try await send(URLRequest(url: baseURL.appending(path: "api/voice/speak")))).left
    }
}

/// Backends without Speak (test doubles): it isn't available.
extension Backend {
    func speak(_ ask: SpeakAsk, audio: Recording?) async throws -> AsyncThrowingStream<SpeakEvent, Error> { throw AIFailure.notConfigured }
    func speakLeft() async throws -> Int { throw AIFailure.notConfigured }
}

/// A form as a browser sends it (`multipart/form-data`), for the call that takes a file.
struct FormBody {
    let boundary = "hyperanchor.\(UUID().uuidString)"
    private var parts = Data()

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }
    /// The whole form, closed.
    var data: Data { parts + Data("--\(boundary)--\r\n".utf8) }

    /// A field; with `file` and `type`, a file.
    mutating func add(_ name: String, _ value: Data, file: String? = nil, type: String? = nil) {
        var head = "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\""
        if let file { head += "; filename=\"\(file)\"" }
        if let type { head += "\r\nContent-Type: \(type)" }
        parts.append(Data("\(head)\r\n\r\n".utf8))
        parts.append(value)
        parts.append(Data("\r\n".utf8))
    }
}
