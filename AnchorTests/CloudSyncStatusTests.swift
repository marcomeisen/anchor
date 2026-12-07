import CloudKit
import CoreData
import XCTest
@testable import Anchorit

@MainActor
final class CloudSyncStatusTests: XCTestCase {
    func testAvailableAccountWithoutNewEventDoesNotConfirmSync() {
        let status = CloudSyncStatusCenter()
        status.markReady()

        status.finishManualSyncCheck(eventsBefore: status.syncEventCount, isAccountAvailable: true)

        XCTAssertEqual(status.phase, .ready)
        XCTAssertEqual(status.detail, String(localized: "Abgleich noch nicht bestätigt"))
        XCTAssertFalse(status.hasCompletedImportThisSession)
    }

    func testEarlierSuccessfulEventDoesNotConfirmANewCheck() {
        let status = CloudSyncStatusCenter()
        status.apply(update(type: .export))

        status.finishManualSyncCheck(eventsBefore: status.syncEventCount, isAccountAvailable: true)

        XCTAssertEqual(status.phase, .ready)
        XCTAssertEqual(status.detail, String(localized: "Abgleich noch nicht bestätigt"))
    }

    func testManualCheckPreservesPendingLocalChange() {
        let status = CloudSyncStatusCenter()
        status.markLocalChangeSaved()
        let detail = status.detail
        let tooltip = status.tooltip

        status.finishManualSyncCheck(eventsBefore: status.syncEventCount, isAccountAvailable: true)

        XCTAssertEqual(status.phase, .pendingExport)
        XCTAssertEqual(status.detail, detail)
        XCTAssertEqual(status.tooltip, tooltip)
    }

    func testManualCheckPreservesRunningImport() {
        let status = CloudSyncStatusCenter()
        status.apply(update(type: .import, isRunning: true))
        let detail = status.detail

        status.finishManualSyncCheck(eventsBefore: status.syncEventCount, isAccountAvailable: true)

        XCTAssertEqual(status.phase, .syncing)
        XCTAssertEqual(status.detail, detail)
        XCTAssertFalse(status.hasCompletedImportThisSession)
    }

    func testManualCheckPreservesExportFailure() {
        let status = CloudSyncStatusCenter()
        status.apply(update(type: .export, succeeded: false, error: CKError(.networkUnavailable)))
        let tooltip = status.tooltip

        status.finishManualSyncCheck(eventsBefore: status.syncEventCount, isAccountAvailable: true)

        XCTAssertEqual(status.phase, .issue)
        XCTAssertEqual(status.tooltip, tooltip)
    }

    func testManualCheckPreservesLocalFallbackAndDisabledSync() {
        let local = CloudSyncStatusCenter()
        local.markCloudUnavailable(CKError(.badContainer))
        let localTooltip = local.tooltip

        local.finishManualSyncCheck(eventsBefore: local.syncEventCount, isAccountAvailable: true)

        XCTAssertEqual(local.phase, .issue)
        XCTAssertEqual(local.tooltip, localTooltip)

        let disabled = CloudSyncStatusCenter()
        disabled.markCloudSyncDisabled()
        disabled.finishManualSyncCheck(eventsBefore: disabled.syncEventCount, isAccountAvailable: true)
        XCTAssertEqual(disabled.phase, .disabled)
    }

    func testNewSuccessfulEventTakesPrecedenceOverManualCheck() {
        let status = CloudSyncStatusCenter()
        let eventsBefore = status.syncEventCount
        status.apply(update(type: .import))
        let tooltip = status.tooltip

        status.finishManualSyncCheck(eventsBefore: eventsBefore, isAccountAvailable: true)

        XCTAssertEqual(status.phase, .synced)
        XCTAssertEqual(status.tooltip, tooltip)
        XCTAssertTrue(status.hasCompletedImportThisSession)
    }

    func testUnavailableAccountWithoutAnEventDoesNotConfirmSync() {
        let status = CloudSyncStatusCenter()
        status.markReady()

        status.finishManualSyncCheck(eventsBefore: status.syncEventCount, isAccountAvailable: false)

        XCTAssertEqual(status.phase, .issue)
        XCTAssertEqual(status.detail, String(localized: "iCloud-Account nicht erreichbar"))
    }

    func testAccountRecoveryDoesNotClaimASuccessfulSync() {
        let status = CloudSyncStatusCenter()
        status.finishManualSyncCheck(eventsBefore: status.syncEventCount, isAccountAvailable: false)

        status.applyAccountStatus(.available)
        status.finishManualSyncCheck(eventsBefore: status.syncEventCount, isAccountAvailable: true)

        XCTAssertEqual(status.phase, .ready)
        XCTAssertEqual(status.detail, String(localized: "Abgleich noch nicht bestätigt"))
    }

    func testKnownAccountProblemsRecoverWhenAccountIsAvailable() {
        for accountStatus in [CKAccountStatus.noAccount, .restricted, .temporarilyUnavailable] {
            let status = CloudSyncStatusCenter()
            status.applyAccountStatus(accountStatus)
            XCTAssertEqual(status.phase, .issue)

            status.applyAccountStatus(.available)

            XCTAssertEqual(status.phase, .ready)
        }
    }

    func testAccountRecoveryDoesNotHideExportFailure() {
        let status = CloudSyncStatusCenter()
        status.apply(update(type: .export, succeeded: false, error: CKError(.networkUnavailable)))
        let tooltip = status.tooltip

        status.applyAccountStatus(.available)

        XCTAssertEqual(status.phase, .issue)
        XCTAssertEqual(status.tooltip, tooltip)
    }

    func testAccountRecoveryRestoresEarlierEventFailure() {
        let status = CloudSyncStatusCenter()
        let failure = update(type: .export, error: CKError(.partialFailure))
        status.apply(failure)
        status.applyAccountStatus(.noAccount)

        status.applyAccountStatus(.available)

        XCTAssertEqual(status.phase, .issue)
        XCTAssertEqual(status.tooltip, failure.tooltip)
    }

    func testAccountChangesKeepRunningImportProtected() {
        let status = CloudSyncStatusCenter()
        let importID = UUID()
        status.apply(update(type: .import, isRunning: true, identifier: importID))
        let detail = status.detail

        status.applyAccountStatus(.noAccount)
        XCTAssertEqual(status.accountSummary, String(localized: "Nicht angemeldet"))
        XCTAssertEqual(status.phase, .syncing)
        XCTAssertEqual(status.detail, detail)

        status.applyAccountStatus(.available)
        XCTAssertEqual(status.accountSummary, String(localized: "Angemeldet"))
        XCTAssertEqual(status.phase, .syncing)
        XCTAssertFalse(status.hasCompletedImportThisSession)

        status.apply(update(type: .import, identifier: importID))
        XCTAssertEqual(status.phase, .synced)
        XCTAssertTrue(status.hasCompletedImportThisSession)
    }

    func testImportWithPartialErrorDoesNotReleaseMaintenance() {
        let status = CloudSyncStatusCenter()
        status.apply(update(type: .import, error: CKError(.partialFailure)))

        XCTAssertEqual(status.phase, .issue)
        XCTAssertFalse(status.hasCompletedImportThisSession)
    }

    func testExportWithPartialErrorDoesNotLookCurrent() {
        let status = CloudSyncStatusCenter()
        status.apply(update(type: .export, error: CKError(.partialFailure)))

        XCTAssertEqual(status.phase, .issue)
        XCTAssertEqual(status.detail, String(localized: "Export fehlgeschlagen"))
    }

    func testOverlappingImportFailureSurvivesEitherCompletionOrder() {
        for importEndsFirst in [true, false] {
            let status = CloudSyncStatusCenter()
            let importID = UUID()
            let exportID = UUID()
            status.apply(update(type: .import, isRunning: true, identifier: importID))
            status.apply(update(type: .export, isRunning: true, identifier: exportID))
            let failedImport = update(type: .import, error: CKError(.partialFailure), identifier: importID)
            let successfulExport = update(type: .export, identifier: exportID)

            status.apply(importEndsFirst ? failedImport : successfulExport)
            XCTAssertEqual(status.phase, .syncing, "Laufende Ereignisse sperren die Store-Wartung")

            status.apply(importEndsFirst ? successfulExport : failedImport)
            XCTAssertEqual(status.phase, .issue)
            XCTAssertEqual(status.tooltip, failedImport.tooltip)
            XCTAssertFalse(status.hasCompletedImportThisSession)
        }
    }

    func testOnlySuccessfulSameTypeEventClearsFailure() {
        for failedType in [NSPersistentCloudKitContainer.EventType.import, .export] {
            let status = CloudSyncStatusCenter()
            let failure = update(type: failedType, error: CKError(.partialFailure))
            status.apply(failure)

            let otherType: NSPersistentCloudKitContainer.EventType = failedType == .import ? .export : .import
            status.apply(update(type: otherType))
            XCTAssertEqual(status.phase, .issue)
            XCTAssertEqual(status.tooltip, failure.tooltip)

            let retryID = UUID()
            status.apply(update(type: failedType, isRunning: true, identifier: retryID))
            XCTAssertEqual(status.phase, .syncing)
            status.apply(update(type: failedType, identifier: retryID))
            XCTAssertEqual(status.phase, .synced)
        }
    }

    func testCancelledManualRequestLeavesStatusUntouched() async {
        let status = CloudSyncStatusCenter()
        status.markReady()
        let detail = status.detail
        let request = Task { await status.requestSync() }
        request.cancel()
        await request.value

        XCTAssertEqual(status.phase, .ready)
        XCTAssertEqual(status.detail, detail)
        XCTAssertFalse(status.isShowingManualSync)
    }

    private func update(
        type: NSPersistentCloudKitContainer.EventType,
        succeeded: Bool = true,
        error: Error? = nil,
        isRunning: Bool = false,
        identifier: UUID = UUID()
    ) -> CloudSyncEventUpdate {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        return CloudSyncEventUpdate(
            identifier: identifier,
            type: type,
            startDate: start,
            endDate: isRunning ? nil : start.addingTimeInterval(1),
            succeeded: succeeded,
            error: error
        )
    }
}
