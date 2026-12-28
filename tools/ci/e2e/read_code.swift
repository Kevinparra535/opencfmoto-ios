// SPDX-License-Identifier: AGPL-3.0-or-later
// Reads the code of a shared route, or of a bike's card, from screenshots, as another phone would.
// usage: xcrun swift read_code.swift <png>…   Prints <name> <read|unread> <characters>; ends with 1 when one is unread.
import CoreImage
import Foundation

let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
var allRead = true
for path in CommandLine.arguments.dropFirst() {
    let file = URL(fileURLWithPath: path)
    let found = CIImage(contentsOf: file).flatMap { image in detector?.features(in: image).compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first }
    let isOurs = found?.contains("/opencfmoto-ios/r/#") == true || found?.contains("/opencfmoto-ios/m/#") == true
    allRead = allRead && isOurs
    print("\(file.deletingPathExtension().lastPathComponent)\t\(isOurs ? "read" : "unread")\t\(found?.utf8.count ?? 0)")
}
exit(allRead ? 0 : 1)
