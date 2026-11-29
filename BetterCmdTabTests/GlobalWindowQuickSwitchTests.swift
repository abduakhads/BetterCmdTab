import AppKit
import CoreGraphics
import Testing
@testable import BetterCmdTab

@MainActor
@Suite("Global window quick-tap switching")
struct GlobalWindowQuickSwitchTests {

    private func row(
        pid: pid_t = NSRunningApplication.current.pid,
        wid: CGWindowID,
        title: String = "",
        isMinimized: Bool = false
    ) -> SwitcherRow {
        SwitcherRow(
            app: .current,
            window: nil,
            windowTitle: title,
            isMinimized: isMinimized,
            cgWindowID: wid
        )
    }

    // MARK: - 1. Switching between two windows belonging to different applications

    @Test("quick ⌘Tab switches to the globally previous window across different apps")
    func switchesBetweenDifferentApps() {
        let tracker = WindowMRUTracker()
        // History (oldest → newest): Finder A (4), Chrome B (2), VS Code A (3), Chrome A (1)
        tracker.bump(pid: 300, wid: 4)
        tracker.bump(pid: 100, wid: 2)
        tracker.bump(pid: 200, wid: 3)
        tracker.bump(pid: 100, wid: 1)

        // Unsorted catalog input (e.g. grouped by app) gets sorted by global MRU.
        let unsorted = [row(wid: 1), row(wid: 2), row(wid: 3), row(wid: 4)]
        let sortedWids = tracker.sortRowsGlobally(unsorted).map(\.cgWindowID)
        #expect(sortedWids == [1, 3, 2, 4])

        let active = PrimedSelection.resolveActiveWindowID(
            prefetchedWindowID: nil,
            globalOrderHead: tracker.globalOrder.first,
            globalOrderHeadPid: tracker.pid(for: 1),
            frontPid: 100,
            firstCandidateWid: sortedWids.first,
            firstCandidatePid: 100
        )
        #expect(active == 1)

        let targetIdx = PrimedSelection.globalWindowTargetIndex(
            candidateWindowIDs: sortedWids,
            activeWindowID: active,
            step: 1
        )
        #expect(targetIdx == 1)
        #expect(sortedWids[targetIdx!] == 3)
    }

    // MARK: - 2. Switching between two windows belonging to the same application

    @Test("quick ⌘Tab switches between two windows belonging to the same app")
    func switchesBetweenWindowsOfSameApp() {
        let tracker = WindowMRUTracker()
        // History (oldest → newest): VS Code A (3), Chrome B (2), Chrome A (1)
        tracker.bump(pid: 200, wid: 3)
        tracker.bump(pid: 100, wid: 2)
        tracker.bump(pid: 100, wid: 1)

        let sortedWids = tracker.sortRowsGlobally([row(wid: 1), row(wid: 2), row(wid: 3)]).map(\.cgWindowID)
        #expect(sortedWids == [1, 2, 3])

        let targetIdx = PrimedSelection.globalWindowTargetIndex(
            candidateWindowIDs: sortedWids,
            activeWindowID: 1,
            step: 1
        )
        #expect(targetIdx == 1)
        #expect(sortedWids[targetIdx!] == 2)
    }

    @Test("quick-switch filter config strips pins, non-MRU sorts, and windowless rows while keeping visibility rules")
    func quickSwitchFilterConfigPreservesPureWindowMRU() {
        let base = CatalogFilter.Config(
            hideModes: ["com.example.hidden": .always],
            excludedTitleFragments: ["com.example.app": ["secret"]],
            pinned: ["com.apple.finder"],
            showMinimized: false,
            showHidden: false,
            showWindowless: true,
            spaceScope: .currentSpace,
            sortOrder: .alphabetical,
            sinkHiddenApps: true,
            sinkMinimizedWindows: true,
            excludedPid: nil,
            excludedBundleID: nil
        )
        let quick = base.forGlobalWindowQuickSwitch
        #expect(quick.pinned.isEmpty)
        #expect(quick.sortOrder == .mru)
        #expect(!quick.showWindowless)
        #expect(quick.hideModes == base.hideModes)
        #expect(quick.excludedTitleFragments == base.excludedTitleFragments)
        #expect(!quick.showMinimized)
        #expect(!quick.showHidden)
        #expect(quick.spaceScope == .currentSpace)
        // Base config for the full switcher remains untouched.
        #expect(base.pinned == ["com.apple.finder"])
        #expect(base.sortOrder == .alphabetical)
    }

    // MARK: - 3. Toggling repeatedly between the last two active windows

    @Test("repeated quick ⌘Tab toggles back and forth between the last two active windows globally")
    func togglesRepeatedlyBetweenLastTwoWindows() {
        let tracker = WindowMRUTracker()
        // Example from spec: Chrome A (1), VS Code A (3), Chrome B (2), Finder A (4)
        tracker.bump(pid: 300, wid: 4)
        tracker.bump(pid: 100, wid: 2)
        tracker.bump(pid: 200, wid: 3)
        tracker.bump(pid: 100, wid: 1)

        let allRows = [row(wid: 1), row(wid: 2), row(wid: 3), row(wid: 4)]
        let widToPid: [CGWindowID: pid_t] = [1: 100, 2: 100, 3: 200, 4: 300]

        func quickTap() -> CGWindowID {
            let ordered = tracker.sortRowsGlobally(allRows).map(\.cgWindowID)
            let active = tracker.globalOrder.first
            let idx = PrimedSelection.globalWindowTargetIndex(
                candidateWindowIDs: ordered,
                activeWindowID: active,
                step: 1
            )!
            let picked = ordered[idx]
            tracker.bump(pid: widToPid[picked]!, wid: picked)
            return picked
        }

        // Tap 1: Chrome A (1) → VS Code A (3)
        #expect(quickTap() == 3)
        // Tap 2: VS Code A (3) → Chrome A (1)
        #expect(quickTap() == 1)
        // Tap 3: Chrome A (1) → VS Code A (3)
        #expect(quickTap() == 3)
        // Tap 4: VS Code A (3) → Chrome A (1)
        #expect(quickTap() == 1)
        #expect(tracker.globalOrder == [1, 3, 2, 4])
    }

    @Test("repeated quick ⌘Tab toggles between two windows of the same application")
    func togglesRepeatedlyWithinSameApp() {
        let tracker = WindowMRUTracker()
        tracker.bump(pid: 200, wid: 3)
        tracker.bump(pid: 100, wid: 2)
        tracker.bump(pid: 100, wid: 1)

        let allRows = [row(wid: 1), row(wid: 2), row(wid: 3)]
        let widToPid: [CGWindowID: pid_t] = [1: 100, 2: 100, 3: 200]

        func quickTap() -> CGWindowID {
            let ordered = tracker.sortRowsGlobally(allRows).map(\.cgWindowID)
            let idx = PrimedSelection.globalWindowTargetIndex(
                candidateWindowIDs: ordered,
                activeWindowID: tracker.globalOrder.first,
                step: 1
            )!
            let picked = ordered[idx]
            tracker.bump(pid: widToPid[picked]!, wid: picked)
            return picked
        }

        #expect(quickTap() == 2)
        #expect(quickTap() == 1)
        #expect(quickTap() == 2)
        #expect(quickTap() == 1)
    }

    @Test("windowless frontmost app lands on the most recent window without skipping index 0")
    func windowlessFrontmostAppSelectsFirstCandidate() {
        let tracker = WindowMRUTracker()
        tracker.bump(pid: 100, wid: 1)
        tracker.bump(pid: 200, wid: 3)
        // Frontmost app is pid 300 (windowless Finder).
        let active = PrimedSelection.resolveActiveWindowID(
            prefetchedWindowID: nil,
            globalOrderHead: tracker.globalOrder.first,
            globalOrderHeadPid: tracker.pid(for: 3),
            frontPid: 300,
            firstCandidateWid: 3,
            firstCandidatePid: 200
        )
        #expect(active == nil)
        let idx = PrimedSelection.globalWindowTargetIndex(
            candidateWindowIDs: [3, 1],
            activeWindowID: active,
            step: 1
        )
        #expect(idx == 0)
    }

    // MARK: - 4. Removing a closed window from MRU history

    @Test("removing a closed window purges it from global and per-app MRU history")
    func removesClosedWindowFromMRU() {
        let tracker = WindowMRUTracker()
        tracker.bump(pid: 100, wid: 1)
        tracker.bump(pid: 200, wid: 3)
        tracker.bump(pid: 100, wid: 2)
        // Order: [2, 3, 1]. Close window 3.
        tracker.removeWindow(3)
        #expect(tracker.globalOrder == [2, 1])
        #expect(tracker.pid(for: 3) == nil)
        #expect(tracker.mostRecentWindow(forPid: 200) == nil)

        // Next quick ⌘Tab from window 2 now goes directly to window 1.
        let idx = PrimedSelection.globalWindowTargetIndex(
            candidateWindowIDs: tracker.globalOrder,
            activeWindowID: tracker.globalOrder.first,
            step: 1
        )
        #expect(idx == 1)
        #expect(tracker.globalOrder[idx!] == 1)
    }

    @Test("reconciling live windows for a pid prunes closed windows without disturbing other apps or live windows")
    func reconcilesClosedWindowsForPid() {
        let tracker = WindowMRUTracker()
        tracker.bump(pid: 100, wid: 1)
        tracker.bump(pid: 200, wid: 3)
        tracker.bump(pid: 100, wid: 2)
        // Window 1 closed; window 2 remains live. App 200's window 3 is untouched.
        tracker.reconcileWindows(forPid: 100, liveWindowIDs: [2])
        #expect(tracker.globalOrder == [2, 3])
        #expect(tracker.mostRecentWindow(forPid: 100) == 2)
        #expect(tracker.mostRecentWindow(forPid: 200) == 3)
    }

    // MARK: - 5. Handling an application terminating

    @Test("terminating an application purges all of its windows from global MRU history")
    func handlesApplicationTermination() {
        let tracker = WindowMRUTracker()
        tracker.bump(pid: 300, wid: 4)
        tracker.bump(pid: 100, wid: 1)
        tracker.bump(pid: 200, wid: 3)
        tracker.bump(pid: 100, wid: 2)
        // Terminate app 100 (owns windows 1 and 2).
        tracker.removeApp(pid: 100)
        #expect(tracker.globalOrder == [3, 4])
        #expect(tracker.mostRecentWindow(forPid: 100) == nil)
        #expect(tracker.pid(for: 1) == nil)
        #expect(tracker.pid(for: 2) == nil)
        #expect(tracker.pid(for: 3) == 200)
    }

    // MARK: - 6. Handling a window becoming unavailable

    @Test("skips unavailable candidates and selects the next live window")
    func skipsUnavailableWindowGracefully() {
        let candidates: [CGWindowID] = [1, 3, 2, 4]
        // Window 3 became unavailable; quick ⌘Tab from 1 skips 3 and picks 2.
        let forwardIdx = PrimedSelection.globalWindowTargetIndex(
            candidateWindowIDs: candidates,
            activeWindowID: 1,
            step: 1,
            isAvailable: { candidates[$0] != 3 }
        )
        #expect(forwardIdx == 2)
        #expect(candidates[forwardIdx!] == 2)

        // Reverse quick ⌘⇧Tab from 1 skips unavailable 4 and picks 2.
        let backwardIdx = PrimedSelection.globalWindowTargetIndex(
            candidateWindowIDs: candidates,
            activeWindowID: 1,
            step: -1,
            isAvailable: { candidates[$0] != 4 }
        )
        #expect(backwardIdx == 2)

        // Returns nil gracefully when no candidate is available.
        let noneIdx = PrimedSelection.globalWindowTargetIndex(
            candidateWindowIDs: candidates,
            activeWindowID: 1,
            step: 1,
            isAvailable: { _ in false }
        )
        #expect(noneIdx == nil)
        #expect(!WindowMRUTracker.isWindowLiveOnServer(0))
    }

    // MARK: - 7. Ensuring holding ⌘Tab still opens the existing switcher

    @Test("holding ⌘Tab presents the existing switcher on reveal timer")
    func holdingCmdTabOpensExistingSwitcher() {
        let holdHeld = !SwitcherController.holdReleaseMissed(
            session: [.maskCommand],
            hid: [.maskCommand],
            secureInputActive: false,
            liveTriggerHeld: true,
            scopedMask: nil,
            appMask: .maskCommand,
            windowMask: .maskCommand
        )
        #expect(holdHeld)
        #expect(SwitcherController.shouldPresentOnRevealTimer(
            phase: .primed,
            primedByHeldChord: true,
            scopedChord: false,
            quickReleaseParksSticky: false,
            holdReleaseMissed: !holdHeld
        ))
    }

    // MARK: - 8. Ensuring a quick tap does not accidentally trigger the full switcher

    @Test("quick tap commits without presenting the full switcher even if reveal timer races release")
    func quickTapDoesNotTriggerFullSwitcher() {
        let missed = SwitcherController.holdReleaseMissed(
            session: [],
            hid: [],
            secureInputActive: false,
            liveTriggerHeld: false,
            scopedMask: nil,
            appMask: .maskCommand,
            windowMask: .maskCommand
        )
        #expect(missed)
        #expect(!SwitcherController.shouldPresentOnRevealTimer(
            phase: .primed,
            primedByHeldChord: true,
            scopedChord: false,
            quickReleaseParksSticky: false,
            holdReleaseMissed: missed
        ))
        // Already committed to idle → reveal timer is a no-op.
        #expect(!SwitcherController.shouldPresentOnRevealTimer(
            phase: .idle,
            primedByHeldChord: true,
            scopedChord: false,
            quickReleaseParksSticky: false,
            holdReleaseMissed: false
        ))
    }

    // MARK: - 9. Handling rapid consecutive keyboard presses

    @Test("rapid Tab presses during primed phase accumulate steps independently of app count")
    func rapidPrimedPressesAccumulateSteps() {
        let step1 = SwitcherController.nextQuickTapStep(currentDelta: nil, pressDelta: 1)
        let step2 = SwitcherController.nextQuickTapStep(currentDelta: step1, pressDelta: 1)
        let step3 = SwitcherController.nextQuickTapStep(currentDelta: step2, pressDelta: 1)
        #expect(step1 == 1)
        #expect(step2 == 2)
        #expect(step3 == 3)

        let candidates: [CGWindowID] = [1, 2, 3, 4]
        let idx = PrimedSelection.globalWindowTargetIndex(
            candidateWindowIDs: candidates,
            activeWindowID: 1,
            step: step2
        )
        #expect(idx == 2)
        #expect(candidates[idx!] == 3)

        // Reverse tap starts at -1, and forwarding back cancels to 0.
        let back1 = SwitcherController.nextQuickTapStep(currentDelta: nil, pressDelta: -1)
        #expect(back1 == -1)
        #expect(SwitcherController.nextQuickTapStep(currentDelta: back1, pressDelta: 1) == 0)
    }

    @Test("out-of-order async focus resolves slot behind newer activations and stale leave reads are ignored")
    func rapidFocusOrderingAndStaleLeaveGuard() {
        let tracker = WindowMRUTracker()
        tracker.bump(pid: 300, wid: 4)
        let epoch1 = tracker.allocateEpoch()
        let epoch2 = tracker.allocateEpoch()
        // Newer activation (epoch2, wid 20) resolves before slower prior activation (epoch1, wid 10).
        tracker.bump(pid: 200, wid: 20, epoch: epoch2)
        tracker.bump(pid: 100, wid: 10, epoch: epoch1)
        #expect(tracker.globalOrder == [20, 10, 4])

        // Stale retry with epoch1 cannot demote wid 20 or overwrite a newer wid 10 epoch.
        let epoch3 = tracker.allocateEpoch()
        tracker.bump(pid: 100, wid: 10, epoch: epoch3)
        #expect(tracker.globalOrder == [10, 20, 4])
        tracker.bump(pid: 200, wid: 20, epoch: epoch2)
        #expect(tracker.globalOrder == [10, 20, 4])

        // Pending commit guard rejects stale leave reads from the previous window.
        #expect(SwitcherController.shouldIgnoreStaleLeaveFocus(
            pid: 100,
            wid: 1,
            pendingPid: 200,
            previousPid: 100,
            previousWid: 1
        ))
        // Same-app window switch: rejects stale read still returning previousWid.
        #expect(SwitcherController.shouldIgnoreStaleLeaveFocus(
            pid: 100,
            wid: 1,
            pendingPid: 100,
            previousPid: 100,
            previousWid: 1
        ))
        // Allows genuine focus on the newly committed target window.
        #expect(!SwitcherController.shouldIgnoreStaleLeaveFocus(
            pid: 200,
            wid: 3,
            pendingPid: 200,
            previousPid: 100,
            previousWid: 1
        ))
    }

    @Test("seeding unseen windows preserves existing MRU front and avoids duplicates")
    func seedingUnseenPreservesExistingMRU() {
        let tracker = WindowMRUTracker()
        tracker.bump(pid: 100, wid: 1)
        tracker.bump(pid: 200, wid: 3)
        tracker.seedUnseen(windows: [(100, 1), (100, 2), (200, 3), (300, 4)])
        #expect(tracker.globalOrder == [3, 1, 2, 4])
    }

    @Test("WindowServer front-window lookup picks the topmost valid window for the frontmost pid")
    func frontmostOnScreenWindowIDLookup() {
        let entries: [NSDictionary] = [
            [kCGWindowOwnerPID as String: pid_t(100), kCGWindowNumber as String: 999], // helper/overlay not in validWids
            [kCGWindowOwnerPID as String: pid_t(200), kCGWindowNumber as String: 20],
            [kCGWindowOwnerPID as String: pid_t(100), kCGWindowNumber as String: 12],
            [kCGWindowOwnerPID as String: pid_t(100), kCGWindowNumber as String: 11],
        ]
        let found = WindowMRUTracker.firstMatchingOnScreenWindowID(
            entries: entries,
            forPid: 100,
            validWids: [11, 12]
        )
        #expect(found == 12)
    }

    @Test("hold ⌘Tab reveal selects same global next window (same-app and cross-app) under MRU")
    func holdCmdTabRevealSelectsGlobalNextWindow() {
        let panelWids: [CGWindowID] = [3739, 4873, 5135]

        // Same-app second window is globally next after active 3739 -> selects index 1.
        #expect(PrimedSelection.globalWindowRevealIndex(
            candidateWindowIDs: panelWids,
            targetWindowID: 4873,
            isScoped: false,
            applicationsCollapseActive: false,
            sortOrder: .mru,
            isAppSwitchingSession: true
        ) == 1)

        // Cross-app window is globally next -> selects index 2.
        #expect(PrimedSelection.globalWindowRevealIndex(
            candidateWindowIDs: panelWids,
            targetWindowID: 5135,
            isScoped: false,
            applicationsCollapseActive: false,
            sortOrder: .mru,
            isAppSwitchingSession: true
        ) == 2)

        // Falls back to nil for scoped opens, collapsed app mode, non-MRU sort, or gesture opens.
        #expect(PrimedSelection.globalWindowRevealIndex(
            candidateWindowIDs: panelWids,
            targetWindowID: 4873,
            isScoped: true,
            applicationsCollapseActive: false,
            sortOrder: .mru,
            isAppSwitchingSession: true
        ) == nil)
        #expect(PrimedSelection.globalWindowRevealIndex(
            candidateWindowIDs: panelWids,
            targetWindowID: 4873,
            isScoped: false,
            applicationsCollapseActive: true,
            sortOrder: .mru,
            isAppSwitchingSession: true
        ) == nil)
        #expect(PrimedSelection.globalWindowRevealIndex(
            candidateWindowIDs: panelWids,
            targetWindowID: 4873,
            isScoped: false,
            applicationsCollapseActive: false,
            sortOrder: .alphabetical,
            isAppSwitchingSession: true
        ) == nil)
        #expect(PrimedSelection.globalWindowRevealIndex(
            candidateWindowIDs: panelWids,
            targetWindowID: 4873,
            isScoped: false,
            applicationsCollapseActive: false,
            sortOrder: .mru,
            isAppSwitchingSession: false
        ) == nil)
        #expect(PrimedSelection.globalWindowRevealIndex(
            candidateWindowIDs: panelWids,
            targetWindowID: 9999,
            isScoped: false,
            applicationsCollapseActive: false,
            sortOrder: .mru,
            isAppSwitchingSession: true
        ) == nil)
    }
}
