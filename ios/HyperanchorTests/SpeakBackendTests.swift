import XCTest
@testable import Hyperanchor

/// Speak's call on the server (`POST /api/voice/speak`): what goes there, and how its answer is read, line by line.
@MainActor
final class SpeakBackendTests: XCTestCase {
    private let today = DayKey("2026-12-21")!

    override func setUp() async throws { AIGate.set(true) }
    override func tearDown() async throws { AIGate.set(AIConsent.shared.granted) }

    private func draft(_ title: String, _ notes: String = "", _ date: String = "2026-12-21") -> TaskDraft {
        TaskDraft(title: title, notes: notes, date: DayKey(date)!)
    }

    /// Everything an answer held, or what it failed with.
    private func read(_ backend: HTTPBackend, _ audio: Recording? = nil) async -> (events: [SpeakEvent], failure: Error?) {
        var events: [SpeakEvent] = []
        do {
            for try await event in try await backend.speak(SpeakAsk(today: today, weekStart: 1, day: today, words: "call mom"), audio: audio) {
                events.append(event)
            }
            return (events, nil)
        } catch { return (events, error) }
    }

    func testALineIsAnEvent() throws {
        XCTAssertNil(try SpeakEvent.read(String(repeating: " ", count: 1024)))
        XCTAssertNil(try SpeakEvent.read(#"{"type":"something new"}"#))
        XCTAssertEqual(try SpeakEvent.read(#"{"type":"text","text":"call mom"}"#), .text("call mom"))
        guard case .add(let task)? = try SpeakEvent.read(#"{"type":"add","task":{"title":"Call mom","description":"at 5","date":"2026-12-22"}}"#) else { return XCTFail() }
        XCTAssertEqual([task.title, task.notes, task.date.description], ["Call mom", "at 5", "2026-12-22"])
        guard case .change(2, let changed)? = try SpeakEvent.read(#"{"type":"change","n":2,"task":{"title":"Call mom","description":"","date":"2026-12-23"}}"#) else { return XCTFail() }
        XCTAssertEqual(changed.date, DayKey("2026-12-23"))
        XCTAssertEqual(try SpeakEvent.read(#"{"type":"remove","n":1}"#), .remove(n: 1))
        XCTAssertEqual(try SpeakEvent.read(#"{"type":"done","left":9000,"open":"and in"}"#), .done(left: 9000, open: "and in"))
    }

    func testALineSaysWhatWentWrong() {
        for (line, failure) in [(#"{"type":"error","error":"busy"}"#, AIFailure.busy), (#"{"type":"error","error":"refused"}"#, .refused),
                                (#"{"type":"error","error":"not_configured"}"#, .notConfigured), (#"{"type":"error","error":"failed"}"#, .failed),
                                (#"{"type":"error","error":"limit"}"#, .failed), (#"{"type":"error"}"#, .failed),
                                // Cut off on the way.
                                (#"{"type":"add","task":{"ti"#, .offline)] {
            XCTAssertThrowsError(try SpeakEvent.read(line), line) { XCTAssertEqual($0 as? AIFailure, failure, line) }
        }
    }

    func testTheAnswerIsReadLineByLine() async {
        let body = String(repeating: " ", count: 1024) + "\n" + [
            #"{"type":"text","text":"call mom"}"#,
            #"{"type":"remove","n":1}"#,
            #"{"type":"done","left":9000,"open":""}"#,
        ].joined(separator: "\n") + "\n"
        StubbedNetwork.answer = { _ in .success((200, "application/x-ndjson", body)) }
        let (events, failure) = await read(StubbedNetwork.backend())
        XCTAssertNil(failure)
        XCTAssertEqual(events, [.text("call mom"), .remove(n: 1), .done(left: 9000, open: "")])
    }

    func testTheFormHoldsTheTalkAndTheRecording() async throws {
        let sent = Sent()
        StubbedNetwork.answer = { request in
            sent.take(request)
            return .success((200, "application/x-ndjson", "{\"type\":\"done\",\"left\":1,\"open\":\"\"}\n"))
        }
        let backend = StubbedNetwork.backend()
        backend.setToken("secret")
        _ = await read(backend, Recording(data: Data("sound".utf8), seconds: 1.5, voice: 1))
        let request = try XCTUnwrap(sent.request)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path(), "/api/voice/speak")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret")
        let type = try XCTUnwrap(request.value(forHTTPHeaderField: "Content-Type"))
        let boundary = try XCTUnwrap(type.components(separatedBy: "boundary=").last)
        let body = String(decoding: sent.body, as: UTF8.self)
        XCTAssertTrue(body.hasSuffix("--\(boundary)--\r\n"))
        let parts = body.components(separatedBy: "--\(boundary)\r\n").dropFirst()
        XCTAssertEqual(parts.count, 2)
        XCTAssertTrue(try XCTUnwrap(parts.first).hasPrefix("Content-Disposition: form-data; name=\"talk\"\r\n\r\n{"))
        XCTAssertTrue(try XCTUnwrap(parts.last).hasPrefix("Content-Disposition: form-data; name=\"audio\"; filename=\"speech\"\r\nContent-Type: audio/x-m4a\r\n\r\nsound\r\n"))
        // What the server reads (`readAsk`): dates as "YYYY-MM-DD", the notes as the task's description.
        let talk = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(
            SpeakAsk(today: today, weekStart: 1, day: today, list: [draft("Call mom", "at 5", "2026-12-22")]))) as? [String: Any])
        XCTAssertEqual(talk["today"] as? String, "2026-12-21")
        XCTAssertEqual(talk["weekStart"] as? Int, 1)
        XCTAssertEqual(talk["sort"] as? Bool, true)
        XCTAssertEqual((talk["list"] as? [[String: String]]), [["title": "Call mom", "description": "at 5", "date": "2026-12-22"]])
    }

    func testARefusalSaysWhy() async {
        let answers: [(Result<(Int, String, String), URLError>, AIFailure)] = [
            (.success((429, "application/json", #"{"error":"limit"}"#)), .limit),
            (.success((503, "application/json", #"{"error":"not_configured"}"#)), .notConfigured),
            // The site's firewall, and a server that is down for a moment: worth another try.
            (.success((429, "text/plain", "Too many requests")), .busy),
            (.success((403, "text/plain", "Forbidden")), .busy),
            (.success((502, "text/plain", "")), .busy),
            (.success((413, "application/json", #"{"error":"too_long"}"#)), .failed),
            (.success((400, "application/json", #"{"error":"Invalid talk"}"#)), .failed),
            // A Wi-Fi's own page, and no network at all.
            (.success((200, "text/html", "<html>Welcome</html>")), .offline),
            (.failure(URLError(.notConnectedToInternet)), .offline),
        ]
        for (answer, failure) in answers {
            StubbedNetwork.answer = { _ in answer }
            let (events, why) = await read(StubbedNetwork.backend())
            XCTAssertTrue(events.isEmpty)
            XCTAssertEqual(why as? AIFailure, failure, "\(answer)")
        }
        StubbedNetwork.answer = { _ in .success((401, "application/json", #"{"error":"Unauthorized"}"#)) }
        let (_, why) = await read(StubbedNetwork.backend())
        guard case APIError.unauthorized? = why else { return XCTFail("\(String(describing: why))") }
    }
}

/// What the stubbed network was sent.
private final class Sent: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: (URLRequest, Data)?
    var request: URLRequest? { lock.withLock { kept?.0 } }
    var body: Data { lock.withLock { kept?.1 ?? Data() } }

    func take(_ request: URLRequest) {
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var part = [UInt8](repeating: 0, count: 4096)
            while case let read = stream.read(&part, maxLength: part.count), read > 0 { body.append(contentsOf: part[..<read]) }
        }
        lock.withLock { kept = (request, body) }
    }
}
