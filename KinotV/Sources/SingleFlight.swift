import Foundation

/// Одна загрузка на адрес: пока первый качает, остальные ждут его результат.
///
/// `AVPlayer` просит один и тот же сегмент несколько раз подряд, пока не
/// получит ответ, и без общей загрузки каждый запрос тянул бы свои несколько
/// мегабайт. В журнале зависаний 06.12.2026 видно, как на один адрес ушло
/// тринадцать загрузок сразу, CDN закрыл соединение, и все они умерли с
/// `NSURLError -1005` в одну секунду.
///
/// `DispatchGroup` здесь вместо семафора: `group.wait()` отпускает всех, кто
/// ждал, а семафор будил бы только одного.
final class SingleFlight<Value> {
    private final class Job {
        let group = DispatchGroup()
        var value: Value?

        init() { group.enter() }
    }

    private let lock = NSLock()
    private var jobs: [String: Job] = [:]

    /// Только для тестов: вызывается, когда запрос встал ждать чужую загрузку.
    /// Без него тест не отличит «второй уже ждёт» от «второй ещё не дошёл».
    var onWait: (() -> Void)?

    /// `work` вызывается один раз на ключ, остальные ждут и получают тот же
    /// результат, в том числе `nil`.
    func run(_ key: String, _ work: () -> Value?) -> Value? {
        lock.lock()
        if let job = jobs[key] {
            lock.unlock()
            onWait?()
            job.group.wait()
            return job.value
        }
        let job = Job()
        jobs[key] = job
        lock.unlock()

        let value = work()

        lock.lock()
        job.value = value
        jobs[key] = nil
        lock.unlock()
        job.group.leave()
        return value
    }
}
