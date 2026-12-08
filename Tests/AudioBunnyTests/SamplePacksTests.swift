import XCTest
@testable import AudioBunny

final class SamplePacksTests: XCTestCase {
    private func pack(_ slug: String, genres: [String], types: [String], publisher: String = "Maker") -> SamplePack {
        SamplePack(slug: slug, name: slug.capitalized, publisher: publisher, url: "https://example.com/\(slug)",
                   price: nil, isFree: true, signup: nil, sampleCount: nil, license: nil, description: nil,
                   genres: genres, soundTypes: types)
    }

    func testDecodesTheServerResponse() throws {
        let json = """
        {"genres":["Hip hop","House"],"sound_types":["Drums","MIDI"],"packs":[
          {"slug":"free-808","name":"Free 808","publisher":"Samples From Mars","url":"https://example.com",
           "price":null,"is_free":true,"signup":null,"sample_count":32,"license":"Royalty-free",
           "description":"Two kits.","genres":["Hip hop"],"sound_types":["Drums"],"checked_on":"2026-12-08"}]}
        """
        let list = try JSONDecoder().decode(SamplePackList.self, from: Data(json.utf8))

        XCTAssertEqual(list.soundTypes, ["Drums", "MIDI"])
        XCTAssertEqual(list.packs.first?.sampleCount, 32)
        XCTAssertNil(list.packs.first?.signup)
        XCTAssertEqual(list.packs.first?.soundTypes, ["Drums"])
    }

    func testFilterByGenreSoundTypeAndText() {
        let packs = [pack("mars", genres: ["Hip hop"], types: ["Drums"], publisher: "Samples From Mars"),
                     pack("house", genres: ["House"], types: ["Loops", "Drums"])]

        XCTAssertEqual(filterSamplePacks(packs, query: "", genre: "House", soundType: nil).map(\.slug), ["house"])
        XCTAssertEqual(filterSamplePacks(packs, query: "", genre: nil, soundType: "Drums").count, 2)
        XCTAssertEqual(filterSamplePacks(packs, query: "", genre: "Hip hop", soundType: "Loops").count, 0)
        XCTAssertEqual(filterSamplePacks(packs, query: "from mars", genre: nil, soundType: nil).map(\.slug), ["mars"])
        XCTAssertEqual(filterSamplePacks(packs, query: "  ", genre: nil, soundType: nil).count, 2)
    }
}
