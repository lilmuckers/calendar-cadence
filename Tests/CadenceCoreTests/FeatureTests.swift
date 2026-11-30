import Testing
@testable import CadenceCore

@Suite("Features")
struct FeatureTests {
    @Test func levelsMatchTheirFeatures() {
        #expect(FeatureLevel.matching([]) == .essentials)
        #expect(FeatureLevel.matching(Set(CadenceFeature.allCases)) == .everything)
        #expect(FeatureLevel.matching([.iPhone]) == nil)
    }
}
