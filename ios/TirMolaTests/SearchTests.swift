import Foundation
import Testing
@testable import TirMola

@MainActor
struct SearchTests {
    private func hit(_ id: String, kind: String = "ilce", facility: Int? = nil) -> SearchHit {
        SearchHit(id: id, name: "Gebze", kind: kind, context: "Kocaeli", lat: 40.8, lon: 29.43, facilityId: facility)
    }

    @Test func recentKeepsNewestFirstWithoutDuplicates() {
        let store = UserDefaults(suiteName: "search-test-\(UUID().uuidString)")!
        let search = SearchModel(base: URL(string: "http://127.0.0.1:1")!, store: store)
        for i in 0..<10 { search.remember(hit("p\(i)")) }
        search.remember(hit("p5"))
        #expect(search.recent.count == 8)
        #expect(search.recent.first?.id == "p5")
        #expect(Set(search.recent.map(\.id)).count == 8)
        #expect(SearchModel(base: URL(string: "http://127.0.0.1:1")!, store: store).recent == search.recent)
        search.clearRecent()
        #expect(SearchModel(base: URL(string: "http://127.0.0.1:1")!, store: store).recent.isEmpty)
    }

    @Test func choosingResultFillsDestination() {
        let model = AppModel()
        model.manualStart = .init(latitude: 40.83, longitude: 29.3)
        model.select(hit("p1"))
        #expect(model.selected?.title == "Gebze")
        #expect(model.selected?.note == "İlçe · Kocaeli")
        model.confirmSelection()
        #expect(model.destinationName == "Gebze")
        model.clearRoute()
    }

    @Test func facilityResultCanBeSaved() {
        #expect(hit("f7", kind: "tir_parki", facility: 7).facility?.id == 7)
        #expect(hit("p7").facility == nil)
    }

    @Test func unreachableServerIsReported() async {
        let search = SearchModel(base: URL(string: "http://127.0.0.1:1")!)
        await search.search("gebze", near: nil)
        #expect(search.state == .failed)
        await search.search("g", near: nil)
        #expect(search.state == .idle)
    }
}
