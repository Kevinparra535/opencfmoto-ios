// SPDX-License-Identifier: AGPL-3.0-or-later
// Apple Music for the deck: the current song's lyrics as stored with it (parsed, synced or plain; nil for another
// song or none), and its cover — the same bytes the dash shows.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

final class MusicDeckTests: XCTestCase {
    private typealias F = MusicFixtures

    @MainActor
    func testLyricsOfTheCurrentSongOnly() async {
        let rig = MusicRig { _ in ScriptedMusic() }
        let port = rig.scripted
        port.lyricsByTrack = ["p1a": "[00:01.00]Primera línea\n[00:05.00]Segunda línea", "p3c": "Solo texto\nSin tiempos"]
        port.pending = F.reading(F.ruta, .playing, position: 3, at: 1_000)
        rig.model.setDashActive(true)
        let synced = await rig.model.lyrics(trackID: "p1a")
        XCTAssertEqual(synced?.lines.map(\.text), ["Primera línea", "Segunda línea"])
        XCTAssertEqual(synced?.isSynced, true)
        XCTAssertEqual(synced?.currentIndex(at: 3), 0)
        let other = await rig.model.lyrics(trackID: "p3c")
        XCTAssertNil(other, "not the current song")
        port.emit(F.reading(F.night, .playing, position: 0, at: 1_010))
        let plain = await rig.model.lyrics(trackID: "p3c")
        XCTAssertEqual(plain?.isSynced, false)
        port.emit(F.reading(F.pass, .playing, position: 0, at: 1_020))
        let none = await rig.model.lyrics(trackID: "s100000002")
        XCTAssertNil(none, "a song without lyrics")
    }

    @MainActor
    func testTheCoverIsTheDashImage() async {
        let rig = MusicRig { _ in ScriptedMusic() }
        let port = rig.scripted
        port.artworkHandler = { id in id == "p1a" ? F.art(1) : nil }
        port.pending = F.reading(F.ruta, .playing, position: 3, at: 1_000)
        rig.model.setDashActive(true)
        let covered = await eventually { rig.model.cover?.trackID == "p1a" }
        XCTAssertTrue(covered)
        XCTAssertEqual(rig.model.cover?.data, F.art(1).data)
    }
}
