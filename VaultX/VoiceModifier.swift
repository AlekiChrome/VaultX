//
//  VoiceModifier.swift
//  VaultX
//
//  Real-time voice modification for identity protection on calls.
//  The caller's microphone audio runs through AVAudioUnitTimePitch,
//  AVAudioUnitDistortion and AVAudioUnitReverb inside WebRTC's own
//  capture path, so the altered voice is what gets encoded and sent.
//

import AVFoundation
import Combine
import Synchronization
@preconcurrency import WebRTC

// MARK: - Voice Modifier Presets

nonisolated enum VoiceModifier: String, CaseIterable, Identifiable {
    case none       = "none"
    case deep       = "deep"
    case high       = "high"
    case robot      = "robot"
    case anonymous  = "anonymous"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none:      return "Normal"
        case .deep:      return "Deep"
        case .high:      return "High"
        case .robot:     return "Robot"
        case .anonymous: return "Anonymous"
        }
    }

    var icon: String {
        switch self {
        case .none:      return "waveform"
        case .deep:      return "waveform.path"
        case .high:      return "waveform.badge.plus"
        case .robot:     return "cpu.fill"
        case .anonymous: return "theatermasks.fill"
        }
    }

    var description: String {
        switch self {
        case .none:      return "Your natural voice"
        case .deep:      return "Lowered pitch"
        case .high:      return "Raised pitch"
        case .robot:     return "Synthetic distortion"
        case .anonymous: return "Identity-obscuring blend"
        }
    }

    private static let savedKey = "vaultx.voiceModifier"

    /// The last chosen modifier, kept across restarts.
    static var saved: VoiceModifier {
        get { UserDefaults.standard.string(forKey: savedKey).flatMap(VoiceModifier.init) ?? .none }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: savedKey) }
    }

    /// Pitch shift in cents (100 cents = 1 semitone)
    var pitchCents: Float {
        switch self {
        case .none:      return 0
        case .deep:      return -400   // -4 semitones
        case .high:      return 600    // +6 semitones
        case .robot:     return -100
        case .anonymous: return -250
        }
    }

    var reverbPreset: AVAudioUnitReverbPreset? {
        switch self {
        case .anonymous: return .mediumRoom
        default:         return nil
        }
    }

    var reverbMix: Float {
        switch self {
        case .anonymous: return 22
        default:         return 0
        }
    }

    var distortionPreset: AVAudioUnitDistortionPreset? {
        switch self {
        case .robot:     return .speechRadioTower
        case .anonymous: return .speechWaves
        default:         return nil
        }
    }

    var distortionMix: Float {
        switch self {
        case .robot:     return 55
        case .anonymous: return 12
        default:         return 0
        }
    }
}

// MARK: - Voice Modifier Engine

/// Holds the chosen modifier and hands it to the call audio device.
/// The effect itself runs inside WebRTC's capture path (see
/// `VoiceModifierAudioDevice`), so this type never touches the audio
/// session or the audio hardware.
@MainActor
final class VoiceModifierEngine: ObservableObject {

    static let shared = VoiceModifierEngine()

    @Published private(set) var currentModifier = VoiceModifier.saved

    private init() {}

    // MARK: - Public API

    /// Choose a modifier from Settings. It applies to the next call,
    /// or to the current call straight away if one is live.
    func select(_ modifier: VoiceModifier) {
        apply(modifier)
    }

    /// Choose a modifier during a call. The outgoing audio changes immediately.
    func apply(_ modifier: VoiceModifier) {
        currentModifier = modifier
        VoiceModifier.saved = modifier
        VoiceModifierAudioDevice.shared.setModifier(modifier)
    }
}

// MARK: - Call Audio Device

/// Audio device given to WebRTC in place of its built-in one, so the
/// microphone audio goes through the voice effect before WebRTC encodes
/// and sends it. Uses Apple's voice-processing IO unit, which keeps echo
/// cancellation, and leaves the audio session to CallKit and CallManager.
nonisolated final class VoiceModifierAudioDevice: NSObject, RTCAudioDevice, @unchecked Sendable {

    static let shared = VoiceModifierAudioDevice()

    private static let sampleRate: Double = 48_000
    private static let maxFrames: UInt32 = 4096

    private let lock = NSLock()
    private let effects: VoiceEffectChain

    // Set up before the unit starts and cleared after it stops.
    private var delegate: RTCAudioDeviceDelegate?
    private var deliverRecordedData: RTCAudioDeviceDeliverRecordedDataBlock?
    private var getPlayoutData: RTCAudioDeviceGetPlayoutDataBlock?
    private var unit: AudioUnit?

    // Guarded by `lock`.
    private var initialized = false
    private var playoutInitialized = false
    private var recordingInitialized = false
    private var unitRunning = false
    private var hasStartedBefore = false

    // Read on the audio thread.
    private let playing = Atomic<Bool>(false)
    private let recording = Atomic<Bool>(false)

    // Audio-thread buffers, allocated once.
    private let micSamples: UnsafeMutablePointer<Float>
    private let micList: UnsafeMutablePointer<AudioBufferList>
    private let pcmSamples: UnsafeMutablePointer<Int16>
    private let pcmList: UnsafeMutablePointer<AudioBufferList>

    private override init() {
        let frames = Int(Self.maxFrames)
        effects = VoiceEffectChain(sampleRate: Self.sampleRate, maxFrames: Self.maxFrames)
        micSamples = .allocate(capacity: frames)
        micSamples.initialize(repeating: 0, count: frames)
        micList = .allocate(capacity: 1)
        micList.initialize(to: AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: UnsafeMutableRawPointer(micSamples))))
        pcmSamples = .allocate(capacity: frames)
        pcmSamples.initialize(repeating: 0, count: frames)
        pcmList = .allocate(capacity: 1)
        pcmList.initialize(to: AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: UnsafeMutableRawPointer(pcmSamples))))
        super.init()
        // Applied here so a call never starts with the natural voice by mistake.
        effects.apply(.saved)
    }

    func setModifier(_ modifier: VoiceModifier) {
        effects.apply(modifier)
    }

    // MARK: CallKit audio session hooks

    /// CallKit activated the audio session: start the unit if WebRTC
    /// asked for audio before the session was ready.
    func audioSessionDidActivate() {
        let restarted = lock.withLock { () -> Bool in
            guard playing.load(ordering: .relaxed) || recording.load(ordering: .relaxed) else { return false }
            return startUnitLocked()
        }
        if restarted { notifyRestart() }
    }

    func audioSessionDidDeactivate() {
        lock.withLock { stopUnitLocked() }
    }

    // MARK: RTCAudioDevice

    var deviceInputSampleRate: Double { Self.sampleRate }
    var inputIOBufferDuration: TimeInterval { AVAudioSession.sharedInstance().ioBufferDuration }
    var inputNumberOfChannels: Int { 1 }
    var inputLatency: TimeInterval { AVAudioSession.sharedInstance().inputLatency }

    var deviceOutputSampleRate: Double { Self.sampleRate }
    var outputIOBufferDuration: TimeInterval { AVAudioSession.sharedInstance().ioBufferDuration }
    var outputNumberOfChannels: Int { 1 }
    var outputLatency: TimeInterval { AVAudioSession.sharedInstance().outputLatency }

    var isInitialized: Bool { lock.withLock { initialized } }
    var isPlayoutInitialized: Bool { lock.withLock { playoutInitialized } }
    var isRecordingInitialized: Bool { lock.withLock { recordingInitialized } }
    var isPlaying: Bool { playing.load(ordering: .relaxed) }
    var isRecording: Bool { recording.load(ordering: .relaxed) }

    func initialize(with delegate: RTCAudioDeviceDelegate) -> Bool {
        lock.withLock {
            self.delegate       = delegate
            deliverRecordedData = delegate.deliverRecordedData
            getPlayoutData      = delegate.getPlayoutData
            initialized         = true
        }
        return true
    }

    func terminateDevice() -> Bool {
        playing.store(false, ordering: .relaxed)
        recording.store(false, ordering: .relaxed)
        lock.withLock {
            stopUnitLocked()
            if let unit {
                AudioUnitUninitialize(unit)
                AudioComponentInstanceDispose(unit)
            }
            unit                 = nil
            delegate             = nil
            deliverRecordedData  = nil
            getPlayoutData       = nil
            initialized          = false
            playoutInitialized   = false
            recordingInitialized = false
            hasStartedBefore     = false
        }
        return true
    }

    func initializePlayout() -> Bool {
        lock.withLock {
            playoutInitialized = createUnitIfNeededLocked()
            return playoutInitialized
        }
    }

    func startPlayout() -> Bool {
        playing.store(true, ordering: .relaxed)
        return startIfPossible()
    }

    func stopPlayout() -> Bool {
        playing.store(false, ordering: .relaxed)
        lock.withLock {
            playoutInitialized = false
            if !recording.load(ordering: .relaxed) { stopUnitLocked() }
        }
        return true
    }

    func initializeRecording() -> Bool {
        lock.withLock {
            recordingInitialized = createUnitIfNeededLocked()
            return recordingInitialized
        }
    }

    func startRecording() -> Bool {
        recording.store(true, ordering: .relaxed)
        return startIfPossible()
    }

    func stopRecording() -> Bool {
        recording.store(false, ordering: .relaxed)
        lock.withLock {
            recordingInitialized = false
            if !playing.load(ordering: .relaxed) { stopUnitLocked() }
        }
        return true
    }

    // MARK: Unit lifecycle

    private func startIfPossible() -> Bool {
        var restarted = false
        let ok = lock.withLock { () -> Bool in
            guard createUnitIfNeededLocked() else { return false }
            restarted = startUnitLocked()
            // If the session isn't active yet the start fails; it is
            // retried from audioSessionDidActivate().
            return true
        }
        if restarted { notifyRestart() }
        return ok
    }

    /// Returns true when the unit was started again after an earlier run,
    /// in which case WebRTC must be told its audio thread may change.
    private func startUnitLocked() -> Bool {
        guard let unit, !unitRunning else { return false }
        let status = AudioOutputUnitStart(unit)
        guard status == noErr else {
            print("[VoiceModifier] Audio unit failed to start: \(status)")
            return false
        }
        unitRunning = true
        defer { hasStartedBefore = true }
        return hasStartedBefore
    }

    private func stopUnitLocked() {
        guard let unit, unitRunning else { return }
        AudioOutputUnitStop(unit)
        unitRunning = false
    }

    private func notifyRestart() {
        let delegate = lock.withLock { self.delegate }
        delegate?.notifyAudioInputInterrupted()
        delegate?.notifyAudioOutputInterrupted()
    }

    private func createUnitIfNeededLocked() -> Bool {
        if unit != nil { return true }

        var description = AudioComponentDescription(
            componentType:         kAudioUnitType_Output,
            componentSubType:      kAudioUnitSubType_VoiceProcessingIO,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags:        0,
            componentFlagsMask:    0)
        guard let component = AudioComponentFindNext(nil, &description) else { return false }
        var created: AudioUnit?
        guard AudioComponentInstanceNew(component, &created) == noErr, let newUnit = created else { return false }

        let refCon = Unmanaged.passUnretained(self).toOpaque()
        let capture = AURenderCallbackStruct(
            inputProc: { refCon, flags, timeStamp, _, frames, _ in
                Unmanaged<VoiceModifierAudioDevice>.fromOpaque(refCon).takeUnretainedValue()
                    .captureMic(flags: flags, timeStamp: timeStamp, frames: frames)
            },
            inputProcRefCon: refCon)
        let playout = AURenderCallbackStruct(
            inputProc: { refCon, flags, timeStamp, _, frames, ioData in
                Unmanaged<VoiceModifierAudioDevice>.fromOpaque(refCon).takeUnretainedValue()
                    .renderPlayout(flags: flags, timeStamp: timeStamp, frames: frames, ioData: ioData)
            },
            inputProcRefCon: refCon)

        let ok =
            Self.set(newUnit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, UInt32(1)) &&
            Self.set(newUnit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, UInt32(1)) &&
            Self.set(newUnit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, Self.streamFormat(float: true)) &&
            Self.set(newUnit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, Self.streamFormat(float: false)) &&
            Self.set(newUnit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, Self.maxFrames) &&
            Self.set(newUnit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 1, capture) &&
            Self.set(newUnit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, playout) &&
            AudioUnitInitialize(newUnit) == noErr

        guard ok else {
            print("[VoiceModifier] Audio unit setup failed")
            AudioComponentInstanceDispose(newUnit)
            return false
        }
        unit = newUnit
        return true
    }

    private static func set<T>(_ unit: AudioUnit, _ property: AudioUnitPropertyID,
                               _ scope: AudioUnitScope, _ element: AudioUnitElement, _ value: T) -> Bool {
        var value = value
        return AudioUnitSetProperty(unit, property, scope, element, &value, UInt32(MemoryLayout<T>.size)) == noErr
    }

    /// Mono 48 kHz: Float32 for the mic (fed to the effect), Int16 for
    /// playout (what WebRTC hands back).
    private static func streamFormat(float: Bool) -> AudioStreamBasicDescription {
        let bytes: UInt32 = float ? 4 : 2
        return AudioStreamBasicDescription(
            mSampleRate:       sampleRate,
            mFormatID:         kAudioFormatLinearPCM,
            mFormatFlags:      (float ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger) | kAudioFormatFlagIsPacked,
            mBytesPerPacket:   bytes,
            mFramesPerPacket:  1,
            mBytesPerFrame:    bytes,
            mChannelsPerFrame: 1,
            mBitsPerChannel:   bytes * 8,
            mReserved:         0)
    }

    // MARK: Audio thread

    /// Pull the mic samples, run them through the effect, and pass them
    /// to WebRTC as 16-bit PCM.
    private func captureMic(flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
                            timeStamp: UnsafePointer<AudioTimeStamp>,
                            frames: UInt32) -> OSStatus {
        guard let unit, frames <= Self.maxFrames else { return noErr }
        micList.pointee.mBuffers.mDataByteSize = frames * 4
        let status = AudioUnitRender(unit, flags, timeStamp, 1, frames, micList)
        guard status == noErr,
              recording.load(ordering: .relaxed),
              let deliverRecordedData
        else { return status }

        effects.process(micSamples, frames: frames)

        for i in 0..<Int(frames) {
            pcmSamples[i] = Int16(max(-1, min(1, micSamples[i])) * Float(Int16.max))
        }
        pcmList.pointee.mBuffers.mDataByteSize = frames * 2
        return deliverRecordedData(flags, timeStamp, 1, frames, UnsafePointer(pcmList), nil, nil)
    }

    private func renderPlayout(flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
                               timeStamp: UnsafePointer<AudioTimeStamp>,
                               frames: UInt32,
                               ioData: UnsafeMutablePointer<AudioBufferList>?) -> OSStatus {
        guard let ioData else { return noErr }
        if playing.load(ordering: .relaxed), let getPlayoutData {
            return getPlayoutData(flags, timeStamp, 0, frames, ioData)
        }
        for buffer in UnsafeMutableAudioBufferListPointer(ioData) {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
        flags.pointee.insert(.unitRenderAction_OutputIsSilence)
        return noErr
    }
}

// MARK: - Effect Chain

/// pitch → distortion → reverb, run by an AVAudioEngine in manual
/// rendering mode so it processes the call's mic samples in place
/// without opening its own audio session or hardware I/O.
nonisolated final class VoiceEffectChain: @unchecked Sendable {

    private let engine     = AVAudioEngine()
    private let timePitch  = AVAudioUnitTimePitch()
    private let distortion = AVAudioUnitDistortion()
    private let reverb     = AVAudioUnitReverb()

    private let maxFrames: UInt32
    private var renderBlock: AVAudioEngineManualRenderingBlock?
    private let active = Atomic<Bool>(false)

    // Audio-thread state.
    private var wasActive = false
    private let fifoCapacity: Int
    private let fifo: UnsafeMutablePointer<Float>
    private var fifoCount = 0
    private let inputSamples: UnsafeMutablePointer<Float>
    private let inputList: UnsafeMutablePointer<AudioBufferList>
    private let outputSamples: UnsafeMutablePointer<Float>
    private let outputList: UnsafeMutablePointer<AudioBufferList>

    init(sampleRate: Double, maxFrames: UInt32) {
        self.maxFrames = maxFrames
        let frames   = Int(maxFrames)
        fifoCapacity = frames * 4
        fifo = .allocate(capacity: fifoCapacity)
        fifo.initialize(repeating: 0, count: fifoCapacity)
        inputSamples = .allocate(capacity: frames)
        inputSamples.initialize(repeating: 0, count: frames)
        inputList = .allocate(capacity: 1)
        inputList.initialize(to: AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: UnsafeMutableRawPointer(inputSamples))))
        outputSamples = .allocate(capacity: frames)
        outputSamples.initialize(repeating: 0, count: frames)
        outputList = .allocate(capacity: 1)
        outputList.initialize(to: AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: UnsafeMutableRawPointer(outputSamples))))

        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
        do {
            try engine.enableManualRenderingMode(.realtime, format: format, maximumFrameCount: maxFrames)

            engine.attach(timePitch)
            engine.attach(distortion)
            engine.attach(reverb)
            engine.connect(engine.inputNode, to: timePitch,              format: format)
            engine.connect(timePitch,        to: distortion,             format: format)
            engine.connect(distortion,       to: reverb,                 format: format)
            engine.connect(reverb,           to: engine.mainMixerNode,   format: format)

            let accepted = engine.inputNode.setManualRenderingInputPCMFormat(format) { [unowned self] frameCount in
                self.pullInput(frameCount)
            }
            guard accepted else {
                print("[VoiceModifier] Effect input could not be attached")
                return
            }
            try engine.start()
            renderBlock = engine.manualRenderingBlock
        } catch {
            print("[VoiceModifier] Effect engine failed to start: \(error)")
        }
    }

    func apply(_ modifier: VoiceModifier) {
        timePitch.pitch = modifier.pitchCents

        if let preset = modifier.distortionPreset {
            distortion.loadFactoryPreset(preset)
            distortion.wetDryMix = modifier.distortionMix
        } else {
            distortion.wetDryMix = 0
        }

        if let preset = modifier.reverbPreset {
            reverb.loadFactoryPreset(preset)
            reverb.wetDryMix = modifier.reverbMix
        } else {
            reverb.wetDryMix = 0
        }

        active.store(modifier != .none, ordering: .relaxed)
    }

    /// Replace `samples` with the processed voice. Leaves them untouched
    /// when no modifier is selected or the engine couldn't start.
    func process(_ samples: UnsafeMutablePointer<Float>, frames: UInt32) {
        let isActive = active.load(ordering: .relaxed)
        defer { wasActive = isActive }
        guard isActive, let renderBlock, frames <= maxFrames else { return }
        if !wasActive { fifoCount = 0 }

        let count = Int(frames)
        if fifoCount + count > fifoCapacity { fifoCount = 0 }
        (fifo + fifoCount).update(from: samples, count: count)
        fifoCount += count

        outputList.pointee.mBuffers.mDataByteSize = frames * 4
        outputList.pointee.mBuffers.mData = UnsafeMutableRawPointer(outputSamples)
        var status: OSStatus = noErr
        guard renderBlock(frames, outputList, &status) == .success else { return }
        samples.update(from: outputSamples, count: count)
    }

    /// Called by the engine, on the audio thread, during `process`.
    private func pullInput(_ frameCount: AVAudioFrameCount) -> UnsafePointer<AudioBufferList>? {
        guard frameCount <= maxFrames else { return nil }
        let wanted    = Int(frameCount)
        let available = min(wanted, fifoCount)
        inputSamples.update(from: fifo, count: available)
        if available < wanted {
            (inputSamples + available).update(repeating: 0, count: wanted - available)
        }
        fifoCount -= available
        if fifoCount > 0 {
            memmove(fifo, fifo + available, fifoCount * MemoryLayout<Float>.size)
        }
        inputList.pointee.mBuffers.mDataByteSize = frameCount * 4
        return UnsafePointer(inputList)
    }
}
