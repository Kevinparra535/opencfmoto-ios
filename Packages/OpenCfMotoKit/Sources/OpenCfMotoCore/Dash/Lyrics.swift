// SPDX-License-Identifier: AGPL-3.0-or-later
// Song lyrics for the deck (docs/spec/deck.md §«Música»): shown ONLY with the bike stopped, never on the dash.
//
// The text comes from the song file itself (iOS media library, `MPMediaItem.lyrics`): Apple Music gives no lyrics to
// other apps and online lyric catalogues need a licence, so a song without embedded lyrics simply has none here.
// Embedded lyrics are often in LRC form ("[01:02.50]line"): then each line has a time and the deck follows the song.
// Plain text has no times: the deck shows it without a current line.

import Foundation

public struct LyricsLine: Sendable, Equatable {
    /// Seconds into the song (nil: plain text).
    public var time: Double?
    public var text: String
    public init(time: Double?, text: String) { self.time = time; self.text = text }
}

public struct Lyrics: Sendable, Equatable {
    public var lines: [LyricsLine]
    public var isSynced: Bool { lines.contains { $0.time != nil } }

    public init(lines: [LyricsLine]) { self.lines = lines }

    /// At most this many lines (a broken tag must not fill the phone's memory).
    public static let maxLines = 400

    /// LRC ("[mm:ss.xx]text", several tags per line, an "[offset:±ms]" tag) or plain text; nil when empty.
    public static func parse(_ raw: String) -> Lyrics? {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var offset = 0.0
        var timed: [LyricsLine] = []
        var plain: [LyricsLine] = []
        var sawTag = false
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var rest = Substring(rawLine)
            var times: [Double] = []
            var metadata = false
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex) ..< close]
                if let t = time(tag) {
                    times.append(t)
                } else if let colon = tag.firstIndex(of: ":"), tag[..<colon].allSatisfy({ $0.isLetter }) {
                    metadata = true
                    if tag[..<colon].lowercased() == "offset", let ms = Double(tag[tag.index(after: colon)...].trimmingCharacters(in: .whitespaces)) {
                        offset = ms / 1000
                    }
                } else {
                    break
                }
                rest = rest[rest.index(after: close)...]
            }
            let line = rest.trimmingCharacters(in: .whitespaces)
            if !times.isEmpty {
                sawTag = true
                for t in times { timed.append(LyricsLine(time: t, text: line)) }
            } else if !metadata {
                plain.append(LyricsLine(time: nil, text: line))
            }
            if timed.count + plain.count >= maxLines { break }
        }
        if sawTag {
            let lines = timed.map { LyricsLine(time: max(0, ($0.time ?? 0) - offset), text: $0.text) }
                .enumerated().sorted { ($0.element.time ?? 0, $0.offset) < ($1.element.time ?? 0, $1.offset) }.map(\.element)
            let shown = lines.filter { !$0.text.isEmpty }
            return shown.isEmpty ? nil : Lyrics(lines: lines)
        }
        // Plain: trim blank lines at both ends, keep single blank lines between verses.
        var lines = plain
        while lines.first?.text.isEmpty == true { lines.removeFirst() }
        while lines.last?.text.isEmpty == true { lines.removeLast() }
        var squeezed: [LyricsLine] = []
        for l in lines where !(l.text.isEmpty && squeezed.last?.text.isEmpty == true) { squeezed.append(l) }
        return squeezed.isEmpty ? nil : Lyrics(lines: squeezed)
    }

    /// "mm:ss", "mm:ss.xx", "mm:ss:xx" → seconds.
    static func time(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3, let m = Int(parts[0]), m >= 0, m < 1_000 else { return nil }
        let secText = parts.count == 3 ? "\(parts[1]).\(parts[2])" : String(parts[1])
        guard let s = Double(secText), s >= 0, s < 60, secText.first?.isNumber == true else { return nil }
        return Double(m) * 60 + s
    }

    /// The line being sung at `position` (synced only; nil before the first line or for plain text). Empty lines
    /// (instrumental breaks) count as lines, so the highlight leaves the last verse during a break.
    public func currentIndex(at position: Double) -> Int? {
        guard isSynced, position.isFinite else { return nil }
        var found: Int?
        for (i, l) in lines.enumerated() {
            guard let t = l.time else { continue }
            if t <= position { found = i } else { break }
        }
        return found
    }
}

/// «Stopped» for the deck: under 2 km/h for 3 s; moving again from 5 km/h at once (or when the speed is unknown for
/// more than 3 s, the deck keeps what it had). Lyrics and the long lists only show while stopped.
public struct StopDetector: Sendable, Equatable {
    public static let stopKmh = 2.0
    public static let moveKmh = 5.0
    public static let holdSec = 3.0

    public private(set) var isStopped = false
    private var slowSince: TimeInterval?

    public init(stopped: Bool = false) { isStopped = stopped }

    /// - Returns: true when `isStopped` changed.
    @discardableResult
    public mutating func update(speedKmh: Double?, now: TimeInterval) -> Bool {
        let before = isStopped
        guard let v = speedKmh, v.isFinite, v >= 0 else { return false }
        if v >= Self.moveKmh {
            slowSince = nil
            isStopped = false
        } else if v < Self.stopKmh {
            let since = slowSince ?? now
            slowSince = since
            if now - since >= Self.holdSec { isStopped = true }
        } else {
            slowSince = nil
        }
        return before != isStopped
    }
}
