import Foundation

enum ClaudeUsage {
    static func decode(_ data: Data, at date: Date) -> Limits? {
        for line in data.split(separator: 10) {
            guard let event = try? JSONSerialization.jsonObject(with: line) as? JSON,
                event.str("type") == "control_response"
            else { continue }
            let envelope = event.obj("response")
            guard envelope.str("request_id") == "last-question-usage", envelope.str("subtype") == "success" else {
                continue
            }
            let result = envelope.obj("response")
            if result["rate_limits_available"] as? Bool == false { return Limits() }
            let windows = result.obj("rate_limits")
            var limits = Limits()
            for (key, minutes) in [("five_hour", 300), ("seven_day", 10080)] {
                let window = windows.obj(key)
                let raw = window.str("resets_at")
                let reset =
                    (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(raw))
                    ?? (try? Date.ISO8601FormatStyle().parse(raw))
                guard let reset else { continue }
                // get_usage는 0~100 범위의 백분율을 반환한다.
                limits.add(minutes, window["utilization"], Int(reset.timeIntervalSince1970), date)
            }
            return limits == Limits() ? nil : limits
        }
        return nil
    }

    // 인증 정보는 Claude Code가 관리하며 대화 요청 없이 한도만 조회한다.
    static func read() -> Limits? {
        guard let executable = Agent.claude.path else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = [
            "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--safe-mode",
            "--no-session-persistence",
        ]
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (Agent.search + [env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        p.environment = env
        let input = Pipe()
        let output = Pipe()
        p.standardInput = input
        p.standardOutput = output
        p.standardError = FileHandle.nullDevice
        do {
            let date = Date()
            let request =
                #"{"type":"control_request","request_id":"last-question-usage","request":{"subtype":"get_usage","skip_behaviors":true}}"#
            try p.run()
            DispatchQueue.global().asyncAfter(deadline: .now() + 15) { if p.isRunning { p.terminate() } }
            try input.fileHandleForWriting.write(contentsOf: Data((request + "\n").utf8))
            try input.fileHandleForWriting.close()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return decode(data, at: date)
        } catch {
            if p.isRunning { p.terminate() }
            return nil
        }
    }
}
