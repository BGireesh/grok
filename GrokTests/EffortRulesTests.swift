import Testing
@testable import Grok

struct EffortRulesTests {
    @Test func grok46AllowsFourLevelsDefaultHigh() {
        #expect(EffortRules.allowed(for: "grok-4.6") == [.low, .medium, .high, .xhigh])
        #expect(EffortRules.default(for: "grok-4.6") == .high)
        #expect(EffortRules.encode(effort: .high, modelID: "grok-4.6") == "high")
        #expect(EffortRules.encode(effort: .xhigh, modelID: "grok-4.6") == "xhigh")
        #expect(EffortRules.encode(effort: .none, modelID: "grok-4.6") == nil)
        #expect(EffortRules.encode(effort: nil, modelID: "grok-4.6") == nil)
    }

    @Test func grok45HidesXhighDefaultHigh() {
        #expect(EffortRules.allowed(for: "grok-4.5") == [.low, .medium, .high])
        #expect(EffortRules.default(for: "grok-4.5") == .high)
        #expect(EffortRules.encode(effort: .high, modelID: "grok-4.5") == "high")
        #expect(EffortRules.encode(effort: .xhigh, modelID: "grok-4.5") == nil)
        #expect(EffortRules.encode(effort: .none, modelID: "grok-4.5") == nil)
    }

    @Test func grok43IncludesNoneDefaultLow() {
        #expect(EffortRules.allowed(for: "grok-4.3") == [.none, .low, .medium, .high])
        #expect(EffortRules.default(for: "grok-4.3") == .low)
        #expect(EffortRules.encode(effort: Effort.none, modelID: "grok-4.3") == "none")
        #expect(EffortRules.encode(effort: .low, modelID: "grok-4.3") == "low")
        #expect(EffortRules.encode(effort: .xhigh, modelID: "grok-4.3") == nil)
    }

    @Test func unknownModelOmitsEffort() {
        #expect(EffortRules.allowed(for: "grok-build-0.1") == [])
        #expect(EffortRules.default(for: "grok-build-0.1") == nil)
        #expect(EffortRules.encode(effort: .high, modelID: "grok-build-0.1") == nil)
        #expect(EffortRules.encode(effort: nil, modelID: "grok-build-0.1") == nil)
        #expect(EffortRules.allowed(for: "some-other-model") == [])
        #expect(EffortRules.default(for: "some-other-model") == nil)
    }

    @Test func toolbarPickerTagsOptionalSomeNoneNotNil() {
        let allowed = EffortRules.allowed(for: "grok-4.3")
        #expect(allowed.contains(Effort.none))
        let tags: [Effort?] = allowed.map { Optional.some($0) }
        #expect(tags.contains(Optional.some(Effort.none)))
        #expect(!tags.contains(Optional.none))
        #expect(EffortRules.encode(effort: Optional.some(Effort.none), modelID: "grok-4.3") == "none")
        #expect(EffortRules.encode(effort: Optional.none, modelID: "grok-4.3") == nil)
        #expect(EffortRules.allowed(for: "grok-build-0.1").isEmpty)
    }
}
