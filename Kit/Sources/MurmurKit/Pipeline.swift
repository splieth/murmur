import Foundation

/// Uploads queued audio to the sidecar and saves what comes back.
///
/// The app and the share extension each run their own pipeline with their
/// own background session, because only one process can use a background
/// session at a time.
public final class Pipeline: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    public enum Event: Sendable {
        case started(Job)
        case saved(Job, URL)
        case nothingHeard(Job)
        case failed(Job, Failure)
    }

    public static let maxAttempts = 3

    public let name: String
    public let queue: JobQueue

    private let server: @Sendable () -> Server?
    private let store: @Sendable () -> TranscriptStore?
    private let lostUploadGrace: Duration
    private let lock = NSLock()
    private var buffers: [Int: Data] = [:]
    /// Jobs this process is uploading, so the same one is never sent twice.
    private var active: Set<UUID> = []
    private var listener: (@Sendable (Event) -> Void)?
    private var backgroundCompletion: (@Sendable () -> Void)?
    private var session: URLSession!

    /// - Parameters:
    ///   - server: Read for every upload, so a changed address applies at once.
    ///   - store: Returns nil while there is nowhere to save. The text then
    ///     stays in the queue until `resume()` finds a store.
    public init(
        name: String,
        configuration: URLSessionConfiguration,
        queue: JobQueue,
        server: @escaping @Sendable () -> Server?,
        store: @escaping @Sendable () -> TranscriptStore?,
        lostUploadGrace: Duration = .seconds(3)
    ) {
        self.name = name
        self.lostUploadGrace = lostUploadGrace
        self.queue = queue
        self.server = server
        self.store = store
        super.init()
        let delegateQueue = OperationQueue()
        delegateQueue.maxConcurrentOperationCount = 1
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
    }

    public static func backgroundConfiguration(identifier: String, appGroup: String) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        configuration.sharedContainerIdentifier = appGroup
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = true
        // The sidecar sends nothing while it transcribes. A background
        // session restarts an upload that hits the request timeout, so the
        // timeout has to outlast the longest transcription.
        configuration.timeoutIntervalForRequest = 60 * 60
        configuration.timeoutIntervalForResource = 24 * 60 * 60
        return configuration
    }

    public func onEvent(_ listener: @escaping @Sendable (Event) -> Void) {
        lock.withLock { self.listener = listener }
    }

    /// Hands over the completion handler iOS passes to the app when it
    /// wakes it for this session.
    public func setBackgroundCompletion(_ completion: @escaping @Sendable () -> Void) {
        lock.withLock { backgroundCompletion = completion }
    }

    public func submit(_ job: Job) {
        guard lock.withLock({ active.insert(job.id).inserted }) else { return }
        var started = false
        defer {
            if !started { lock.withLock { _ = active.remove(job.id) } }
        }
        var job = job
        guard let server = server() else {
            fail(&job, Failure(message: "No server address is set.", retryable: true), countAttempt: false)
            return
        }
        do {
            let boundary = "murmur-\(UUID().uuidString)"
            let body = queue.bodyURL(for: job)
            try Multipart.writeBody(
                file: queue.audioURL(for: job), fileName: job.audioFileName, fields: server.formFields,
                boundary: boundary, to: body
            )
            let task = session.uploadTask(with: server.transcribeRequest(boundary: boundary), fromFile: body)
            task.taskDescription = job.id.uuidString
            job.state = .uploading
            job.owner = name
            try queue.update(job)
            task.resume()
            started = true
            emit(.started(job))
        } catch {
            fail(&job, Failure(message: error.localizedDescription, retryable: false), countAttempt: true)
        }
    }

    /// Ends the session once its uploads are done. The app does this with
    /// the share extension's session, which only one process may hold.
    public func invalidate() {
        session.finishTasksAndInvalidate()
    }

    /// Starts everything that is not on its way: new jobs, jobs that failed
    /// for a reason that may have passed, uploads this pipeline lost, and
    /// texts that could not be saved earlier.
    public func resume() async {
        let inFlight = await jobsInFlight()
        var maybeLost: [Job] = []
        for job in queue.jobs() where !inFlight.contains(job.id) {
            switch job.state {
            case .waiting:
                submit(job)
            case .uploading where job.owner == name:
                maybeLost.append(job)
            case .failed(let failure) where failure.retryable && job.attempts < Self.maxAttempts:
                submit(job)
            case .transcribed:
                deliver(job)
            default:
                break
            }
        }
        guard !maybeLost.isEmpty else { return }
        // An upload that finished while the app was not running is no longer
        // a task, and its result may still be on the way to the delegate.
        try? await Task.sleep(for: lostUploadGrace)
        let stillInFlight = await jobsInFlight()
        for job in maybeLost where !stillInFlight.contains(job.id) {
            // A cancelled upload has turned into a waiting job by now.
            if let current = queue.job(job.id), current.state == .uploading || current.state == .waiting {
                submit(current)
            }
        }
    }

    public func retry(_ job: Job) async {
        guard var job = queue.job(job.id), await !jobsInFlight().contains(job.id) else { return }
        job.attempts = 0
        if case .transcribed = job.state {
            deliver(job)
        } else {
            submit(job)
        }
    }

    public func delete(_ job: Job) async {
        queue.remove(job.id)
        for task in await session.allTasks where task.taskDescription == job.id.uuidString {
            task.cancel()
        }
    }

    private func jobsInFlight() async -> Set<UUID> {
        Set(await session.allTasks.compactMap { $0.taskDescription.flatMap(UUID.init(uuidString:)) })
    }

    // MARK: URLSession

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.withLock { buffers[dataTask.taskIdentifier, default: Data()].append(data) }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let body = lock.withLock { buffers.removeValue(forKey: task.taskIdentifier) } ?? Data()
        guard let id = task.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        lock.withLock { _ = active.remove(id) }
        guard var job = queue.job(id) else { return }
        try? FileManager.default.removeItem(at: queue.bodyURL(for: job))

        if let error {
            // iOS cancels the uploads of an app the user force-quits.
            if (error as? URLError)?.code == .cancelled {
                job.state = .waiting
                try? queue.update(job)
            } else {
                apply(Outcome(error: error), to: job)
            }
        } else if let response = task.response as? HTTPURLResponse {
            apply(Outcome(status: response.statusCode, body: body), to: job)
        } else {
            apply(.failed(Failure(message: "The sidecar did not answer.", retryable: true)), to: job)
        }
    }

    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let completion = lock.withLock {
            defer { backgroundCompletion = nil }
            return backgroundCompletion
        }
        if let completion {
            DispatchQueue.main.async(execute: completion)
        }
    }

    // MARK: Results

    private func apply(_ outcome: Outcome, to job: Job) {
        var job = job
        switch outcome {
        case .transcript(let text):
            do {
                try queue.storeTranscript(text, for: job)
                job.state = .transcribed
                try queue.update(job)
            } catch {
                fail(&job, Failure(message: error.localizedDescription, retryable: true), countAttempt: true)
                return
            }
            deliver(job)
        case .nothingHeard:
            queue.remove(job.id)
            emit(.nothingHeard(job))
        case .failed(let failure):
            fail(&job, failure, countAttempt: true)
        }
    }

    private func deliver(_ job: Job) {
        guard let store = store() else {
            emit(.failed(job, Failure(message: "iCloud Drive is not available.", retryable: true)))
            return
        }
        do {
            let url = try store.save(
                try queue.transcript(for: job), date: job.createdAt, title: job.title,
                metadata: queue.metadata(for: job)
            )
            queue.remove(job.id)
            emit(.saved(job, url))
        } catch {
            emit(.failed(job, Failure(
                message: "The transcript could not be saved: \(error.localizedDescription)",
                retryable: true
            )))
        }
    }

    private func fail(_ job: inout Job, _ failure: Failure, countAttempt: Bool) {
        job.state = .failed(failure)
        if countAttempt { job.attempts += 1 }
        try? queue.update(job)
        emit(.failed(job, failure))
    }

    private func emit(_ event: Event) {
        lock.withLock { listener }?(event)
    }
}
