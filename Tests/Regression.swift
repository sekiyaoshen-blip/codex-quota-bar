// Appended to a temporary copy of main.swift by scripts/test-runtime.py.
func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError(message) }
}

func awaitResult(_ condition: () -> Bool) {
    let deadline = Date().addingTimeInterval(5)
    while !condition(), Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    require(condition(), "Async operation did not finish")
}

func testProcessCapture() throws {
    let directory = FileManager.default.temporaryDirectory
    func scratchFiles() -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path))?
            .filter { $0.hasPrefix("quota-process-") } ?? [])
    }
    let before = scratchFiles()
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = ["-c", "/usr/bin/head -c 2097152 /dev/zero; /usr/bin/head -c 2097152 /dev/zero >&2"]
    let output = try CapturedProcess.run(process, timeout: 5)
    require(output.status == 0 && output.stdout.utf8.count == 1_048_576
            && output.stderr.utf8.count == 1_048_576, "Large output blocked or was unbounded")
    let hung = Process()
    hung.executableURL = URL(fileURLWithPath: "/bin/bash")
    hung.arguments = ["-c", "trap '' TERM; while :; do :; done"]
    let start = Date()
    do {
        _ = try CapturedProcess.run(hung, timeout: 0.1)
        fatalError("Hung process did not time out")
    } catch {
        require(!hung.isRunning && Date().timeIntervalSince(start) < 3, "Timeout did not terminate child")
    }
    let failed = Process()
    failed.executableURL = URL(fileURLWithPath: "/bin/bash")
    failed.arguments = ["-c", "printf 'fixture error' >&2; exit 7"]
    let failure = try CapturedProcess.run(failed)
    require(failure.status == 7 && failure.stderr == "fixture error", "Child failure was lost")
    require(scratchFiles() == before, "Process capture left temporary files")
    print("PASS: large stdout/stderr, timeout, failure, temporary-file cleanup")
}

func testUpdaterRetry() {
    let name = "quota-regression-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set("2.0", forKey: "skipped_update_version")
    var attempts = 0
    let updater = AutoUpdater(defaults: defaults, currentVersion: "1.0") { _ in
        attempts += 1
        if attempts == 1 { throw CocoaError(.fileReadUnknown) }
    }
    require(defaults.object(forKey: "skipped_update_version") == nil, "Legacy skip was not cleared")
    let now = Date()
    updater.finishCheck(result: .success("2.0"), at: now)
    require(attempts == 1, "Update was not attempted")
    updater.checkIfNeeded(now: now.addingTimeInterval(59))
    require(!updater.isChecking && attempts == 1, "Failed update retried too soon")
    updater.finishCheck(result: .success("2.0"), at: now.addingTimeInterval(3601))
    require(attempts == 2, "Same version cannot retry after failure")
    defaults.set(Date(), forKey: "last_check_time")
    updater.start()
    require(updater.checkTimer != nil, "Updater lacks an independent timer")
    updater.canUpdate = { false }
    updater.finishCheck(result: .success("3.0"), at: now.addingTimeInterval(7202))
    require(attempts == 2, "Update launched during a channel migration")
    updater.stop()
    updater.canUpdate = { true }
    updater.finishCheck(result: .success("3.0"), at: now.addingTimeInterval(7203))
    require(attempts == 2 && updater.checkTimer == nil, "Stopped updater still launched")
    print("PASS: update failure retry, hourly throttle, legacy skip, independent timer, stop")
}

func testSilentGeminiRetry() throws {
    _ = NSApplication.shared
    let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: fixture) }
    let agy = fixture.appendingPathComponent("agy")
    try #"""
    #!/bin/sh
    [ "$#" = 1 ] && [ "$1" = usage ] || exit 2
    /usr/bin/open -h >/dev/null 2>&1
    [ "$?" = 126 ] || exit 3
    /bin/cat "$0.data"
    [ ! -e "$0.offline" ]
    """#.write(to: agy, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: agy.path)
    let previousPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
    setenv("PATH", fixture.path + ":" + previousPath, 1)
    let delegate = AppDelegate()
    setenv("PATH", previousPath, 1)
    defer {
        delegate.geminiRefreshTimer?.invalidate()
        NSStatusBar.system.removeStatusItem(delegate.statusItem)
    }
    func writeQuota(_ percent: Int) throws {
        try "Gemini Models\tWeekly Limit Remaining\t\(percent)%\t1970-01-01T00:00:00Z\n"
            .write(to: agy.appendingPathExtension("data"), atomically: true, encoding: .utf8)
    }
    try writeQuota(45)
    delegate.refreshGeminiQuota()
    awaitResult { !delegate.geminiRefreshing }
    require(delegate.geminiWeekItem.title.contains("45%"), "Silent quota query failed")
    let offline = agy.appendingPathExtension("offline")
    try Data().write(to: offline)
    try writeQuota(19)
    delegate.geminiRefreshTimer?.fire()
    awaitResult { !delegate.geminiRefreshing }
    require(delegate.geminiWeekItem.title.contains("45%"), "Failed refresh overwrote prior quota")
    let delay = delegate.geminiRefreshTimer?.fireDate.timeIntervalSinceNow ?? 0
    require((55...61).contains(delay), "Failed query did not schedule a retry in one minute")
    try FileManager.default.removeItem(at: offline)
    delegate.geminiRefreshTimer?.fire()
    awaitResult { !delegate.geminiRefreshing }
    require(delegate.geminiWeekItem.title.contains("19%"), "Scheduled retry did not recover")
    print("PASS: Gemini silent query, blocked opener, retained quota and automatic retry")
}

func testMenusAndProviderRefresh() throws {
    _ = NSApplication.shared
    let delegate = AppDelegate()
    let gemini = AppDelegate.geminiWindows("Gemini Models\tWeekly Limit Remaining\t97%\t2026-12-08T07:21:49Z\nClaude and GPT models\tWeekly Limit Remaining\t100%\t1970-01-01T00:00:00Z")
    require(gemini["Weekly Limit Remaining"]?.remainingPercent == 97, "Incorrect Gemini quota group")
    delegate.configureMenu()
    delegate.configureClients()
    delegate.currentProvider = .official
    let snapshot = RateLimitSnapshot(fiveHour: nil,
        weekly: RateLimitWindow(usedPercent: 1, windowDurationMins: 10080, resetsAt: nil),
        resetCreditsCount: 2)
    let balance = DeepSeekBalanceSnapshot(currency: "CNY", total: 10)
    delegate.client.onSnapshot?(snapshot, false)
    delegate.deepSeekClient.onSnapshot?(balance)
    delegate.client.onStateChange?(.error("fixture offline"))
    delegate.deepSeekClient.onSnapshot?(balance)
    require(delegate.openAIHasError && !delegate.openAIUpdateItem.isHidden,
            "Other provider's success cleared OpenAI failure")
    require(delegate.weekItem.title.contains("上次数据")
            && delegate.statusItem.button!.title.hasPrefix("⚠︎"), "Stale data has no warning")
    delegate.currentProvider = .deepseek
    delegate.deepSeekClient.onStateChange?(.error("fixture offline"))
    delegate.client.onSnapshot?(snapshot, false)
    delegate.renderCurrentQuota()
    require(delegate.deepSeekHasError && !delegate.deepSeekUpdateItem.isHidden,
            "Cached redraw cleared DeepSeek failure")
    require(delegate.deepSeekBalanceItem.title.contains("上次数据"), "Stale balance not marked")
    delegate.deepSeekClient.onSnapshot?(balance)
    require(!delegate.deepSeekHasError && delegate.deepSeekUpdateItem.isHidden
            && !delegate.deepSeekBalanceItem.title.contains("上次数据"), "Recovery did not clear warning")

    let fixture = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CODEX_HOME"]!)
    let script = fixture.appendingPathComponent("skills/model-switch/scripts/codex-switch.sh")
    try FileManager.default.createDirectory(at: script.deletingLastPathComponent(), withIntermediateDirectories: true)
    try "#!/bin/bash\n/bin/cat \"$CODEX_HOME/fixture-status\"\n".write(to: script, atomically: true, encoding: .utf8)
    func provider(_ value: String) throws {
        try "模型 provider : \(value)\nDeepSeek vault: 已保存密钥\n"
            .write(to: fixture.appendingPathComponent("fixture-status"), atomically: true, encoding: .utf8)
    }
    try provider("official")
    delegate.startProviderMonitoring()
    awaitResult { !delegate.providerRefreshInProgress }
    require(delegate.currentProvider == .official, "Initial channel incorrect")
    require(delegate.providerRefreshTimer?.timeInterval == 15, "Refresh timer interval incorrect")
    try provider("deepseek")
    delegate.providerRefreshTimer?.fire()
    awaitResult { !delegate.providerRefreshInProgress }
    require(delegate.currentProvider == .deepseek,
            "External channel change did not update status")
    try provider("felixxxxx")
    delegate.menuWillOpen(delegate.statusItem.menu!)
    awaitResult { !delegate.providerRefreshInProgress }
    require(delegate.currentProvider == nil, "Opening menu did not refresh channel")
    try provider("official")
    delegate.refreshCurrentProvider()
    delegate.providerRefreshGeneration += 1
    awaitResult { !delegate.providerRefreshInProgress }
    require(delegate.currentProvider == nil, "Old status response overwrote newer switch")
    try "invalid status\n".write(to: fixture.appendingPathComponent("fixture-status"), atomically: true, encoding: .utf8)
    delegate.refreshCurrentProvider()
    awaitResult { !delegate.providerRefreshInProgress }
    require(delegate.currentProvider == nil && delegate.statusItem.button?.title == "—",
            "Failed channel query still displayed old channel")
    delegate.providerRefreshTimer?.invalidate()
    delegate.deepSeekClient.stop()
    NSStatusBar.system.removeStatusItem(delegate.statusItem)
    print("PASS: stale/recovered menu state, external channel polling, menu refresh, racing response")
}

do {
    try testProcessCapture()
    testUpdaterRetry()
    try testSilentGeminiRetry()
    try testMenusAndProviderRefresh()
    print("RUNTIME_REGRESSION_OK")
} catch {
    fputs("Regression failure: \(error)\n", stderr)
    exit(1)
}
