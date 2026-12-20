import Foundation
import MetricKit
import Darwin
import MachO

/// In-app crash journal. Sideloaded builds have no crash dashboard, so the app keeps its own:
///
/// - **stderr → session log.** Swift runtime errors («Fatal error: Index out of range…»,
///   «Unexpectedly found nil…») and SwiftUI warnings are written to stderr. It is redirected
///   to `session.log`, so the exact message survives the crash.
/// - **Breadcrumbs.** `CrashReporter.breadcrumb("…")` notes which screen was opened, in the same log.
/// - **Signal / exception handlers.** On SIGSEGV, SIGABRT, SIGTRAP (Swift traps) etc. the handler
///   writes the signal and a symbolicated backtrace to `crash.marker` using only async-signal-safe
///   calls, on its own stack (so a stack overflow is caught too), then lets the system crash as usual.
/// - **MetricKit.** iOS hands over its own crash diagnostics on a later launch; they are added too.
///
/// On the next launch a non-empty marker becomes a readable report, shown in a sheet
/// («Скопировать» / «Поделиться») and kept under Настройки → Дополнительно.
final class CrashReporter: NSObject, ObservableObject {
    static let shared = CrashReporter()

    struct Report: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let date: Date
    }

    /// The report to show once on launch after a crash.
    @Published var pendingReport: Report?

    private var isInstalled = false

    private static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("CrashReports", isDirectory: true)
    }

    private static var markerURL: URL { directory.appendingPathComponent("crash.marker") }
    private static var sessionLogURL: URL { directory.appendingPathComponent("session.log") }
    private static var previousLogURL: URL { directory.appendingPathComponent("previous-session.log") }
    private static var lastReportURL: URL { directory.appendingPathComponent("last-crash.txt") }

    // MARK: - Install

    func install() {
        guard !isInstalled else { return }
        isInstalled = true

        let fm = FileManager.default
        try? fm.createDirectory(at: Self.directory, withIntermediateDirectories: true)

        // 1. Turn what the previous run left behind into a report.
        let markerText = (try? String(contentsOf: Self.markerURL, encoding: .utf8)) ?? ""
        let markerDate = (try? fm.attributesOfItem(atPath: Self.markerURL.path)[.modificationDate] as? Date) ?? Date()
        let previousLog = (try? String(contentsOf: Self.sessionLogURL, encoding: .utf8)) ?? ""

        try? fm.removeItem(at: Self.previousLogURL)
        if fm.fileExists(atPath: Self.sessionLogURL.path) {
            try? fm.moveItem(at: Self.sessionLogURL, to: Self.previousLogURL)
        }

        if !markerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let report = Self.buildReport(cause: markerText, log: previousLog, date: markerDate)
            try? report.write(to: Self.lastReportURL, atomically: true, encoding: .utf8)
            pendingReport = Report(text: report, date: markerDate)
        }

        // 2. Fresh session: stderr into the session log, an empty marker ready for the handlers.
        redirectStandardError(to: Self.sessionLogURL.path)
        prepareMarker(at: Self.markerURL.path)
        installSignalHandlers()
        NSSetUncaughtExceptionHandler { exception in
            CrashReporter.writeException(exception)
        }

        MXMetricManager.shared.add(self)

        Self.breadcrumb("Запуск \(Self.appVersion) · iOS \(Self.systemVersion) · \(Self.deviceModel)")
    }

    /// The last saved report (Настройки → Дополнительно), if any.
    var lastReport: Report? {
        guard let text = try? String(contentsOf: Self.lastReportURL, encoding: .utf8), !text.isEmpty else { return nil }
        let date = (try? FileManager.default.attributesOfItem(atPath: Self.lastReportURL.path)[.modificationDate] as? Date) ?? Date()
        return Report(text: text, date: date)
    }

    func deleteLastReport() {
        try? FileManager.default.removeItem(at: Self.lastReportURL)
        objectWillChange.send()
    }

    // MARK: - Breadcrumbs

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    /// Notes an event (screen opened, action) in the session log.
    static func breadcrumb(_ text: String) {
        let line = "[\(timeFormatter.string(from: Date()))] ▸ \(text)\n"
        fputs(line, stderr)
    }

    // MARK: - Report text

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    private static var systemVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return v.patchVersion > 0
            ? "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
            : "\(v.majorVersion).\(v.minorVersion)"
    }

    private static var deviceModel: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    private static func buildReport(cause: String, log: String, date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "d MMMM yyyy, HH:mm:ss"

        let logLines = log.split(separator: "\n", omittingEmptySubsequences: false)
        let tail = logLines.suffix(160).joined(separator: "\n")

        return """
        Отчёт о сбое Anixia
        Версия: \(appVersion) · iOS \(Self.systemVersion) · \(deviceModel)
        Время сбоя: \(df.string(from: date))

        ——— Причина ———
        \(demangleSymbols(in: cause).trimmingCharacters(in: .whitespacesAndNewlines))

        ——— Последние события (журнал сессии) ———
        \(tail.isEmpty ? "(пусто)" : demangleSymbols(in: tail))
        """
    }

    // MARK: - Swift symbol demangling (done on the next launch, never in the handler)

    private typealias SwiftDemangleFn = @convention(c) (
        UnsafePointer<CChar>?, Int, UnsafeMutablePointer<CChar>?, UnsafeMutablePointer<Int>?, UInt32
    ) -> UnsafeMutablePointer<CChar>?

    private static let swiftDemangle: SwiftDemangleFn? = {
        // RTLD_DEFAULT is ((void *)-2) on Darwin.
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "swift_demangle") else { return nil }
        return unsafeBitCast(sym, to: SwiftDemangleFn.self)
    }()

    private static let mangledPattern = try? NSRegularExpression(pattern: "_?\\$s[0-9A-Za-z_$]+")

    private static func demangleSymbols(in text: String) -> String {
        guard let regex = mangledPattern, let demangle = swiftDemangle else { return text }
        let ns = text as NSString
        var result = ""
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            var symbol = ns.substring(with: match.range)
            if symbol.hasPrefix("_") { symbol.removeFirst() }
            let readable: String = symbol.withCString { ptr in
                guard let out = demangle(ptr, strlen(ptr), nil, nil, 0) else { return symbol }
                defer { free(out) }
                return String(cString: out)
            }
            result += readable
            cursor = match.range.location + match.range.length
        }
        result += ns.substring(from: cursor)
        return result
    }

    // MARK: - Low-level setup

    private func redirectStandardError(to path: String) {
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        guard fd >= 0 else { return }
        dup2(fd, STDERR_FILENO)
        close(fd)
        setvbuf(stderr, nil, _IONBF, 0)
    }

    private func prepareMarker(at path: String) {
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        crashMarkerFD = fd

        // Header written only if the app actually crashes: where the app binary was loaded,
        // so raw addresses can still be matched to code.
        var header = "Сигнал / исключение (адрес загрузки Anixia: "
        if let image = _dyld_get_image_header(0) {
            header += String(format: "0x%lx, сдвиг 0x%lx", UInt(bitPattern: image), _dyld_get_image_vmaddr_slide(0))
        } else {
            header += "?"
        }
        header += ")\n"
        let bytes = Array(header.utf8)
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bytes.count)
        buffer.initialize(from: bytes, count: bytes.count)
        crashHeader = buffer
        crashHeaderLength = bytes.count

        _ = crashFrames  // allocate now, outside any signal handler
    }

    private func installSignalHandlers() {
        // A separate stack for the handler: on a stack overflow the main stack is gone.
        let altSize = Int(SIGSTKSZ) * 2
        if let mem = malloc(altSize) {
            var altStack = stack_t(ss_sp: mem, ss_size: altSize, ss_flags: 0)
            sigaltstack(&altStack, nil)
        }

        for sig in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE] {
            var action = sigaction()
            action.__sigaction_u = __sigaction_u(__sa_handler: anixCrashSignalHandler)
            action.sa_flags = SA_ONSTACK
            sigemptyset(&action.sa_mask)
            sigaction(sig, &action, nil)
        }
    }

    /// Uncaught Objective-C exception (UIKit / Foundation). Not a signal context: Foundation is fine here.
    private static func writeException(_ exception: NSException) {
        let fd = crashMarkerFD
        guard fd >= 0 else { return }
        var text = "Исключение: \(exception.name.rawValue)\n"
        text += "Причина: \(exception.reason ?? "—")\n"
        text += exception.callStackSymbols.joined(separator: "\n") + "\n"
        let bytes = Array(text.utf8)
        bytes.withUnsafeBytes { raw in
            _ = write(fd, raw.baseAddress, raw.count)
        }
        fsync(fd)
    }
}

// MARK: - MetricKit

extension CrashReporter: MXMetricManagerSubscriber {
    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        var parts: [String] = []
        for payload in payloads {
            for crash in payload.crashDiagnostics ?? [] {
                var text = "MetricKit: сбой"
                if let signal = crash.signal { text += ", сигнал \(signal)" }
                if let type = crash.exceptionType { text += ", тип исключения \(type)" }
                if let code = crash.exceptionCode { text += ", код \(code)" }
                if let reason = crash.terminationReason { text += "\nПричина завершения: \(reason)" }
                if let region = crash.virtualMemoryRegionInfo { text += "\nПамять: \(region)" }
                if let json = String(data: crash.callStackTree.jsonRepresentation(), encoding: .utf8) {
                    text += "\nСтек (JSON):\n\(json)"
                }
                parts.append(text)
            }
        }
        guard !parts.isEmpty else { return }
        let extra = parts.joined(separator: "\n\n")
        DispatchQueue.main.async {
            self.appendMetricKit(extra)
        }
    }

    private func appendMetricKit(_ text: String) {
        let block = "\n\n——— Диагностика iOS (MetricKit) ———\n\(text)"
        if let pending = pendingReport {
            let updated = pending.text + block
            try? updated.write(to: Self.lastReportURL, atomically: true, encoding: .utf8)
            pendingReport = Report(text: updated, date: pending.date)
        } else {
            let base = lastReport?.text ?? "Отчёт о сбое Anixia\nВерсия: \(Self.appVersion) · iOS \(Self.systemVersion) · \(Self.deviceModel)"
            let updated = base + block
            try? updated.write(to: Self.lastReportURL, atomically: true, encoding: .utf8)
            pendingReport = Report(text: updated, date: Date())
        }
    }
}

// MARK: - Async-signal-safe handler state
//
// Everything the handler touches is prepared in `install()`: the marker file descriptor, the
// header bytes and the frame buffer. The handler itself only calls write / backtrace / fsync.

private var crashMarkerFD: Int32 = -1
private var crashHeader: UnsafeMutablePointer<UInt8>?
private var crashHeaderLength: Int = 0
private let crashFrames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: 256)

private func writeStatic(_ fd: Int32, _ text: StaticString) {
    _ = write(fd, text.utf8Start, text.utf8CodeUnitCount)
}

private func anixCrashSignalHandler(_ sig: Int32) {
    let fd = crashMarkerFD
    if fd >= 0 {
        if let header = crashHeader {
            _ = write(fd, header, crashHeaderLength)
        }
        switch sig {
        case SIGSEGV: writeStatic(fd, "Сигнал: SIGSEGV (обращение к недоступной памяти)\n")
        case SIGBUS: writeStatic(fd, "Сигнал: SIGBUS (ошибка шины / выравнивания)\n")
        case SIGABRT: writeStatic(fd, "Сигнал: SIGABRT (аварийное завершение)\n")
        case SIGTRAP: writeStatic(fd, "Сигнал: SIGTRAP (ошибка Swift: nil, выход за границы, переполнение)\n")
        case SIGILL: writeStatic(fd, "Сигнал: SIGILL (недопустимая инструкция)\n")
        case SIGFPE: writeStatic(fd, "Сигнал: SIGFPE (арифметическая ошибка)\n")
        default: writeStatic(fd, "Сигнал: другой\n")
        }
        writeStatic(fd, "Стек вызовов:\n")
        let count = backtrace(crashFrames, 256)
        backtrace_symbols_fd(crashFrames, count, fd)
        fsync(fd)
    }
    // Hand over to the system so iOS still writes its own crash log.
    signal(sig, SIG_DFL)
    raise(sig)
}
