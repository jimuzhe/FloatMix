import Foundation

/// Pure heuristics for collapsing browser/Electron/WebKit helper processes under a main app identity.
enum HelperProcessMerger {
    struct Identity: Equatable, Sendable {
        let canonicalBundleIdentifier: String
        let displayNameHint: String?
    }

    private struct Rule: Sendable {
        let prefix: String
        let canonical: String
        let name: String
    }

    private static let familyRules: [Rule] = [
        Rule(prefix: "com.google.Chrome", canonical: "com.google.Chrome", name: "Google Chrome"),
        Rule(prefix: "com.microsoft.edgemac", canonical: "com.microsoft.edgemac", name: "Microsoft Edge"),
        Rule(prefix: "com.brave.Browser", canonical: "com.brave.Browser", name: "Brave Browser"),
        Rule(prefix: "company.thebrowser.Browser", canonical: "company.thebrowser.Browser", name: "Arc"),
        Rule(prefix: "com.operasoftware.Opera", canonical: "com.operasoftware.Opera", name: "Opera"),
        Rule(prefix: "org.mozilla.firefox", canonical: "org.mozilla.firefox", name: "Firefox"),
        Rule(prefix: "com.apple.WebKit", canonical: "com.apple.WebKit", name: "WebKit"),
        Rule(prefix: "com.microsoft.VSCode", canonical: "com.microsoft.VSCode", name: "Visual Studio Code"),
        Rule(prefix: "com.github.Electron", canonical: "com.github.Electron", name: "Electron"),
        Rule(prefix: "com.spotify.client", canonical: "com.spotify.client", name: "Spotify")
    ]

    /// Bundle prefixes treated as internal / not useful for end-user mixer rows.
    static let hiddenBundlePrefixes: [String] = [
        "com.floatmix.",
        "com.apple.audio.",
        "com.apple.coreaudio",
        "com.apple.DriverKit",
        "com.apple.audio.Core-Audio-Driver-Service"
    ]

    static func isHiddenBundleIdentifier(_ bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return false }
        if hiddenBundlePrefixes.contains(where: { bundleIdentifier.hasPrefix($0) }) {
            return true
        }
        let lower = bundleIdentifier.lowercased()
        if lower.contains("coreaudiod") { return true }
        return false
    }

    static func canonicalIdentity(
        bundleIdentifier: String?,
        processDisplayName: String
    ) -> Identity? {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else {
            return nil
        }

        for rule in familyRules where bundleIdentifier.hasPrefix(rule.prefix) {
            return Identity(
                canonicalBundleIdentifier: rule.canonical,
                displayNameHint: rule.name
            )
        }

        if bundleIdentifier.lowercased().contains("helper") {
            let stripped = bundleIdentifier
                .replacingOccurrences(of: ".helper", with: "", options: [.caseInsensitive])
                .replacingOccurrences(of: "Helper", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            if !stripped.isEmpty, stripped != bundleIdentifier {
                return Identity(canonicalBundleIdentifier: stripped, displayNameHint: nil)
            }
        }

        if processDisplayName.localizedCaseInsensitiveContains("Helper") {
            let parts = bundleIdentifier.split(separator: ".")
            if parts.count >= 3 {
                let base = parts.dropLast().joined(separator: ".")
                return Identity(canonicalBundleIdentifier: base, displayNameHint: nil)
            }
        }

        return Identity(canonicalBundleIdentifier: bundleIdentifier, displayNameHint: nil)
    }

    /// Groups process rows by canonical bundle ID for UI aggregation.
    static func mergeKey(bundleIdentifier: String?, displayName: String, pid: pid_t) -> String {
        if let identity = canonicalIdentity(
            bundleIdentifier: bundleIdentifier,
            processDisplayName: displayName
        ) {
            return identity.canonicalBundleIdentifier
        }
        return "pid:\(pid)"
    }

    /// Collapse raw Core Audio process objects into logical apps.
    static func merge(processes: [DiscoveredAudioProcess]) -> [LogicalAudioApp] {
        var buckets: [String: [DiscoveredAudioProcess]] = [:]
        buckets.reserveCapacity(processes.count)

        for process in processes {
            let key = mergeKey(
                bundleIdentifier: process.bundleIdentifier,
                displayName: process.displayName,
                pid: process.pid
            )
            buckets[key, default: []].append(process)
        }

        var result: [LogicalAudioApp] = []
        result.reserveCapacity(buckets.count)

        for (key, members) in buckets {
            let sortedMembers = members.sorted {
                if $0.isRunningOutput != $1.isRunningOutput {
                    return $0.isRunningOutput && !$1.isRunningOutput
                }
                return $0.pid < $1.pid
            }
            let identity = canonicalIdentity(
                bundleIdentifier: sortedMembers.first?.bundleIdentifier,
                processDisplayName: sortedMembers.first?.displayName ?? ""
            )
            let displayName: String = {
                if let hint = identity?.displayNameHint, !hint.isEmpty {
                    return hint
                }
                // Prefer non-helper display names.
                if let preferred = sortedMembers.first(where: {
                    !$0.displayName.localizedCaseInsensitiveContains("Helper")
                }) {
                    return preferred.displayName
                }
                return sortedMembers.first?.displayName ?? key
            }()

            result.append(
                LogicalAudioApp(
                    id: key,
                    displayName: displayName,
                    canonicalBundleIdentifier: identity?.canonicalBundleIdentifier ?? (
                        key.hasPrefix("pid:") ? nil : key
                    ),
                    members: sortedMembers,
                    isRunningOutput: sortedMembers.contains(where: \.isRunningOutput)
                )
            )
        }

        return result.sorted {
            if $0.isRunningOutput != $1.isRunningOutput {
                return $0.isRunningOutput && !$1.isRunningOutput
            }
            return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }
}
