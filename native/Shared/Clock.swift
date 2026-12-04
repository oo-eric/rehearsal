import Darwin

/// One monotonic clock for everything that keeps time: the beat timeline, the audio
/// scheduler, and the linked-device clock offsets. Milliseconds, like the web app's
/// performance.now(), so sync messages stay wire-compatible with the old builds.
///
/// It is mach_absolute_time, which is also what Core Audio stamps buffers with
/// (AudioTimeStamp.mHostTime), so a beat time converts straight into a sample position.
enum HostClock {
    private static let timebase: mach_timebase_info_data_t = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return tb
    }()

    static func now() -> Double { ms(hostTime: mach_absolute_time()) }

    static func ms(hostTime: UInt64) -> Double {
        Double(hostTime) * Double(timebase.numer) / Double(timebase.denom) / 1_000_000
    }

    /// Wall clock (ms since 1970), for "who changed something last" across devices.
    static func wall() -> Double {
        var tv = timeval()
        gettimeofday(&tv, nil)
        return Double(tv.tv_sec) * 1000 + Double(tv.tv_usec) / 1000
    }
}

/// Tap tempo: the stage's T key and the editor's Tap button. Times in ms (HostClock).
/// A pause of over two seconds starts over; the last six taps are averaged.
struct TapTempo {
    private(set) var taps: [Double] = []

    /// Returns the tempo once there are three taps, else nil (`taps.count` says how many).
    mutating func tap(at now: Double = HostClock.now()) -> Double? {
        if let last = taps.last, now - last > 2000 { taps = [] }
        taps.append(now)
        if taps.count > 6 { taps.removeFirst() }
        guard taps.count >= 3 else { return nil }
        return 60000 / ((taps.last! - taps.first!) / Double(taps.count - 1))
    }
}
