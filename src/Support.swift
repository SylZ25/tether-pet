import Foundation

// MARK: - Paths

enum TetherPaths {
    /// ~/.tether, or $TETHER_HOME when set (handy for testing or keeping several setups apart).
    static let dataDir: String = {
        if let custom = ProcessInfo.processInfo.environment["TETHER_HOME"], !custom.isEmpty {
            return expand(custom)
        }
        return "\(FileManager.default.homeDirectoryForCurrentUser.path)/.tether"
    }()

    static var agentsDir: String { "\(dataDir)/agents" }
    static var spritesDir: String { "\(dataDir)/sprites" }

    /// Creates the data folders. Everything else (settings, keys, logs) is written inside them.
    static func ensureDataDirs() {
        let fm = FileManager.default
        for dir in [dataDir, agentsDir] {
            try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        }
    }

    /// "~/x" → "/Users/me/x".
    static func expand(_ path: String) -> String {
        (path.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
    }
}

// MARK: - Finding command-line tools

enum ToolLocator {
    private static var cache: [String: String?] = [:]
    private static let lock = NSLock()

    /// The login shell's PATH (GUI apps start with a minimal one). Computed once.
    static let loginPath: String = {
        let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
        // Interactive login shell, so PATH set in .zshrc (nvm, conda…) counts too; markers skip any greeting it prints.
        let r = FocusGuard.run(shell, ["-ilc", "printf '__TETHER_PATH__%s__END__' \"$PATH\""], env: nil, cwd: nil, timeout: 5)
        let fallback = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        guard let a = r.out.range(of: "__TETHER_PATH__"),
              let b = r.out.range(of: "__END__", range: a.upperBound..<r.out.endIndex) else { return fallback }
        let p = String(r.out[a.upperBound..<b.lowerBound])
        return p.isEmpty ? fallback : "\(p):\(fallback)"
    }()

    /// Absolute path of `name`: an explicit path first, then common install folders, then the login shell's PATH.
    static func find(_ name: String, preferred: String = "", extraCandidates: [String] = []) -> String? {
        let fm = FileManager.default
        let pref = TetherPaths.expand(preferred)
        if !pref.isEmpty && fm.isExecutableFile(atPath: pref) { return pref }
        lock.lock()
        if let hit = cache[name] { lock.unlock(); return hit }
        lock.unlock()

        let home = fm.homeDirectoryForCurrentUser.path
        var dirs = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
        dirs += loginPath.split(separator: ":").map(String.init)
        let candidates = extraCandidates.map(TetherPaths.expand) + dirs.map { "\($0)/\(name)" }
        let found = candidates.first { fm.isExecutableFile(atPath: $0) }

        if found != nil {   // misses aren't cached: installing the tool later just works
            lock.lock()
            cache[name] = found
            lock.unlock()
        }
        return found
    }
}
