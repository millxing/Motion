import AVFoundation
import CoreImage

struct Treatment: Codable, Equatable {
    var start = 0.0
    var end: Double?
    var scale = "Fill"
    var zoom = 1.0
    var horizontal = 0.0
    var vertical = 0.0
    var dim = 0.0
    var brightness = 0.0
    var saturation = 1.0
    var contrast = 1.0
    var blur = 0.0
    var speed = 1.0

    func range(duration: Double) throws -> CMTimeRange {
        let stop = end ?? duration
        guard duration.isFinite, start >= 0, stop <= duration + 0.001,
              stop - start >= min(0.1, duration), stop > start else {
            throw NSError(domain: "Motion", code: 1, userInfo: [NSLocalizedDescriptionKey: "Choose an end time after the start time. Leave at least 0.1 seconds."])
        }
        return CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 60000),
                           end: CMTime(seconds: min(duration, stop), preferredTimescale: 60000))
    }

    var usesFilters: Bool { brightness != 0 || saturation != 1 || contrast != 1 || blur != 0 || dim != 0 }

    func filtered(_ input: CIImage) -> CIImage {
        var image = input.applyingFilter("CIColorControls", parameters: [
            kCIInputBrightnessKey: brightness, kCIInputContrastKey: contrast, kCIInputSaturationKey: saturation
        ])
        if blur > 0 {
            image = image.clampedToExtent().applyingGaussianBlur(sigma: blur).cropped(to: input.extent)
        }
        if dim > 0 {
            let gain = 1 - dim
            image = image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: gain, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: gain, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: gain, w: 0)
            ])
        }
        return image
    }
}
