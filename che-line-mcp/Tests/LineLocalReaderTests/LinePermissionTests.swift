import Testing
@testable import LineLocalReader

struct LinePermissionTests {
    // spectra-scenario: line-ax-export / Request access to LINE
    @Test func explicitSetupRequestsOnlyLINEAndDoesNotAssumeApproval() {
        var prompts = [Bool]()
        let result = LinePermission.evaluate(request: true, targeted: true) { target, prompt in
            #expect(target == "jp.naver.line.mac")
            prompts.append(prompt)
            return false
        }
        #expect(prompts == [false, true])
        #expect(result.requested && result.status == "accessibility_required")
    }

    // spectra-scenario: line-ax-export / Check without prompting
    @Test func checkNeverRequestsAndGrantsAreNotCached() {
        var granted = true
        for request in [true, false] {
            let result = LinePermission.evaluate(request: request, targeted: true) { _, prompt in
                #expect(!prompt)
                return granted
            }
            #expect(result.granted == granted)
            #expect(!result.requested)
            granted = false
        }
    }

    // spectra-scenario: line-ax-export / Guide a user without a system prompt
    @Test func onlyGuideAnUnresolvedSetup() {
        for setup in [false, true] {
            for authorized in [false, true] {
                let result = LinePermission.evaluate(request: setup, targeted: true) { _, _ in authorized }
                #expect(result.needsGuidance == (setup && !authorized))
            }
        }
        let grantedOnRequest = LinePermission.evaluate(request: true, targeted: true) { _, prompt in prompt }
        #expect(!grantedOnRequest.needsGuidance)
    }

    @Test func legacySystemsUseTheSystemPromptOnlyOnSetup() {
        let result = LinePermission.evaluate(request: true, targeted: false) { target, prompt in
            #expect(target == nil)
            return prompt
        }
        #expect(result.granted && result.requested && result.target == "system")
    }
}
