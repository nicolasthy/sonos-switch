import Testing
@testable import SpotifyKit

private func speaker(_ name: String, id: String = "s") -> SpotifyDevice {
    SpotifyDevice(id: id, name: name, type: "Speaker")
}

private func computer(_ name: String, id: String = "c") -> SpotifyDevice {
    SpotifyDevice(id: id, name: name, type: "Computer")
}

private let sejour = SonosRoom(roomName: "Séjour", uuid: "RINCON_A")
private let bureau = SonosRoom(roomName: "Bureau", uuid: "RINCON_B")

private func map(_ devices: [SpotifyDevice], _ rooms: [SonosRoom], mac: String? = "My Mac") -> DeviceMap {
    DeviceMapper.map(devices: devices, rooms: rooms, macName: mac)
}

@Test(arguments: [
    "Séjour",
    "séjour",
    "SEJOUR",
    "Sejour",
    "Séjour (Sonos)",
    "Sejour - Sonos",
    "SÉJOUR – Sonos",
    "  Séjour  ",
])
func speakerNameMatchesRoom(name: String) {
    let result = map([speaker(name, id: "d1")], [sejour, bureau])
    #expect(result.mappings == [.sonosRoom(speaker(name, id: "d1"), uuid: "RINCON_A")])
    #expect(result.missingRooms == [bureau])
}

@Test(arguments: ["Salon", "Séjour 2", "Sonos Séjour", ""])
func nonMatchingSpeakerIsUnmatched(name: String) {
    let result = map([speaker(name)], [sejour, bureau])
    #expect(result.mappings == [.unmatched(speaker(name))])
    #expect(result.missingRooms == [sejour, bureau])
}

@Test func computerNeverMatchesARoomEvenWithSameName() {
    let result = map([computer("Séjour")], [sejour], mac: "Other")
    #expect(result.mappings == [.thisMac(computer("Séjour"))])
    #expect(result.missingRooms == [sejour])
}

@Test func macMatchedByHostNameCaseInsensitively() {
    let mine = computer("hh5cywvckv", id: "mine")
    let other = computer("Work Laptop", id: "other")
    let result = map([other, mine], [], mac: "HH5CYWVCKV")
    #expect(result.mappings == [.unmatched(other), .thisMac(mine)])
}

@Test func onlyComputerIsThisMacWhenNameDiffers() {
    let result = map([computer("Renamed")], [], mac: "HH5CYWVCKV")
    #expect(result.mappings == [.thisMac(computer("Renamed"))])
}

@Test func unknownHostNameFallsBackToOnlyComputer() {
    #expect(map([computer("X")], [], mac: nil).mappings == [.thisMac(computer("X"))])
}

@Test func twoComputersWithoutNameMatchAreNotGuessed() {
    let a = computer("A", id: "a")
    let b = computer("B", id: "b")
    #expect(map([a, b], [], mac: "Other").mappings == [.unmatched(a), .unmatched(b)])
}

@Test func twoComputersWithSameNameAreNotGuessed() {
    let a = computer("Mac", id: "a")
    let b = computer("mac", id: "b")
    #expect(map([a, b], [], mac: "Mac").mappings == [.unmatched(a), .unmatched(b)])
}

@Test func twoDevicesForOneRoomAreAmbiguous() {
    let a = speaker("Séjour", id: "a")
    let b = speaker("Séjour (Sonos)", id: "b")
    let result = map([a, b], [sejour, bureau])
    #expect(result.mappings == [.ambiguous(a, rooms: [sejour]), .ambiguous(b, rooms: [sejour])])
    #expect(result.missingRooms == [bureau])
}

@Test func oneDeviceForTwoRoomsIsAmbiguous() {
    let twin = SonosRoom(roomName: "SEJOUR", uuid: "RINCON_C")
    let device = speaker("Séjour")
    let result = map([device], [sejour, twin])
    #expect(result.mappings == [.ambiguous(device, rooms: [sejour, twin])])
    #expect(result.missingRooms.isEmpty)
}

@Test func exactNameBeatsSuffixStripping() {
    let sonosNamed = SonosRoom(roomName: "Kitchen - Sonos", uuid: "RINCON_D")
    let kitchen = SonosRoom(roomName: "Kitchen", uuid: "RINCON_E")
    let device = speaker("Kitchen - Sonos")
    #expect(map([device], [sonosNamed, kitchen]).mappings == [.sonosRoom(device, uuid: "RINCON_D")])
}

@Test func fullHouseWithMacAndMissingRoom() {
    let mac = computer("HH5CYWVCKV", id: "m")
    let living = speaker("Séjour", id: "l")
    let result = map([mac, living], [sejour, bureau], mac: "HH5CYWVCKV")
    #expect(result.mappings == [.thisMac(mac), .sonosRoom(living, uuid: "RINCON_A")])
    #expect(result.missingRooms == [bureau])
}

@Test func noDevicesMeansEveryRoomMissing() {
    let result = map([], [sejour, bureau])
    #expect(result.mappings.isEmpty)
    #expect(result.missingRooms == [sejour, bureau])
}

@Test func otherDeviceTypesAreUnmatched() {
    let phone = SpotifyDevice(id: "p", name: "Séjour", type: "Smartphone")
    #expect(map([phone], [sejour]).mappings == [.unmatched(phone)])
}

@Test func restrictedActivePlayerDeviceMarksMatchingMissingRoom() {
    let active = PlayerDevice(id: nil, name: "Bureau", type: "Speaker", isActive: true, isRestricted: true)
    let result = DeviceMapper.map(devices: [computer("My Mac")], rooms: [sejour, bureau], macName: "My Mac", activePlayerDevice: active)
    #expect(result.missingRooms == [sejour, bureau])
    #expect(result.restrictedActiveRooms == [bureau])
}

@Test func unrestrictedOrUnmatchedPlayerDeviceMarksNothing() {
    let unrestricted = PlayerDevice(id: "x", name: "Bureau", type: "Speaker", isActive: true)
    let unmatched = PlayerDevice(id: nil, name: "Salon", type: "Speaker", isActive: true, isRestricted: true)
    #expect(DeviceMapper.map(devices: [], rooms: [bureau], macName: nil, activePlayerDevice: unrestricted).restrictedActiveRooms.isEmpty)
    #expect(DeviceMapper.map(devices: [], rooms: [bureau], macName: nil, activePlayerDevice: unmatched).restrictedActiveRooms.isEmpty)
    #expect(DeviceMapper.map(devices: [], rooms: [bureau], macName: nil).restrictedActiveRooms.isEmpty)
}
