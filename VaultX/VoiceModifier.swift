//
//  VoiceModifier.swift
//  VaultX
//
//  Real-time voice modification for identity protection on calls.
//  Uses AVAudioEngine with AVAudioUnitTimePitch, AVAudioUnitReverb,
//  and AVAudioUnitDistortion to alter the caller's voice.
//
//  Note: Effects run via AVAudioEngine's audio processing chain.
//  The engine operates alongside WebRTC's audio session in
//  .playAndRecord / .voiceChat mode.
//

import AVFoundation
import Combine

// MARK: - Voice Modifier Presets

enum VoiceModifier: String, CaseIterable, Identifiable {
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

    var rate: Float {
        switch self {
        case .anonymous: return 0.94
        default:         return 1.0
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

@MainActor
final class VoiceModifierEngine: ObservableObject {

    static let shared = VoiceModifierEngine()

    @Published private(set) var currentModifier: VoiceModifier = .none
    @Published private(set) var isRunning = false

    private var audioEngine   = AVAudioEngine()
    private var timePitch     = AVAudioUnitTimePitch()
    private var reverb        = AVAudioUnitReverb()
    private var distortion    = AVAudioUnitDistortion()

    private init() {}

    // MARK: - Public API

    /// Store the chosen modifier without touching the audio hardware.
    /// Call this from Settings so the sheet never freezes.
    /// The engine will use this value when a call actually begins.
    func select(_ modifier: VoiceModifier) {
        currentModifier = modifier
        if modifier == .none && isRunning { stop() }
    }

    /// Apply a modifier — starts/updates the audio engine immediately.
    /// Call this from CallManager when a call is already active.
    func apply(_ modifier: VoiceModifier) {
        currentModifier = modifier
        if modifier == .none {
            stop()
        } else if isRunning {
            updateParameters(for: modifier)
        } else {
            start(for: modifier)
        }
    }

    /// Start the engine with the given preset.
    /// Audio session setup runs on a background thread so the main thread
    /// (and therefore the UI) never blocks.
    func start(for modifier: VoiceModifier) {
        stop()
        currentModifier = modifier
        guard modifier != .none else { return }

        Task.detached(priority: .userInitiated) {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.playAndRecord,
                                        mode: .voiceChat,
                                        options: [.defaultToSpeaker])
                try session.setActive(true)
            } catch {
                print("[VoiceModifier] AVAudioSession setup failed: \(error)")
                return
            }

            await MainActor.run {
                self.buildGraph()
                self.updateParameters(for: modifier)
                self.audioEngine.prepare()
                do {
                    try self.audioEngine.start()
                    self.isRunning = true
                } catch {
                    print("[VoiceModifier] Engine failed to start: \(error)")
                }
            }
        }
    }

    /// Stop and tear down the engine.
    func stop() {
        guard isRunning else { return }
        audioEngine.stop()
        audioEngine.reset()
        // Rebuild fresh nodes for next start
        audioEngine   = AVAudioEngine()
        timePitch     = AVAudioUnitTimePitch()
        reverb        = AVAudioUnitReverb()
        distortion    = AVAudioUnitDistortion()
        isRunning     = false
    }

    // MARK: - Private helpers

    private func buildGraph() {
        let input  = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)

        audioEngine.attach(timePitch)
        audioEngine.attach(distortion)
        audioEngine.attach(reverb)

        // Chain: mic input → pitch → distortion → reverb → main mixer
        audioEngine.connect(input,      to: timePitch,              format: format)
        audioEngine.connect(timePitch,  to: distortion,             format: format)
        audioEngine.connect(distortion, to: reverb,                 format: format)
        audioEngine.connect(reverb,     to: audioEngine.mainMixerNode, format: format)

        // Zero the mixer output so the processed mic audio isn't played
        // back through the speaker (WebRTC handles speaker output).
        audioEngine.mainMixerNode.outputVolume = 0
    }

    private func updateParameters(for modifier: VoiceModifier) {
        // Pitch / rate
        timePitch.pitch = modifier.pitchCents
        timePitch.rate  = modifier.rate

        // Distortion
        if let preset = modifier.distortionPreset {
            distortion.loadFactoryPreset(preset)
            distortion.wetDryMix = modifier.distortionMix
        } else {
            distortion.wetDryMix = 0
        }

        // Reverb
        if let preset = modifier.reverbPreset {
            reverb.loadFactoryPreset(preset)
            reverb.wetDryMix = modifier.reverbMix
        } else {
            reverb.wetDryMix = 0
        }
    }
}
