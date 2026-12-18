import Foundation
import Synchronization

/// Answers requests instead of the network. Shared state: only use it from a serialized suite.
final class StubProtocol: URLProtocol {
    enum Answer {
        case http(Int, String, headers: [String: String] = [:])
        case redirect(to: URL)
        case failure(URLError.Code)
        case never
    }

    struct Received {
        let request: URLRequest
        let body: Data
    }

    private struct State {
        /// One for each request. The last one is repeated.
        var answers = [Answer.never]
        var received: [Received] = []
    }

    private static let state = Mutex(State())

    static var received: [Received] { state.withLock { $0.received } }

    static func session(answering answers: Answer...) -> URLSession {
        state.withLock { $0 = State(answers: answers) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let received = Received(request: request, body: request.httpBodyStream.map(Self.readAll) ?? Data())
        let answer = Self.state.withLock {
            $0.received.append(received)
            return $0.answers.count > 1 ? $0.answers.removeFirst() : $0.answers[0]
        }
        switch answer {
        case .http(let status, let body, let headers):
            respond(status: status, body: Data(body.utf8), headers: headers)
        case .redirect(let url):
            let response = HTTPURLResponse(
                url: request.url!, statusCode: 307, httpVersion: nil, headerFields: ["Location": url.absoluteString]
            )!
            var next = request
            next.url = url
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            respond(status: 307, body: Data())
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .never:
            break
        }
    }

    private func respond(status: Int, body: Data, headers: [String: String] = [:]) {
        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func readAll(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            data.append(contentsOf: buffer[..<count])
        }
        return data
    }
}

/// One part of a parsed multipart body.
struct FormPart: Equatable {
    let headers: [String: String]
    let body: Data

    var name: String? { parameter("name") }
    var filename: String? { parameter("filename") }
    var text: String { String(decoding: body, as: UTF8.self) }

    private func parameter(_ key: String) -> String? {
        headers["Content-Disposition"]?.components(separatedBy: "; ")
            .first { $0.hasPrefix("\(key)=") }?
            .dropFirst(key.count + 1).trimmingCharacters(in: ["\""])
    }

    /// Returns nil when the body does not follow the multipart format exactly.
    static func parse(_ data: Data, contentType: String) -> [FormPart]? {
        let prefix = "multipart/form-data; boundary="
        guard contentType.hasPrefix(prefix) else { return nil }
        let delimiter = Data("\r\n--\(contentType.dropFirst(prefix.count))".utf8)
        var rest = Data("\r\n".utf8) + data
        guard let first = rest.range(of: delimiter), first.lowerBound == rest.startIndex else { return nil }
        rest = Data(rest[first.upperBound...])

        var parts: [FormPart] = []
        while rest != Data("--\r\n".utf8) {
            guard rest.starts(with: Data("\r\n".utf8)), let headerEnd = rest.range(of: Data("\r\n\r\n".utf8)),
                  let next = rest.range(of: delimiter, in: headerEnd.upperBound..<rest.endIndex) else { return nil }
            var headers: [String: String] = [:]
            let lines = String(decoding: rest[2..<headerEnd.lowerBound], as: UTF8.self)
            for line in lines.components(separatedBy: "\r\n") {
                let pair = line.components(separatedBy: ": ")
                headers[pair[0]] = pair.dropFirst().joined(separator: ": ")
            }
            parts.append(FormPart(headers: headers, body: Data(rest[headerEnd.upperBound..<next.lowerBound])))
            rest = Data(rest[next.upperBound...])
        }
        return parts
    }
}
