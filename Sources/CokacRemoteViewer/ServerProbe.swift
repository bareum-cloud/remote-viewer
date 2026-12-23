import Foundation

final class ServerProbe {
    enum Status: Equatable {
        case online, offline, unknownHTTP(Int), unknownNetwork(Int), invalidAddress

        init(http code: Int) {
            switch code {
            case 200, 401: self = .online
            case 502, 504: self = .offline
            default: self = .unknownHTTP(code)
            }
        }

        init(error: Error) {
            let failure = error as NSError
            switch (failure.domain, failure.code) {
            case (NSURLErrorDomain, NSURLErrorCannotConnectToHost), (NSURLErrorDomain, NSURLErrorTimedOut):
                self = .offline
            default: self = .unknownNetwork(failure.code)
            }
        }
    }

    typealias Check = (String, @escaping (Status) -> Void) -> (() -> Void)
    private let session: URLSession

    init() {
        session = URLSession(configuration: Self.configuration(), delegate: NoRedirect(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 4
        return config
    }

    static func request(address: String) -> URLRequest? {
        guard let origin = HostAddress.parse(address)?.origin else { return nil }
        var request = URLRequest(url: origin.appendingPathComponent("api/status"),
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        return request
    }

    @discardableResult
    func check(_ address: String, report: @escaping (Status) -> Void) -> (() -> Void) {
        guard let request = Self.request(address: address) else {
            DispatchQueue.main.async { report(.invalidAddress) }
            return {}
        }
        let task = session.dataTask(with: request) { _, response, error in
            let status: Status
            if let error { status = Status(error: error) }
            else if let http = response as? HTTPURLResponse { status = Status(http: http.statusCode) }
            else { status = .unknownNetwork(NSURLErrorBadServerResponse) }
            DispatchQueue.main.async { report(status) }
        }
        task.resume()
        return { task.cancel() }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}

/// 목록의 표시 상태와 주소 집합이 바뀌면 이전 조회를 취소한다. 콜백은 주 스레드에서 받는다.
final class ServerProbePoll {
    private let check: ServerProbe.Check
    private let interval: TimeInterval
    private var addresses: Set<String> = []
    private var generation = 0
    private var timer: Timer?
    private var pending: [String: () -> Void] = [:]
    private var statuses: [String: ServerProbe.Status] = [:]
    var onChange: (([String: ServerProbe.Status]) -> Void)?

    convenience init() {
        let probe = ServerProbe()
        self.init(interval: 15, check: probe.check)
    }

    init(interval: TimeInterval, check: @escaping ServerProbe.Check) {
        self.interval = interval
        self.check = check
    }

    deinit {
        timer?.invalidate()
        for cancel in pending.values { cancel() }
    }

    func update(addresses: [String], visible: Bool) {
        let next = visible ? Set(addresses) : []
        guard next != self.addresses else { return }
        timer?.invalidate()
        timer = nil
        self.addresses = next
        if !statuses.isEmpty {
            statuses = [:]
            onChange?(statuses)
        }
        tick()
        guard !next.isEmpty else { return }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func tick() {
        generation += 1
        let ticket = generation
        for cancel in pending.values { cancel() }
        pending = [:]
        for address in addresses {
            pending[address] = check(address) { [weak self] status in
                guard let self, generation == ticket else { return }
                pending.removeValue(forKey: address)
                guard statuses[address] != status else { return }
                statuses[address] = status
                onChange?(statuses)
            }
        }
    }
}
