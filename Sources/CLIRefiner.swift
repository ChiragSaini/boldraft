import Foundation
import Darwin

enum CLIRefiner {
    static func clean(_ text: String, dictionary: String, provider: String, path: String, model: String, alternatives: [Recognition.Alternative] = []) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            try run(text, dictionary: dictionary, provider: provider, path: path, model: model, alternatives: alternatives)
        }.value
    }
    private static func run(_ text: String, dictionary: String, provider: String, path: String, model: String, alternatives: [Recognition.Alternative]) throws -> String {
        guard provider == "claude" || provider == "codex" else { throw URLError(.unsupportedURL) }
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let dirs = ["/opt/homebrew/bin", "\(home)/.local/bin", "\(home)/.npm-global/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        let candidates = path.isEmpty ? dirs.map { "\($0)/\(provider)" } : [(path as NSString).expandingTildeInPath]
        guard let executable = candidates.first(where: { $0.hasPrefix("/") && fm.isExecutableFile(atPath:$0) }) else { throw URLError(.fileDoesNotExist) }
        let dir = fm.temporaryDirectory.appendingPathComponent("voiceflow-\(UUID().uuidString)")
        try fm.createDirectory(at:dir, withIntermediateDirectories:false, attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:dir) }
        let prompt = try PolishingPrompt.instructions + "\n\n" + PolishingPrompt.input(transcript: text, dictionary: dictionary, alternatives: alternatives)
        let input = dir.appendingPathComponent("input"), output = dir.appendingPathComponent("output"), result = dir.appendingPathComponent("result")
        try Data(prompt.utf8).write(to:input)
        try Data().write(to:output)
        let inHandle = try FileHandle(forReadingFrom:input), outHandle = try FileHandle(forWritingTo:output)
        defer { try? inHandle.close(); try? outHandle.close() }
        let p = Process(); p.executableURL = URL(fileURLWithPath:executable); p.currentDirectoryURL = dir
        var env = ProcessInfo.processInfo.environment
        for k in ["OPENAI_API_KEY","CODEX_API_KEY","ANTHROPIC_API_KEY","ANTHROPIC_AUTH_TOKEN","ANTHROPIC_BASE_URL","OPENAI_BASE_URL","CLAUDE_CODE_USE_BEDROCK","CLAUDE_CODE_USE_VERTEX","CLAUDE_CODE_USE_FOUNDRY"] { env.removeValue(forKey:k) }
        env["PATH"] = (dirs + [URL(fileURLWithPath:executable).deletingLastPathComponent().path, env["PATH"] ?? ""]).joined(separator:":")
        p.environment = env
        if provider == "claude" {
            let mcp = dir.appendingPathComponent("mcp.json"); try Data("{\"mcpServers\":{}}".utf8).write(to:mcp)
            p.arguments = ["-p","--model",model.isEmpty ? "haiku" : model,"--tools","","--strict-mcp-config","--mcp-config",mcp.path,"--setting-sources","","--no-session-persistence","--max-turns","1","--output-format","text"]
        } else {
            var args = ["-a","never","-c","model_reasoning_effort=\"low\"","exec","--sandbox","read-only","--skip-git-repo-check","--ephemeral","--output-last-message",result.path]
            if !model.isEmpty { args += ["--model",model] }; args += ["-"]; p.arguments = args
        }
        p.standardInput = inHandle; p.standardOutput = outHandle; p.standardError = FileHandle.nullDevice
        try p.run()
        let timeout = min(60.0, 12 + Double(text.count) / 125)
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while p.isRunning && ProcessInfo.processInfo.systemUptime < deadline { Thread.sleep(forTimeInterval:0.05) }
        if p.isRunning { p.terminate(); Thread.sleep(forTimeInterval:0.15); if p.isRunning { kill(p.processIdentifier,SIGKILL) }; throw URLError(.timedOut) }
        guard p.terminationStatus == 0 else { throw URLError(.cannotParseResponse) }
        let value = try String(contentsOf:provider == "codex" ? result : output, encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= max(300,text.count * 3) else { throw URLError(.cannotParseResponse) }
        return value
    }
}
