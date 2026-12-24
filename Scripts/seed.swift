#!/usr/bin/env swift
// Generates a small, realistic test library for the Simulator:
// photos spread over several years (including today's date in earlier years, for On This Day),
// geotagged in several cities (for Places), with burst-style near-duplicates and exact copies
// (for Duplicates), plus two short videos.
//
// Usage: swift Scripts/seed.swift <output-directory>
// Then:  xcrun simctl addmedia booted <output-directory>/*

import AVFoundation
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Scripts/seed-output")
try? FileManager.default.removeItem(at: output)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

struct City { let name: String; let latitude: Double; let longitude: Double }
let cities = [
    City(name: "Paris", latitude: 48.8566, longitude: 2.3522),
    City(name: "Tokyo", latitude: 35.6762, longitude: 139.6503),
    City(name: "New York", latitude: 40.7128, longitude: -74.0060),
    City(name: "Lisbon", latitude: 38.7223, longitude: -9.1393),
    City(name: "San Francisco", latitude: 37.7749, longitude: -122.4194),
    City(name: "Sydney", latitude: -33.8688, longitude: 151.2093),
]

let calendar = Calendar.current
let today = Date()
var fileIndex = 0

/// Draws a distinct "scene" for a seed: a gradient sky, a sun, hills and a few shapes.
func render(scene: UInt64, shift: CGFloat = 0, portrait: Bool = false, label: String) -> CGImage {
    var rng = SplitMix(state: scene &* 7919 &+ 13)
    let size = portrait ? CGSize(width: 900, height: 1200) : CGSize(width: 1200, height: 900)
    let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func color(_ saturation: ClosedRange<CGFloat> = 0.4...0.9, _ brightness: ClosedRange<CGFloat> = 0.5...1) -> CGColor {
        NSColor(hue: .random(in: 0...1, using: &rng), saturation: .random(in: saturation, using: &rng),
                brightness: .random(in: brightness, using: &rng), alpha: 1).cgColor
    }
    let gradient = CGGradient(colorsSpace: nil, colors: [color(), color(0.2...0.6, 0.7...1)] as CFArray, locations: nil)!
    context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])

    context.translateBy(x: shift, y: shift / 2)
    context.setFillColor(color(0.1...0.5, 0.9...1))
    let sun = CGPoint(x: .random(in: 150...size.width - 150, using: &rng), y: .random(in: size.height * 0.55...size.height - 120, using: &rng))
    let radius = CGFloat.random(in: 50...110, using: &rng)
    context.fillEllipse(in: CGRect(x: sun.x - radius, y: sun.y - radius, width: radius * 2, height: radius * 2))

    for layer in 0..<3 {
        context.setFillColor(color(0.3...0.8, 0.25...0.7))
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -50, y: 0))
        var x: CGFloat = -50
        while x < size.width + 100 {
            path.addLine(to: CGPoint(x: x, y: size.height * (0.45 - CGFloat(layer) * 0.12) + .random(in: -70...70, using: &rng)))
            x += .random(in: 80...220, using: &rng)
        }
        path.addLine(to: CGPoint(x: size.width + 100, y: 0))
        path.closeSubpath()
        context.addPath(path)
        context.fillPath()
    }
    for _ in 0..<Int.random(in: 3...7, using: &rng) {
        context.setFillColor(color())
        let w = CGFloat.random(in: 40...160, using: &rng), h = CGFloat.random(in: 40...200, using: &rng)
        let rect = CGRect(x: .random(in: 0...size.width - w, using: &rng), y: .random(in: 0...size.height * 0.5, using: &rng), width: w, height: h)
        Bool.random(using: &rng) ? context.fill(rect) : context.fillEllipse(in: rect)
    }

    let graphics = NSGraphicsContext(cgContext: context, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphics
    (label as NSString).draw(at: CGPoint(x: 40, y: 40), withAttributes: [
        .font: NSFont.systemFont(ofSize: 54, weight: .bold), .foregroundColor: NSColor.white.withAlphaComponent(0.9)])
    NSGraphicsContext.restoreGraphicsState()
    return context.makeImage()!
}

func write(_ image: CGImage, date: Date, city: City?, quality: Double = 0.85, jitter: UInt64 = 0) {
    fileIndex += 1
    let url = output.appendingPathComponent(String(format: "seed-%03d.jpg", fileIndex))
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
    let stamp = formatter.string(from: date)
    var properties: [CFString: Any] = [
        kCGImageDestinationLossyCompressionQuality: quality,
        kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: stamp, kCGImagePropertyExifDateTimeDigitized: stamp],
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDateTime: stamp, kCGImagePropertyTIFFMake: "Tidyroll", kCGImagePropertyTIFFModel: "Seed"],
    ]
    if let city {
        var rng = SplitMix(state: UInt64(fileIndex) &+ jitter)
        let latitude = city.latitude + .random(in: -0.02...0.02, using: &rng)
        let longitude = city.longitude + .random(in: -0.02...0.02, using: &rng)
        properties[kCGImagePropertyGPSDictionary] = [
            kCGImagePropertyGPSLatitude: abs(latitude), kCGImagePropertyGPSLatitudeRef: latitude >= 0 ? "N" : "S",
            kCGImagePropertyGPSLongitude: abs(longitude), kCGImagePropertyGPSLongitudeRef: longitude >= 0 ? "E" : "W",
        ]
    }
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    CGImageDestinationFinalize(destination)
}

func day(yearsAgo: Int = 0, monthsAgo: Int = 0, daysAgo: Int = 0, hour: Int = 10, second: Int = 0) -> Date {
    var date = calendar.date(byAdding: DateComponents(year: -yearsAgo, month: -monthsAgo, day: -daysAgo), to: today)!
    date = calendar.date(bySettingHour: hour, minute: 15, second: 0, of: date)!
    return date.addingTimeInterval(TimeInterval(second))
}

var scene: UInt64 = 1
func single(_ date: Date, _ city: City?, portrait: Bool = false) {
    write(render(scene: scene, portrait: portrait, label: city?.name ?? "Home"), date: date, city: city)
    scene += 1
}

// On This Day: today's date, 1, 2 and 4 years ago.
for (years, count, city) in [(1, 3, cities[0]), (2, 2, cities[3]), (4, 1, cities[2])] {
    for i in 0..<count { single(day(yearsAgo: years, hour: 9 + i * 2), city, portrait: i == 1) }
}

// Recent photos: the last two weeks.
for i in 0..<6 { single(day(daysAgo: 1 + i * 2, hour: 8 + i), i < 4 ? cities[4] : nil, portrait: i % 3 == 0) }

// Older months, each tied to a trip.
let trips: [(monthsAgo: Int, city: City?, count: Int)] = [
    (2, cities[1], 5), (4, cities[1], 3), (7, cities[5], 4), (11, nil, 3), (14, cities[0], 5), (19, cities[2], 4), (26, cities[3], 4),
]
for trip in trips {
    for i in 0..<trip.count { single(day(monthsAgo: trip.monthsAgo, daysAgo: i * 3, hour: 9 + i), trip.city, portrait: i == 2) }
}

// Burst-style near-duplicates: the same scene, nudged, seconds apart.
for (monthsAgo, city, shots) in [(2, cities[1], 4), (7, cities[5], 2), (0, cities[4], 3)] {
    for i in 0..<shots {
        write(render(scene: scene, shift: CGFloat(i) * 6, label: "\(city.name) retake"),
              date: day(monthsAgo: monthsAgo, daysAgo: 5, hour: 16, second: i * 4), city: city, jitter: 99)
    }
    scene += 1
}

// Exact copies saved again months later.
let original = render(scene: scene, label: "Saved twice")
write(original, date: day(monthsAgo: 14, daysAgo: 2, hour: 13), city: cities[0])
write(original, date: day(monthsAgo: 4, daysAgo: 6, hour: 18), city: cities[0], quality: 0.8)
scene += 1

// Two short videos.
func writeVideo(name: String, date: Date, city: City, seed: UInt64) async throws {
    let url = output.appendingPathComponent(name)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let size = CGSize(width: 960, height: 540)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height])

    func item(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value as NSString
        item.dataType = kCMMetadataBaseDataType_UTF8 as String
        return item
    }
    writer.metadata = [
        item(.quickTimeMetadataCreationDate, ISO8601DateFormatter().string(from: date)),
        item(.quickTimeMetadataLocationISO6709, String(format: "%+08.4f%+09.4f/", city.latitude, city.longitude)),
    ]
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)

    let base = render(scene: seed, label: "\(city.name) video")
    for frame in 0..<72 {
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(10)) }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        guard let buffer else { continue }
        CVPixelBufferLockBaseAddress(buffer, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
                                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.draw(base, in: CGRect(x: -CGFloat(frame) * 3, y: -60, width: 1200, height: 900))
        context.setFillColor(NSColor.white.cgColor)
        context.fillEllipse(in: CGRect(x: 60 + CGFloat(frame) * 11, y: 380, width: 70, height: 70))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 24))
    }
    input.markAsFinished()
    await writer.finishWriting()
    try FileManager.default.setAttributes([.creationDate: date, .modificationDate: date], ofItemAtPath: url.path)
}

try await writeVideo(name: "seed-video-1.mov", date: day(monthsAgo: 2, daysAgo: 1, hour: 15), city: cities[1], seed: 501)
try await writeVideo(name: "seed-video-2.mov", date: day(daysAgo: 3, hour: 19), city: cities[4], seed: 502)

print("Wrote \(fileIndex) photos and 2 videos to \(output.path)")
