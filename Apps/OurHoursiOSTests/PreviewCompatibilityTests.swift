import CloudKit
import Testing
@testable import OurHoursiOS

struct PreviewCompatibilityTests {
    @Test func onlyRetrySchemaRejectionsWithoutPreviews() {
        for code: CKError.Code in [.invalidArguments, .serverRejectedRequest, .constraintViolation] {
            #expect(CloudKitPairSpace.rejectsPreviewField(CKError(code)))
        }
        for code: CKError.Code in [.networkFailure, .notAuthenticated, .permissionFailure, .partialFailure, .quotaExceeded, .operationCancelled] {
            #expect(!CloudKitPairSpace.rejectsPreviewField(CKError(code)))
        }
    }
}
