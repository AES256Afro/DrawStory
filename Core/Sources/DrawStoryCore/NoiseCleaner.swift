import Accelerate
import Foundation

/// Takes steady background noise out of a recorded voice: a fan, hiss, a hum, the sound of the room itself.
///
/// The quietest stretches of a take are taken to be the noise alone. What they hold in each band of pitch is then
/// taken out of the whole take, most where a band holds little else, and rumble below the voice is cut. Sounds that
/// come and go, such as a door or a second voice, stay.
public enum NoiseCleaner {
    /// Samples in one stretch that is looked at, and how far the next one starts after it.
    static let frame = 1024
    static let hop = 256
    /// How much of the noise's own level is taken out. Above 1 its ups and downs go too.
    static let over: Float = 3
    /// The least that is left of a band, so the background goes quiet without ringing. 0.1 is 20 dB down.
    static let floor: Float = 0.1
    /// How much of a band's opening is kept from one stretch to the next, so the end of a word is not clipped.
    static let hold: Float = 0.7
    /// A take whose quietest stretches have more than this share of its average power has no pause to learn the
    /// noise from, and is left alone.
    static let needsPause: Float = 0.25
    /// Where the rumble cut starts, in hertz: handling noise, wind, a truck outside. A voice starts above it.
    static let rumble = 80.0

    /// The same take with its steady noise turned down. A take too short to learn from and a silent one come back
    /// unchanged. One without a pause only loses its rumble.
    public static func clean(_ samples: [Float], sampleRate: Double) -> [Float] {
        let n = frame
        let half = n / 2
        guard sampleRate > 0, samples.count >= n * 8,
              let setup = vDSP_create_fftsetup(vDSP_Length(log2(Double(n)).rounded()), FFTRadix(kFFTRadix2)) else { return samples }
        defer { vDSP_destroy_fftsetup(setup) }

        // The square root of a Hann window, used going in and coming out: the overlapping stretches then add up evenly.
        var hann = [Float](repeating: 0, count: n)
        vDSP_hann_window(&hann, vDSP_Length(n), Int32(vDSP_HANN_DENORM))
        let window = hann.map { $0.squareRoot() }

        // The rumble goes first. Left in, a steady hum would be louder than the pauses and hide them.
        let voiceBand = highPassed(highPassed(samples, at: rumble, sampleRate: sampleRate), at: rumble, sampleRate: sampleRate)
        // A frame of silence at each end, so the first and last samples are covered as often as the rest.
        let padded = [Float](repeating: 0, count: n) + voiceBand + [Float](repeating: 0, count: n)
        let count = (padded.count - n) / hop + 1

        // How loud each stretch is, to find the quiet ones.
        var energy = [Float](repeating: 0, count: count)
        var windowed = [Float](repeating: 0, count: n)
        for t in 0..<count {
            padded.withUnsafeBufferPointer { vDSP_vmul($0.baseAddress! + t * hop, 1, window, 1, &windowed, 1, vDSP_Length(n)) }
            vDSP_svesq(windowed, 1, &energy[t], vDSP_Length(n))
        }
        // Digital silence is not the room's noise: a take made by the speech voice has stretches of exact zero.
        let sounding = energy.indices.filter { energy[$0] > 1e-9 }.sorted { energy[$0] < energy[$1] }
        guard sounding.count >= 40 else { return samples }
        let quiet = Array(sounding.prefix(max(8, sounding.count / 10)))
        let noiseLevel = quiet.reduce(Float(0)) { $0 + energy[$1] } / Float(quiet.count)
        let wholeLevel = sounding.reduce(Float(0)) { $0 + energy[$1] } / Float(sounding.count)
        guard noiseLevel < needsPause * wholeLevel else { return voiceBand }

        var real = [Float](repeating: 0, count: half)
        var imaginary = [Float](repeating: 0, count: half)
        let log2n = vDSP_Length(log2(Double(n)).rounded())

        /// The spectrum of the stretch that starts at `start`, left in `real` and `imaginary`.
        func transform(at start: Int) {
            padded.withUnsafeBufferPointer { vDSP_vmul($0.baseAddress! + start, 1, window, 1, &windowed, 1, vDSP_Length(n)) }
            real.withUnsafeMutableBufferPointer { r in
                imaginary.withUnsafeMutableBufferPointer { i in
                    var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                    windowed.withUnsafeBufferPointer {
                        $0.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                            vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
                }
            }
        }

        // What the noise holds in each band, from the quiet stretches. Band 0 packs the two ends of the range,
        // which hold no voice and are cut below.
        var noise = [Float](repeating: 0, count: half)
        for t in quiet {
            transform(at: t * hop)
            for k in 1..<half {
                noise[k] += real[k] * real[k] + imaginary[k] * imaginary[k]
            }
        }
        for k in 1..<half {
            noise[k] /= Float(quiet.count)
        }

        var output = [Float](repeating: 0, count: padded.count)
        var gain = [Float](repeating: 1, count: half)
        var raw = [Float](repeating: 1, count: half)
        var held = [Float](repeating: 0, count: half)
        var back = [Float](repeating: 0, count: n)
        // A forward and a backward transform together multiply by 2 n, and four overlapping Hann windows add up to 2.
        var scale = 1 / Float(2 * n) / 2

        for t in 0..<count {
            transform(at: t * hop)
            for k in 1..<half {
                let power = max(real[k] * real[k] + imaginary[k] * imaginary[k], 1e-20)
                raw[k] = max(1 - over * noise[k] / power, floor * floor).squareRoot()
            }
            raw[0] = raw[1]
            for k in 0..<half {
                // A band opens with its neighbors, which takes out the chirping single bands leave behind.
                let around = 0.25 * raw[max(k - 1, 0)] + 0.5 * raw[k] + 0.25 * raw[min(k + 1, half - 1)]
                held[k] = max(around, hold * held[k])
                gain[k] = min(held[k], 1)
            }
            vDSP_vmul(real, 1, gain, 1, &real, 1, vDSP_Length(half))
            vDSP_vmul(imaginary, 1, gain, 1, &imaginary, 1, vDSP_Length(half))

            real.withUnsafeMutableBufferPointer { r in
                imaginary.withUnsafeMutableBufferPointer { i in
                    var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Inverse))
                    back.withUnsafeMutableBufferPointer {
                        $0.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                            vDSP_ztoc(&split, 1, $0, 2, vDSP_Length(half))
                        }
                    }
                }
            }
            vDSP_vmul(back, 1, window, 1, &back, 1, vDSP_Length(n))
            vDSP_vsmul(back, 1, &scale, &back, 1, vDSP_Length(n))
            output.withUnsafeMutableBufferPointer {
                vDSP_vadd($0.baseAddress! + t * hop, 1, back, 1, $0.baseAddress! + t * hop, 1, vDSP_Length(n))
            }
        }
        return Array(output[n..<(n + samples.count)])
    }

    /// A second-order high-pass: everything under `cutoff` hertz is turned down, 12 dB for each halving of pitch.
    static func highPassed(_ samples: [Float], at cutoff: Double, sampleRate: Double) -> [Float] {
        let w = 2 * Double.pi * cutoff / sampleRate
        let alpha = sin(w) / (2 * 0.5.squareRoot())
        let a0 = 1 + alpha
        let b0 = (1 + cos(w)) / 2 / a0
        let b1 = -(1 + cos(w)) / a0
        let a1 = -2 * cos(w) / a0
        let a2 = (1 - alpha) / a0
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        return samples.map { sample in
            let x = Double(sample)
            let y = b0 * x + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2
            x2 = x1
            x1 = x
            y2 = y1
            y1 = y
            return Float(y)
        }
    }
}
