// 맥에서만. 사용: swift frames.swift 녹화.mov 결과폴더
// 1/60초마다 뽑아 앞 장면과 달라진 것만 남긴다. 파일 이름은 실제 장면 시각(ms).
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let out = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let generator = AVAssetImageGenerator(asset: asset)
generator.requestedTimeToleranceBefore = .zero
generator.requestedTimeToleranceAfter = .zero
generator.maximumSize = CGSize(width: 402, height: 874)

var previous: Data?
var kept = 0
let seconds = CMTimeGetSeconds(asset.duration)
for i in 0..<Int(seconds * 60) {
    var actual = CMTime.zero
    guard let image = try? generator.copyCGImage(at: CMTime(value: CMTimeValue(i), timescale: 60), actualTime: &actual),
          let pixels = image.dataProvider?.data as Data?, pixels != previous else { continue }
    previous = pixels
    let name = String(format: "%06d.jpg", Int(CMTimeGetSeconds(actual) * 1000))
    let type = UTType.jpeg.identifier as CFString
    guard let file = CGImageDestinationCreateWithURL(out.appendingPathComponent(name) as CFURL, type, 1, nil) else { continue }
    CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
    if CGImageDestinationFinalize(file) { kept += 1 }
}
print("\(CommandLine.arguments[1]): \(seconds)초에서 장면 \(kept)장")
if kept == 0 { exit(1) }
