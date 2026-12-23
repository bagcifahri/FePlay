import XCTest
@testable import FePlay

final class SigningProfileTests: XCTestCase {
    private func profileData(groups: [String]) throws -> Data {
        let plist: [String: Any] = [
            "Name": "Örnek",
            "Entitlements": ["com.apple.security.application-groups": groups],
        ]
        let xml = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        // Gerçek dosyada plist'in önünde ve arkasında imza verisi bulunur.
        return Data([0x30, 0x82, 0xFF, 0x00]) + xml + Data([0x00, 0xA0, 0x82, 0xFE])
    }

    func testReadsGroupsRenamedBySideStore() throws {
        let renamed = SharedStorage.baseGroupIdentifier + ".TAKIM12345"
        let profile = try XCTUnwrap(SigningProfile(data: profileData(groups: ["group.baska", renamed])))

        XCTAssertEqual(
            SharedStorage.candidateGroups(profile: profile),
            [renamed, SharedStorage.baseGroupIdentifier]
        )
    }

    func testFallsBackToBaseGroup() throws {
        XCTAssertEqual(SharedStorage.candidateGroups(profile: nil), [SharedStorage.baseGroupIdentifier])
        let profile = SigningProfile(data: try profileData(groups: [SharedStorage.baseGroupIdentifier]))
        XCTAssertEqual(SharedStorage.candidateGroups(profile: profile), [SharedStorage.baseGroupIdentifier])
    }

    func testRejectsUnreadableData() {
        XCTAssertNil(SigningProfile(data: Data()))
        XCTAssertNil(SigningProfile(data: Data("<?xml bozuk".utf8)))
    }
}
