import Foundation

/// Модель агента — выбор дебаг-меню «Модель агента» (решение пользователя 2026-12-25:
/// модель переключается, начинаем с более дешёвой). На один запуск — `-agentModel`
/// с идентификатором модели (docs/DEBUG.md).
enum AgentModel: String, CaseIterable, Identifiable {
    case sonnet = "claude-sonnet-5-6"
    case opus = "claude-opus-5-6"

    static let storageKey = "agentModel"
    static let defaultModel: AgentModel = .sonnet

    static var current: AgentModel {
        UserDefaults.standard.string(forKey: storageKey).flatMap(AgentModel.init(rawValue:)) ?? defaultModel
    }

    var id: Self { self }

    var title: String {
        switch self {
        case .sonnet: "Sonnet 5.6 — быстрее и дешевле"
        case .opus: "Opus 5.6 — умнее, вдвое дороже"
        }
    }
}

/// `-debugAgentTrace 1` — ход ответа агента в консоль отладочной сборки: первые строки
/// потока, остановки модели, вызовы инструментов, ошибки (docs/DEBUG.md). Ключ в трассу
/// не попадает: заголовки запроса не печатаются.
enum AgentTrace {
    static func log(_ message: @autoclosure () -> String) {
        #if DEBUG
        guard UserDefaults.standard.bool(forKey: "debugAgentTrace") else { return }
        // В stderr: он не буферизуется, и трасса в файле не обрывается на полуслове.
        fputs("[agent] " + message() + "\n", stderr)
        #endif
    }
}

/// Ошибка API Claude: ответ не 200 или событие `error` посреди потока.
struct ClaudeAPIError: Error {
    /// HTTP-статус; `nil` — ошибка пришла событием потока
    let status: Int?
    /// Тип ошибки API: `authentication_error`, `rate_limit_error`, `overloaded_error`…
    let type: String
    let message: String
}

/// Messages API, сырой HTTP: официального SDK для Swift нет. Формы запросов —
/// справка `claude-api` (`curl/examples.md`), точные поля сверены с документацией
/// 2026-12-25 (docs/AGENT_SEARCH.md, «API Claude»).
enum ClaudeClient {
    private static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    private static let apiVersion = "2026-10-21"
    /// Серверная подмена модели при отказе классификатора (`fallbacks: "default"`).
    private static let betas = "server-side-fallback-2026-07-01"
    /// Между событиями потока бывает до 30 с тишины (`ping`) — таймаут простоя с запасом.
    private static let idleTimeout: TimeInterval = 90
    /// Сколько тела ошибки читаем: её JSON короткий.
    private static let errorBodyLimit = 16_384
    /// Сколько первых строк потока уходит в трассировку (`-debugAgentTrace 1`).
    private static let traceLines = 8

    /// Потоковый запрос: события по мере прихода. Отмена задачи обрывает соединение.
    /// Тело — готовый JSON: порядок ключей в нём задаёт вызывающий (`OrderedJSON`).
    static func stream(body payload: Data, apiKey: String) -> AsyncThrowingStream<ClaudeStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: endpoint)
                    request.httpMethod = "POST"
                    request.timeoutInterval = idleTimeout
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
                    request.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
                    request.setValue(betas, forHTTPHeaderField: "anthropic-beta")
                    request.httpBody = payload

                    // `-debugAgentStreamTiming 1` — в журнал: когда пришло каждое событие
                    // потока и сколько к этому мигу байт. Видно, идёт ответ по мере написания
                    // или приходит кусками.
                    let timed = UserDefaults.standard.bool(forKey: "debugAgentStreamTiming")
                    let started = Date.now
                    var arrivals: [[Any]] = []
                    var received = 0

                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200 else {
                        var data = Data()
                        for try await byte in bytes {
                            data.append(byte)
                            if data.count >= errorBodyLimit { break }
                        }
                        AgentTrace.log("HTTP \(status): \(String(data: data, encoding: .utf8)?.prefix(600) ?? "")")
                        throw error(status: status, body: data)
                    }
                    var traced = 0
                    for try await line in bytes.lines {
                        if timed {
                            received += line.utf8.count
                            if line.hasPrefix("event:") {
                                let name = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                                arrivals.append([AgentJournal.milliseconds(since: started), name, received])
                            }
                        }
                        if traced < traceLines {
                            traced += 1
                            AgentTrace.log("поток: \(line.prefix(300))")
                        }
                        guard let event = ClaudeStreamDecoder.event(fromLine: line) else { continue }
                        if case .error(let type, let message) = event {
                            throw ClaudeAPIError(status: nil, type: type, message: message)
                        }
                        continuation.yield(event)
                    }
                    if timed {
                        let http = response as? HTTPURLResponse
                        let headers = ["Content-Type", "Content-Encoding", "Transfer-Encoding", "Via", "Server"]
                            .reduce(into: [String: String]()) { $0[$1] = http?.value(forHTTPHeaderField: $1) ?? "" }
                        AgentJournal.log("stream", ["headers": headers, "events": arrivals])
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Ошибка из тела ответа: `{"type": "error", "error": {"type": …, "message": …}}`.
    private static func error(status: Int, body: Data) -> ClaudeAPIError {
        let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let error = object?["error"] as? [String: Any]
        return ClaudeAPIError(
            status: status,
            type: error?["type"] as? String ?? "http_\(status)",
            message: error?["message"] as? String ?? ""
        )
    }
}
