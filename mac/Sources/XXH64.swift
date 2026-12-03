// Free Space - catalogus van schijven, kaarten en projecten
// Copyright (C) 2026 Fred Raket
// Vrije software onder de GNU GPL v3.0 of later, zie LICENSE.

import Foundation

/// xxHash64: het controlegetal dat ook Silverstack, ShotPut Pro en ASC MHL gebruiken.
/// Even betrouwbaar als MD5 om fouten bij het kopiëren te vinden, maar vele keren sneller,
/// zodat de schijf (en niet de berekening) bepaalt hoe snel er gekopieerd wordt.
struct XXH64 {
    private static let p1: UInt64 = 11400714785074694791
    private static let p2: UInt64 = 14029467366897019727
    private static let p3: UInt64 = 1609587929392839161
    private static let p4: UInt64 = 9650029242287828579
    private static let p5: UInt64 = 2870177450012600261

    private var v1: UInt64
    private var v2: UInt64
    private var v3: UInt64
    private var v4: UInt64
    private var total: UInt64 = 0
    private var buf = [UInt8](repeating: 0, count: 32)
    private var bufLen = 0

    init(seed: UInt64 = 0) {
        v1 = seed &+ XXH64.p1 &+ XXH64.p2
        v2 = seed &+ XXH64.p2
        v3 = seed
        v4 = seed &- XXH64.p1
    }

    @inline(__always) private static func rotl(_ x: UInt64, _ r: UInt64) -> UInt64 {
        return (x << r) | (x >> (64 - r))
    }

    @inline(__always) private static func round(_ acc: UInt64, _ input: UInt64) -> UInt64 {
        var a = acc &+ (input &* p2)
        a = rotl(a, 31)
        return a &* p1
    }

    @inline(__always) private static func merge(_ h: UInt64, _ v: UInt64) -> UInt64 {
        let x = h ^ round(0, v)
        return (x &* p1) &+ p4
    }

    @inline(__always) private static func read64(_ p: UnsafeRawPointer, _ o: Int) -> UInt64 {
        return UInt64(littleEndian: p.loadUnaligned(fromByteOffset: o, as: UInt64.self))
    }

    @inline(__always) private static func read32(_ p: UnsafeRawPointer, _ o: Int) -> UInt64 {
        return UInt64(UInt32(littleEndian: p.loadUnaligned(fromByteOffset: o, as: UInt32.self)))
    }

    mutating func update(_ data: Data) {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in self.update(raw) }
    }

    mutating func update(_ raw: UnsafeRawBufferPointer) {
        let n = raw.count
        guard n > 0, let base = raw.baseAddress else { return }
        total &+= UInt64(n)
        var p = 0
        if bufLen > 0 {
            let take = min(32 - bufLen, n)
            for i in 0..<take { buf[bufLen + i] = raw[i] }
            bufLen += take
            p = take
            if bufLen < 32 { return }
            let (a, b, c, d) = buf.withUnsafeBytes { (bb: UnsafeRawBufferPointer) -> (UInt64, UInt64, UInt64, UInt64) in
                let q = bb.baseAddress!
                return (XXH64.round(v1, XXH64.read64(q, 0)), XXH64.round(v2, XXH64.read64(q, 8)),
                        XXH64.round(v3, XXH64.read64(q, 16)), XXH64.round(v4, XXH64.read64(q, 24)))
            }
            v1 = a; v2 = b; v3 = c; v4 = d
            bufLen = 0
        }
        var a = v1, b = v2, c = v3, d = v4
        while n - p >= 32 {
            a = XXH64.round(a, XXH64.read64(base, p))
            b = XXH64.round(b, XXH64.read64(base, p + 8))
            c = XXH64.round(c, XXH64.read64(base, p + 16))
            d = XXH64.round(d, XXH64.read64(base, p + 24))
            p += 32
        }
        v1 = a; v2 = b; v3 = c; v4 = d
        while p < n {
            buf[bufLen] = raw[p]
            bufLen += 1
            p += 1
        }
    }

    func digest() -> UInt64 {
        var h: UInt64
        if total >= 32 {
            h = XXH64.rotl(v1, 1) &+ XXH64.rotl(v2, 7) &+ XXH64.rotl(v3, 12) &+ XXH64.rotl(v4, 18)
            h = XXH64.merge(h, v1)
            h = XXH64.merge(h, v2)
            h = XXH64.merge(h, v3)
            h = XXH64.merge(h, v4)
        } else {
            h = v3 &+ XXH64.p5
        }
        h = h &+ total
        let n = bufLen
        buf.withUnsafeBytes { (bb: UnsafeRawBufferPointer) in
            let q = bb.baseAddress!
            var p = 0
            while n - p >= 8 {
                h ^= XXH64.round(0, XXH64.read64(q, p))
                h = (XXH64.rotl(h, 27) &* XXH64.p1) &+ XXH64.p4
                p += 8
            }
            if n - p >= 4 {
                h ^= XXH64.read32(q, p) &* XXH64.p1
                h = (XXH64.rotl(h, 23) &* XXH64.p2) &+ XXH64.p3
                p += 4
            }
            while p < n {
                h ^= UInt64(bb[p]) &* XXH64.p5
                h = XXH64.rotl(h, 11) &* XXH64.p1
                p += 1
            }
        }
        h ^= h >> 33
        h = h &* XXH64.p2
        h ^= h >> 29
        h = h &* XXH64.p3
        h ^= h >> 32
        return h
    }

    /// Zoals in een MHL-bestand: 16 hexadecimale tekens.
    func hex() -> String { String(format: "%016llx", digest()) }
}
