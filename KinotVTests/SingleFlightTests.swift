import XCTest

final class SingleFlightTests: XCTestCase {
    func testSecondCallerWaitsForFirstResult() {
        let flight = SingleFlight<String>()
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let joined = DispatchSemaphore(value: 0)
        var workCalls = 0
        let lock = NSLock()

        let first = expectation(description: "первый")
        DispatchQueue.global().async {
            let value = flight.run("a") {
                lock.withLock { workCalls += 1 }
                started.signal()
                release.wait()
                return "готово"
            }
            XCTAssertEqual(value, "готово")
            first.fulfill()
        }

        started.wait()
        flight.onWait = { joined.signal() }
        let second = expectation(description: "второй")
        DispatchQueue.global().async {
            let value = flight.run("a") {
                lock.withLock { workCalls += 1 }
                return "не должно случиться"
            }
            XCTAssertEqual(value, "готово")
            second.fulfill()
        }

        joined.wait()
        release.signal()
        wait(for: [first, second], timeout: 5)
        XCTAssertEqual(lock.withLock { workCalls }, 1)
    }

    func testDifferentKeysDownloadSeparately() {
        let flight = SingleFlight<Int>()
        var workCalls = 0

        XCTAssertEqual(flight.run("a") { workCalls += 1; return 1 }, 1)
        XCTAssertEqual(flight.run("b") { workCalls += 1; return 2 }, 2)
        XCTAssertEqual(workCalls, 2)
    }

    func testSequentialCallsDoNotReuseFinishedWork() {
        let flight = SingleFlight<Int>()
        var workCalls = 0

        XCTAssertEqual(flight.run("a") { workCalls += 1; return 1 }, 1)
        XCTAssertEqual(flight.run("a") { workCalls += 1; return 2 }, 2)
        XCTAssertEqual(workCalls, 2)
    }

    func testNilResultReachesEveryWaiter() {
        let flight = SingleFlight<Int>()
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let joined = DispatchSemaphore(value: 0)

        let first = expectation(description: "первый")
        DispatchQueue.global().async {
            XCTAssertNil(flight.run("a") {
                started.signal()
                release.wait()
                return nil
            })
            first.fulfill()
        }

        started.wait()
        flight.onWait = { joined.signal() }
        let second = expectation(description: "второй")
        DispatchQueue.global().async {
            XCTAssertNil(flight.run("a") { 42 })
            second.fulfill()
        }

        joined.wait()
        release.signal()
        wait(for: [first, second], timeout: 5)
    }
}
