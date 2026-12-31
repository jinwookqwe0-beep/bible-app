// 맥에서만. 사용: swift frames.swift 녹화.mov 결과폴더
// 녹화에 든 장면을 순서대로 읽어 앞 장면과 달라진 것만 남긴다. 파일 이름은 장면 시각(ms).
import AVFoundation
import CoreImage

let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let out = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let reader = try AVAssetReader(asset: asset)
let output = AVAssetReaderTrackOutput(track: asset.tracks(withMediaType: .video)[0],
                                      outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
reader.add(output)
reader.startReading()

let context = CIContext()
let space = CGColorSpace(name: CGColorSpace.sRGB)!
var previous: Data?
var read = 0, kept = 0
while let sample = output.copyNextSampleBuffer() {
    guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
    read += 1
    let image = CIImage(cvPixelBuffer: buffer).transformed(by: CGAffineTransform(scaleX: 1.0 / 3, y: 1.0 / 3))
    guard let jpeg = context.jpegRepresentation(of: image, colorSpace: space), jpeg != previous else { continue }
    previous = jpeg
    let ms = Int(CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample)) * 1000)
    try jpeg.write(to: out.appendingPathComponent(String(format: "%06d.jpg", ms)))
    kept += 1
}
print("\(CommandLine.arguments[1]): 장면 \(read)장 가운데 \(kept)장")
if let error = reader.error { print("읽기 오류: \(error)") }
if reader.status != .completed || kept == 0 { exit(1) }
