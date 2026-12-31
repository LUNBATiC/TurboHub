#!/usr/bin/env swift
import AppKit
import Foundation

// Generates the tvOS asset catalog icon / top shelf images from the existing iOS AppIcon.png.
// Run from the repository root: swift TurboHubTV/scripts/generate_tvos_icons.swift

let fm = FileManager.default
let root = URL(fileURLWithPath: fm.currentDirectoryPath)
let sourceURL = root.appendingPathComponent("TurboHub/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
guard let sourceData = try? Data(contentsOf: sourceURL),
      let sourceImage = NSImage(data: sourceData) else {
    fatalError("找不到 iOS AppIcon.png：\(sourceURL.path)")
}
let sourceBitmap = NSBitmapImageRep(data: sourceData)
let background = sourceBitmap?.colorAt(x: 8, y: 8)
    ?? NSColor(calibratedRed: 0.04, green: 0.04, blue: 0.04, alpha: 1)

func renderPNG(width: Int, height: Int, to url: URL) throws {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { fatalError("无法创建位图 \(width)x\(height)") }
    rep.size = NSSize(width: width, height: height)
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
        fatalError("无法创建绘图上下文")
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    background.setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    let side = CGFloat(min(width, height)) * (width > height ? 0.94 : 0.96)
    let rect = NSRect(
        x: (CGFloat(width) - side) / 2,
        y: (CGFloat(height) - side) / 2,
        width: side,
        height: side
    )
    sourceImage.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("无法编码 PNG \(width)x\(height)")
    }
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try png.write(to: url, options: .atomic)
}

func writeJSON(_ object: Any, to url: URL) throws {
    let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: .atomic)
}

let catalog = root.appendingPathComponent("TurboHubTV/Resources/Assets.xcassets")
let brand = catalog.appendingPathComponent("App Icon & Top Shelf Image.brandassets")
let info: [String: Any] = ["author": "xcode", "version": 1]

try writeJSON(["info": info], to: catalog.appendingPathComponent("Contents.json"))
try writeJSON([
    "assets": [
        [
            "size": "1280x768",
            "idiom": "tv",
            "filename": "App Icon - App Store.imagestack",
            "role": "primary-app-icon"
        ],
        [
            "size": "400x240",
            "idiom": "tv",
            "filename": "App Icon.imagestack",
            "role": "primary-app-icon"
        ],
        [
            "size": "2320x720",
            "idiom": "tv",
            "filename": "Top Shelf Image Wide.imageset",
            "role": "top-shelf-image-wide"
        ],
        [
            "size": "1920x720",
            "idiom": "tv",
            "filename": "Top Shelf Image.imageset",
            "role": "top-shelf-image"
        ]
    ],
    "info": info
], to: brand.appendingPathComponent("Contents.json"))

let layers = ["Front", "Middle", "Back"]

func makeImageStack(_ name: String, homeWidth: Int, homeHeight: Int, storeWidth: Int, storeHeight: Int) throws {
    let stack = brand.appendingPathComponent(name)
    try writeJSON([
        "layers": layers.map { ["filename": "\($0).imagestacklayer"] },
        "info": info
    ], to: stack.appendingPathComponent("Contents.json"))
    for layer in layers {
        let layerDir = stack.appendingPathComponent("\(layer).imagestacklayer")
        try writeJSON(["info": info], to: layerDir.appendingPathComponent("Contents.json"))
        let imagesDir = layerDir.appendingPathComponent("Content.imageset")
        if name == "App Icon.imagestack" {
            try writeJSON([
                "images": [
                    ["filename": "\(layer)-1x.png", "idiom": "tv", "scale": "1x"],
                    ["filename": "\(layer)-2x.png", "idiom": "tv", "scale": "2x"]
                ],
                "info": info
            ], to: imagesDir.appendingPathComponent("Contents.json"))
            try renderPNG(width: homeWidth, height: homeHeight, to: imagesDir.appendingPathComponent("\(layer)-1x.png"))
            try renderPNG(width: homeWidth * 2, height: homeHeight * 2, to: imagesDir.appendingPathComponent("\(layer)-2x.png"))
        } else {
            try writeJSON([
                "images": [
                    ["filename": "\(layer).png", "idiom": "tv"]
                ],
                "info": info
            ], to: imagesDir.appendingPathComponent("Contents.json"))
            try renderPNG(width: storeWidth, height: storeHeight, to: imagesDir.appendingPathComponent("\(layer).png"))
        }
    }
}

try makeImageStack("App Icon.imagestack", homeWidth: 400, homeHeight: 240, storeWidth: 1280, storeHeight: 768)
try makeImageStack("App Icon - App Store.imagestack", homeWidth: 400, homeHeight: 240, storeWidth: 1280, storeHeight: 768)

func makeTopShelfSet(_ name: String, width: Int, height: Int, prefix: String) throws {
    let imagesDir = brand.appendingPathComponent(name)
    try writeJSON([
        "images": [
            ["filename": "\(prefix)-1x.png", "idiom": "tv", "scale": "1x"],
            ["filename": "\(prefix)-2x.png", "idiom": "tv", "scale": "2x"]
        ],
        "info": info
    ], to: imagesDir.appendingPathComponent("Contents.json"))
    try renderPNG(width: width, height: height, to: imagesDir.appendingPathComponent("\(prefix)-1x.png"))
    try renderPNG(width: width * 2, height: height * 2, to: imagesDir.appendingPathComponent("\(prefix)-2x.png"))
}

try makeTopShelfSet("Top Shelf Image.imageset", width: 1920, height: 720, prefix: "TopShelf")
try makeTopShelfSet("Top Shelf Image Wide.imageset", width: 2320, height: 720, prefix: "TopShelfWide")

print("Generated tvOS app icon and top shelf assets at \(catalog.path)")
