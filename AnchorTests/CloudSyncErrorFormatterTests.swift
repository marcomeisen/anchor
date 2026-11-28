import CloudKit
import XCTest
@testable import Anchorit

final class CloudSyncErrorFormatterTests: XCTestCase {
    func testAtomicBatchReportsTheRecordError() {
        let batchFailure = NSError(domain: CKErrorDomain, code: CKError.Code.batchRequestFailed.rawValue)
        let serverReason = "Cannot create or modify field 'CD_dayKey' in record 'CD_Day' in production schema"
        let recordFailure = NSError(
            domain: CKErrorDomain,
            code: CKError.Code.invalidArguments.rawValue,
            userInfo: [NSLocalizedFailureReasonErrorKey: serverReason]
        )
        let partialFailure = NSError(
            domain: CKErrorDomain,
            code: CKError.Code.partialFailure.rawValue,
            userInfo: [CKPartialErrorsByItemIDKey: [
                CKRecord.ID(recordName: "collateral"): batchFailure,
                CKRecord.ID(recordName: "rejected"): recordFailure
            ]]
        )
        let wrappedFailure = NSError(
            domain: NSCocoaErrorDomain,
            code: 134_406,
            userInfo: ["encounteredErrors": [batchFailure, partialFailure]]
        )

        let description = CloudSyncErrorFormatter.describe(wrappedFailure)

        XCTAssertTrue(description.contains(serverReason), description)
        XCTAssertFalse(description.contains("CKError 22"), description)
    }
}
