import AVFoundation
import AudioToolbox
import CoreAudio
import IOKit

/// One microphone, opened on its own. AVAudioEngine always joins a microphone to the speakers, and with Bluetooth
/// headphones that turns their music into telephone sound and then does not even start.
final class Mic {
    struct Trouble: Error { let why: String; var code: OSStatus = 0 }
    let device: AudioDeviceID
    private var unit: AudioUnit?, format: AVAudioFormat?, conv: AVAudioConverter?
    private let q: DispatchQueue, give: ([Float]) -> Void, to = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!

    private init(_ u: AudioUnit, _ d: AudioDeviceID, _ q: DispatchQueue, _ give: @escaping ([Float]) -> Void) { unit = u; device = d; self.q = q; self.give = give }
    deinit { close() }

    /// Sound arrives on `q`, 16,000 samples a second.
    static func open(on q: DispatchQueue, give: @escaping ([Float]) -> Void) throws -> Mic {
        guard let d = best() else { throw Trouble(why: "No microphone was found.") }
        func ok(_ s: OSStatus) throws { if s != noErr { throw Trouble(why: "The microphone could not be started.", code: s) } }
        var kind = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0), made: AudioUnit?
        guard let c = AudioComponentFindNext(nil, &kind) else { throw Trouble(why: "The microphone could not be started.") }; try ok(AudioComponentInstanceNew(c, &made)); guard let u = made else { throw Trouble(why: "The microphone could not be started.") }
        let m = Mic(u, d, q, give) // owns the unit from here, so an error below also puts it away
        var on: UInt32 = 1, off: UInt32 = 0, id = d, hw = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size), most: UInt32 = 8192
        try ok(AudioUnitSetProperty(u, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &on, 4))
        try ok(AudioUnitSetProperty(u, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &off, 4))
        try ok(AudioUnitSetProperty(u, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, 4))
        try ok(AudioUnitGetProperty(u, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1, &hw, &size))
        guard hw.mSampleRate > 0, hw.mChannelsPerFrame > 0, let f = AVAudioFormat(standardFormatWithSampleRate: hw.mSampleRate, channels: min(2, hw.mChannelsPerFrame)) else { throw Trouble(why: "No microphone was found.") }
        var ours = f.streamDescription.pointee; try ok(AudioUnitSetProperty(u, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &ours, size))
        var frames = UInt32(hw.mSampleRate * 0.032); _ = AudioUnitSetProperty(u, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &frames, 4) // about 30 wake-ups a second instead of 90
        _ = AudioUnitSetProperty(u, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &most, 4); m.format = f
        var back = AURenderCallbackStruct(inputProc: { me, flags, time, _, n, _ in Unmanaged<Mic>.fromOpaque(me).takeUnretainedValue().pull(flags, time, n) }, inputProcRefCon: Unmanaged.passUnretained(m).toOpaque())
        try ok(AudioUnitSetProperty(u, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, &back, UInt32(MemoryLayout<AURenderCallbackStruct>.size)))
        try ok(AudioUnitInitialize(u)); try ok(AudioOutputUnitStart(u)); return m
    }
    func close() { guard let u = unit else { return }; AudioOutputUnitStop(u); unit = nil; AudioUnitUninitialize(u); AudioComponentInstanceDispose(u) }

    private func pull(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ time: UnsafePointer<AudioTimeStamp>, _ n: UInt32) -> OSStatus { // on the sound system's own thread
        guard let unit, let format, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n) else { return noErr }
        b.frameLength = n; let s = AudioUnitRender(unit, flags, time, 1, n, b.mutableAudioBufferList); if s == noErr { q.async { [weak self] in self?.pass(b) } }; return s
    }
    private func pass(_ b: AVAudioPCMBuffer) {
        if conv == nil { conv = AVAudioConverter(from: b.format, to: to); conv?.downmix = true }
        guard unit != nil, let conv, let o = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * 16000 / b.format.sampleRate) + 32) else { return }
        var given = false; conv.convert(to: o, error: nil) { _, st in if given { st.pointee = .noDataNow; return nil }; given = true; st.pointee = .haveData; return b }
        if o.frameLength > 0 { give(Array(UnsafeBufferPointer(start: o.floatChannelData![0], count: Int(o.frameLength)))) }
    }

    // MARK: Which one

    static let changed = Notification.Name("kairo.mics")
    /// Say so when a microphone comes, goes or becomes the default. Once, for as long as the app runs.
    static let watch: Void = {
        for s in [kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDevices] { var a = at(s); AudioObjectAddPropertyListener(AudioObjectID(kAudioObjectSystemObject), &a, { _, _, _, _ in NotificationCenter.default.post(name: Mic.changed, object: nil); return noErr }, nil) }
    }()
    private static func at(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress { AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain) }
    /// Core Audio writes raw bytes. Only accept fixed-size, reference-free scalars.
    private static func get<T: BitwiseCopyable>(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, _ zero: T) -> T? {
        var address = at(selector), size = UInt32(MemoryLayout<T>.size), value = zero
        let status = withUnsafeMutableBytes(of: &value) { bytes -> OSStatus in
            guard let base = bytes.baseAddress else { return kAudioHardwareBadPropertySizeError }
            return AudioObjectGetPropertyData(device, &address, 0, nil, &size, base)
        }
        guard status == noErr, Int(size) == MemoryLayout<T>.size else { return nil }
        return value
    }
    static func kind(_ d: AudioDeviceID) -> UInt32 { get(d, kAudioDevicePropertyTransportType, UInt32(0)) ?? 0 }
    static func rate(_ d: AudioDeviceID) -> Double { get(d, kAudioDevicePropertyNominalSampleRate, Double(0)) ?? 0 }
    private static func hears(_ d: AudioDeviceID) -> Bool { var a = at(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput), n = UInt32(0); return AudioObjectGetPropertyDataSize(d, &a, 0, nil, &n) == noErr && n > 0 && get(d, kAudioDevicePropertyDeviceIsAlive, UInt32(0)) == 1 }
    /// A closed MacBook has its microphone disconnected.
    private static var shut: Bool { let e = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain")); defer { IOObjectRelease(e) }; return IORegistryEntryCreateCFProperty(e, "AppleClamshellState" as CFString, nil, 0)?.takeRetainedValue() as? Bool ?? false }
    /// The person's own choice of input, except that a Bluetooth headset's microphone would spoil its music: then the Mac's own.
    static func best() -> AudioDeviceID? {
        let sys = AudioObjectID(kAudioObjectSystemObject), now = get(sys, kAudioHardwarePropertyDefaultInputDevice, AudioDeviceID(0)).flatMap { $0 == 0 ? nil : $0 }
        if let now, hears(now), ![kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(kind(now)) { return now }
        var a = at(kAudioHardwarePropertyDevices), n: UInt32 = 0
        let stride = MemoryLayout<AudioDeviceID>.stride
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n) == noErr,
              n > 0, Int(n).isMultiple(of: stride) else { return now.flatMap { hears($0) ? $0 : nil } }
        var devices = [AudioDeviceID](repeating: 0, count: Int(n) / stride)
        let status = devices.withUnsafeMutableBytes { bytes -> OSStatus in
            guard let base = bytes.baseAddress else { return kAudioHardwareBadPropertySizeError }
            return AudioObjectGetPropertyData(sys, &a, 0, nil, &n, base)
        }
        guard status == noErr, Int(n).isMultiple(of: stride), Int(n) / stride <= devices.count else {
            return now.flatMap { hears($0) ? $0 : nil }
        }
        let all = devices.prefix(Int(n) / stride)
        if !shut, let own = all.first(where: { kind($0) == kAudioDeviceTransportTypeBuiltIn && hears($0) }) { return own }
        return now.flatMap { hears($0) ? $0 : nil } ?? all.first(where: hears)
    }
}
