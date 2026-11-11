// fft_test.swift — differential test of the vDSP FFT pipeline used by Spectrum.
//
// Compares, on identical signals, the magnitude spectra produced by:
//   1. A reference hand-rolled Cooley–Tukey FFT (natural-order output) of the
//      in-order windowed signal — known-correct behavior.
//   2. The new-SDK vDSP real-signal path exactly as Spectrum runs it:
//         • even/odd de-interleave  (realp = even samples, imagp = odd samples)
//         • vDSP_fft_zrop (forward, in-place on the split complex)
//         • vDSP_zvabs → half-spectrum magnitudes
//     vDSP's forward transform applies a ×2 scale vs the plain unnormalized
//     DFT, so the reference is doubled before comparing.
//
// It reports where a known tone lands (natural bin vs bit-reversed bin) and the
// max magnitude error, confirming the even/odd layout, natural-order output,
// DC/Nyquist slot-0 packing, and the ×2 scale. Build/run:
//     swiftc -O tools/fft_test.swift -o /tmp/fft_test && /tmp/fft_test

import Foundation
import Accelerate

let N = 2048
let half = N / 2
let log2N = 11 // log2(N) — the new SDK takes LOG2(n), not n

func bitrev(_ k: Int, bits: Int) -> Int {
    var r = 0
    for i in 0..<bits { r = (r << 1) | ((k >> i) & 1) }
    return r
}

// Reference FFT — a copy of Spectrum.fft (hand-rolled; natural-order output).
func refFFT(_ re: inout [Float], _ im: inout [Float]) {
    let n = re.count
    guard n > 1, n & (n - 1) == 0 else { return }
    var j = 0
    for i in 1..<n {
        var bit = n >> 1
        while j & bit != 0 { j ^= bit; bit >>= 1 }
        j ^= bit
        if i < j { re.swapAt(i, j); im.swapAt(i, j) }
    }
    var len = 2
    while len <= n {
        let ang = -2 * Double.pi / Double(len)
        let wlenR = Float(cos(ang)); let wlenI = Float(sin(ang))
        let h = len >> 1
        var i = 0
        while i < n {
            var wr: Float = 1, wi: Float = 0
            for k in 0..<h {
                let a = i + k, b = i + k + h
                let tr = wr * re[b] - wi * im[b]
                let ti = wr * im[b] + wi * re[b]
                re[b] = re[a] - tr; im[b] = im[a] - ti
                re[a] += tr; im[a] += ti
                let nwr = wr * wlenR - wi * wlenI
                wi = wr * wlenI + wi * wlenR
                wr = nwr
            }
            i += len
        }
        len <<= 1
    }
}

func hann(_ n: Int) -> [Float] {
    (0..<n).map { 0.5 * (1 - Float(cos(2 * .pi * Float($0) / Float(n)))) }
}

func peak(_ m: [Float], upTo: Int) -> (Int, Float) {
    var pk = 0, pv: Float = 0
    for k in 0...upTo where m[k] > pv { pv = m[k]; pk = k }
    return (pk, pv)
}

/// The Spectrum pipeline: even/odd de-interleave → vDSP_fft_zrop → vDSP_zvabs.
func vdspMags(_ win: [Float], setup: FFTSetup) -> [Float] {
    var realp = [Float](repeating: 0, count: half)
    var imagp = [Float](repeating: 0, count: half)
    for j in 0..<half { realp[j] = win[2*j]; imagp[j] = win[2*j + 1] }
    var mags = [Float](repeating: 0, count: half)
    realp.withUnsafeMutableBufferPointer { rb in
        imagp.withUnsafeMutableBufferPointer { ib in
            var split = DSPSplitComplex(realp: rb.baseAddress!, imagp: ib.baseAddress!)
            vDSP_fft_zrop(setup, &split, 1, &split, 1, vDSP_Length(log2N),
                          FFTDirection(FFT_FORWARD))
            vDSP_zvabs(&split, 1, &mags, 1, vDSP_Length(half))
        }
    }
    mags[0] = abs(realp[0]) // slot 0 packs DC + Nyquist; keep DC alone
    return mags
}

func run(_ name: String, _ signal: [Float], setup: FFTSetup) {
    print("=== \(name) (N=\(N)) ===")

    // Reference: in-order DFT, doubled to match vDSP's ×2 forward scale.
    var rRe = signal
    var rIm = [Float](repeating: 0, count: N)
    refFFT(&rRe, &rIm)
    var refMags = [Float](repeating: 0, count: half)
    for k in 0..<half { refMags[k] = 2 * Float((rRe[k]*rRe[k] + rIm[k]*rIm[k]).squareRoot()) }
    refMags[0] = 2 * abs(rRe[0])
    let refPeak = peak(refMags, upTo: half - 1)

    let cand = vdspMags(signal, setup: setup)
    let cPk = peak(cand, upTo: half - 1)

    // Natural-order mapping (zrop output is natural for the real-signal half).
    var maxNat: Float = 0
    for k in 0..<half { maxNat = max(maxNat, abs(refMags[k] - cand[k])) }
    // Bit-reversed mapping, for contrast.
    var maxBR: Float = 0, nBR = 0
    for k in 0..<half {
        let bk = bitrev(k, bits: log2N)
        if bk < half { maxBR = max(maxBR, abs(refMags[bk] - cand[k])); nBR += 1 }
    }
    let scale = refMags.max() ?? 1
    print("  ref  peak bin=\(refPeak.0) (mag \(String(format: "%.2f", refPeak.1)))")
    print(String(format:
        "  vDSP peak bin=\(cPk.0) (mag %.2f)   max|Δ| natural=%.4f (%.3f%%)   bitrev=%.4f (%d bins)",
        cPk.1, maxNat, 100 * maxNat / max(1e-6, scale), maxBR, nBR))
    print("")
}

let setup = vDSP_create_fftsetup(vDSP_Length(log2N), FFTRadix(FFT_FORWARD))
guard let setup else {
    print("vDSP_create_fftsetup(11) FAILED — no vDSP result")
    exit(1)
}
defer { vDSP_destroy_fftsetup(setup) }

// A 1000 Hz sine, 0.8 amplitude, Hann-windowed, at 48 kHz.
// Expected bin: 1000 * 2048 / 48000 = 42.67 → bins 42/43.
var sine = [Float](repeating: 0, count: N)
let w = hann(N)
for i in 0..<N { sine[i] = 0.8 * Float(sin(2 * .pi * 1000.0 * Double(i) / 48_000)) * w[i] }
run("1000 Hz tone @ 48 kHz, Hann windowed", sine, setup: setup)

// Random noise (deterministic) — exercises the whole spectrum, not just one bin.
var state: UInt64 = 0x9E3779B97F4A7C15
func rand() -> Float {
    state ^= state << 13; state ^= state >> 7; state ^= state << 17
    return (Float(state & 0xFFFFF) / Float(0xFFFFF)) * 2 - 1
}
var noise = [Float](repeating: 0, count: N)
for i in 0..<N { noise[i] = rand() * w[i] }
run("random noise, Hann windowed", noise, setup: setup)

// An on-bin cosine (m=5): a single spectral line at bin 5 (and N-5).
var cos5 = [Float](repeating: 0, count: N)
for i in 0..<N { cos5[i] = Float(cos(2 * .pi * 5.0 * Double(i) / Double(N))) }
run("on-bin cosine m=5", cos5, setup: setup)

print("done.")
