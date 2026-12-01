import Foundation

/// Параметры клиентских сокетов локального прокси.
///
/// `LocalStreamServer` отдаёт данные на сокет, принятый от плеера. Плеер рвёт
/// соединение когда угодно — перематывает, меняет вариант, закрывает экран.
/// Если `send` в такое соединение не накрыт `SO_NOSIGPIPE`, ядро шлёт процессу
/// `SIGPIPE`, и апка умирает с кодом 141 (128+13). Опция ставится на сокет,
/// поэтому глобальный `signal(SIGPIPE, SIG_IGN)` не нужен: `send` возвращает
/// `-1` и `EPIPE`, а обработчик ошибки уже есть.
enum SocketOptions {
    /// Ставит `SO_NOSIGPIPE` на сокет. Возвращает `false`, если опция не встала.
    @discardableResult
    static func ignoreSIGPIPE(_ socket: Int32) -> Bool {
        var on: Int32 = 1
        return setsockopt(
            socket,
            SOL_SOCKET,
            SO_NOSIGPIPE,
            &on,
            socklen_t(MemoryLayout<Int32>.size)
        ) == 0
    }
}
