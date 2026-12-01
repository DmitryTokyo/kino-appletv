import XCTest

/// `SO_NOSIGPIPE` на клиентском сокете прокси: обрыв соединения плеером не
/// убивает процесс. Тест офлайн, на паре связанных сокетов, без сети.
final class SocketOptionsTests: XCTestCase {
    func testOptionIsSet() throws {
        var pair: [Int32] = [-1, -1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0)
        defer { pair.forEach { if $0 >= 0 { close($0) } } }

        XCTAssertTrue(SocketOptions.ignoreSIGPIPE(pair[0]))

        var value: Int32 = 0
        var size = socklen_t(MemoryLayout<Int32>.size)
        XCTAssertEqual(getsockopt(pair[0], SOL_SOCKET, SO_NOSIGPIPE, &value, &size), 0)
        XCTAssertEqual(value, 1)
    }

    /// Без опции этот `send` убивает тестовый процесс сигналом (код 141), с
    /// опцией — возвращает `-1` и `EPIPE`, и тест доходит до проверок.
    func testSendToClosedPeerReturnsEPIPE() throws {
        var pair: [Int32] = [-1, -1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0)
        defer { pair.forEach { if $0 >= 0 { close($0) } } }

        XCTAssertTrue(SocketOptions.ignoreSIGPIPE(pair[0]))

        // Клиент (плеер) закрыл соединение до ответа.
        close(pair[1])
        pair[1] = -1

        let bytes = [UInt8](repeating: 0x41, count: 4096)
        var failure: Int32?
        for _ in 0..<8 {
            let sent = bytes.withUnsafeBytes { send(pair[0], $0.baseAddress, $0.count, 0) }
            if sent < 0 {
                failure = errno
                break
            }
        }

        XCTAssertEqual(failure, EPIPE)
    }
}
