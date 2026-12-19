//
//  CallManager.swift
//  VaultX
//
//  Phase 4: Encrypted VoIP calls.
//  WebRTC handles media with mandatory DTLS-SRTP encryption.
//  Firestore is used for signaling (offer / answer / ICE candidates).
//  CallKit provides the native iOS call UI.
//
//  Signaling schema:
//    /calls/{callID}
//      callerUID, calleeUID, offerSDP, answerSDP?, status, createdAt
//    /calls/{callID}/callerCandidates/{id}   — ICE from caller
//    /calls/{callID}/calleeCandidates/{id}   — ICE from callee
//

import Foundation
import Combine
import AVFoundation
import CallKit
@preconcurrency import WebRTC
import FirebaseAuth
import FirebaseFirestore

// MARK: - Call State

enum CallState: Equatable {
    case idle
    case outgoing(user: VXUser)    // we placed the call, waiting for answer
    case incoming(callID: String, user: VXUser)  // received call
    case connecting                // WebRTC handshake in progress
    case active(user: VXUser)      // call is live
}

// MARK: - Call Record (local history)

struct VXCallRecord: Identifiable {
    let id        = UUID()
    let user:       VXUser
    let direction:  CallDirection
    let outcome:    CallOutcome
    let timestamp:  Date
    let duration:   TimeInterval?
}

enum CallDirection { case outgoing, incoming }
enum CallOutcome   { case connected, missed, declined }

// MARK: - Call Manager

@MainActor
final class CallManager: NSObject, ObservableObject {

    // MARK: Published

    @Published private(set) var callState: CallState = .idle
    @Published private(set) var callDuration: TimeInterval = 0
    @Published private(set) var isMuted   = false
    @Published private(set) var isSpeaker = false
    @Published private(set) var recentCalls: [VXCallRecord] = []

    // MARK: Private — CallKit

    private let provider:        CXProvider
    private let callController:  CXCallController
    private var activeCallUUID:  UUID?

    // MARK: Private — WebRTC

    private var peerConnection: RTCPeerConnection?
    private var localAudioTrack: RTCAudioTrack?
    private lazy var factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        let enc = RTCDefaultVideoEncoderFactory()
        let dec = RTCDefaultVideoDecoderFactory()
        // Custom audio device so the voice modifier processes the mic
        // before WebRTC encodes it.
        return RTCPeerConnectionFactory(encoderFactory: enc,
                                        decoderFactory: dec,
                                        audioDevice: VoiceModifierAudioDevice.shared)
    }()

    // MARK: Private — Firestore

    private let db = Firestore.firestore()
    private var activeCallID: String?
    private var incomingListener:   ListenerRegistration?
    private var answerListener:     ListenerRegistration?
    private var candidateListeners: [ListenerRegistration] = []

    // MARK: Private — Timer

    private var durationTimer: Timer?

    private var myUID: String? { Auth.auth().currentUser?.uid }

    // MARK: - Init

    override init() {
        let config = CXProviderConfiguration()
        config.supportsVideo             = false
        config.maximumCallsPerCallGroup  = 1
        config.supportedHandleTypes      = [.generic]
        config.iconTemplateImageData     = UIImage(systemName: "lock.shield.fill")?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
            .pngData()

        provider       = CXProvider(configuration: config)
        callController = CXCallController()
        super.init()
        provider.setDelegate(self, queue: nil)
    }

    // MARK: - Regular Phone Call (non-VaultX users)

    /// Opens the system Phone app to place a standard (unencrypted) call.
    func callPhoneNumber(_ number: String) {
        let digits = number.filter { $0.isNumber || $0 == "+" }
        guard !digits.isEmpty, let url = URL(string: "tel://\(digits)") else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - Start Listening for Incoming Calls

    func startListening() {
        guard let uid = myUID else { return }
        stopListening()

        incomingListener = db.collection("calls")
            .whereField("calleeUID", isEqualTo: uid)
            .whereField("status", isEqualTo: "ringing")
            .addSnapshotListener { [weak self] snap, _ in
                guard let self, let docs = snap?.documents, let doc = docs.first else { return }
                let data   = doc.data()
                let callID = doc.documentID
                let callerUID = data["callerUID"] as? String ?? ""

                Task { @MainActor [weak self] in
                    guard let self else { return }
                    // Only show if we're not already in a call
                    guard case .idle = self.callState else { return }

                    let caller = try? await FirebaseManager.shared.fetchUser(uid: callerUID)
                    if let caller {
                        self.callState = .incoming(callID: callID, user: caller)
                        self.reportIncomingCall(from: caller, callID: callID)
                    }
                }
            }
    }

    func stopListening() {
        incomingListener?.remove()
        incomingListener = nil
    }

    // MARK: - Place Outgoing Call

    func startCall(to user: VXUser) async throws {
        guard let myUID else { return }
        callState = .outgoing(user: user)

        let callID = UUID().uuidString
        activeCallID  = callID
        activeCallUUID = UUID()

        // Report to CallKit
        let handle = CXHandle(type: .generic, value: user.displayName)
        let startAction = CXStartCallAction(call: activeCallUUID!, handle: handle)
        startAction.isVideo = false
        try await callController.request(CXTransaction(action: startAction))

        // Build peer connection + local audio
        createPeerConnection(isCaller: true, callID: callID)

        // Create SDP offer
        let sdp = try await createOffer()

        // Write call document to Firestore
        try await db.collection("calls").document(callID).setData([
            "callerUID": myUID,
            "calleeUID": user.id ?? "",
            "offerSDP":  sdp,
            "status":    "ringing",
            "createdAt": FieldValue.serverTimestamp()
        ])

        // Listen for answer
        listenForAnswer(callID: callID)
    }

    // MARK: - Accept Incoming Call

    func acceptCall(callID: String) async throws {
        activeCallID = callID
        createPeerConnection(isCaller: false, callID: callID)

        // Read offer SDP from Firestore
        let doc = try await db.collection("calls").document(callID).getDocument()
        guard let offerSDP = doc.data()?["offerSDP"] as? String else { return }

        // Set remote offer
        let offer = RTCSessionDescription(type: .offer, sdp: offerSDP)
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            peerConnection?.setRemoteDescription(offer) { error in
                if let error { cont.resume(throwing: error) }
                else         { cont.resume() }
            }
        }

        // Create answer
        let answerSDP = try await createAnswer()

        // Write answer to Firestore
        try await db.collection("calls").document(callID).updateData([
            "answerSDP": answerSDP,
            "status":    "active"
        ])

        // Listen for caller's ICE candidates
        listenForCandidates(callID: callID, senderField: "callerCandidates")

        callState = .connecting
    }

    // MARK: - Decline

    func declineCall(callID: String) {
        Task {
            do { try await db.collection("calls").document(callID)
                .updateData(["status": "declined"]) } catch {}
        }
        callState = .idle
    }

    // MARK: - End Call

    func endCall() {
        guard let uuid = activeCallUUID else { endCallCleanup(); return }
        let action = CXEndCallAction(call: uuid)
        callController.request(CXTransaction(action: action)) { [weak self] _ in
            Task { @MainActor [weak self] in self?.endCallCleanup() }
        }
    }

    private func endCallCleanup() {
        if let callID = activeCallID {
            Task { do { try await db.collection("calls").document(callID).updateData(["status": "ended"]) } catch {} }
        }
        peerConnection?.close()
        peerConnection    = nil
        localAudioTrack   = nil
        activeCallID      = nil
        activeCallUUID    = nil
        durationTimer?.invalidate()
        durationTimer     = nil
        callDuration      = 0
        candidateListeners.forEach { $0.remove() }
        candidateListeners = []
        answerListener?.remove()
        answerListener    = nil
        callState         = .idle
        deactivateAudioSession()
    }

    // MARK: - Mute / Speaker

    func toggleMute() {
        isMuted = !isMuted
        localAudioTrack?.isEnabled = !isMuted
        if let uuid = activeCallUUID {
            let action = CXSetMutedCallAction(call: uuid, muted: isMuted)
            callController.request(CXTransaction(action: action)) { _ in }
        }
    }

    func toggleSpeaker() {
        isSpeaker = !isSpeaker
        let session = AVAudioSession.sharedInstance()
        do { try session.overrideOutputAudioPort(isSpeaker ? .speaker : .none) } catch {}
    }

    // MARK: - WebRTC Setup

    private func createPeerConnection(isCaller: Bool, callID: String) {
        let config = RTCConfiguration()
        config.iceServers = [
            RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"]),
            RTCIceServer(urlStrings: ["stun:stun1.l.google.com:19302"])
        ]
        config.sdpSemantics              = .unifiedPlan
        config.continualGatheringPolicy  = .gatherContinually

        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        peerConnection  = factory.peerConnection(with: config, constraints: constraints, delegate: self)

        // Audio track
        let audioSource  = factory.audioSource(with: constraints)
        localAudioTrack  = factory.audioTrack(with: audioSource, trackId: "audio0")
        peerConnection?.add(localAudioTrack!, streamIds: ["stream0"])

        // Listen for callee's candidates if we're the caller
        if isCaller {
            listenForCandidates(callID: callID, senderField: "calleeCandidates")
        }
    }

    private func createOffer() async throws -> String {
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: ["OfferToReceiveAudio": "true"],
            optionalConstraints: nil
        )
        // Capture peerConnection on @MainActor before entering the @Sendable closure.
        let pc = peerConnection
        return try await withCheckedThrowingContinuation { cont in
            pc?.offer(for: constraints) { sdp, error in
                guard let sdp else { cont.resume(throwing: error ?? CryptoError.encryptionFailed); return }
                pc?.setLocalDescription(sdp) { _ in
                    cont.resume(returning: sdp.sdp)
                }
            }
        }
    }

    private func createAnswer() async throws -> String {
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: ["OfferToReceiveAudio": "true"],
            optionalConstraints: nil
        )
        // Capture peerConnection on @MainActor before entering the @Sendable closure.
        let pc = peerConnection
        return try await withCheckedThrowingContinuation { cont in
            pc?.answer(for: constraints) { sdp, error in
                guard let sdp else { cont.resume(throwing: error ?? CryptoError.encryptionFailed); return }
                pc?.setLocalDescription(sdp) { _ in
                    cont.resume(returning: sdp.sdp)
                }
            }
        }
    }

    // MARK: - Signaling Listeners

    private func listenForAnswer(callID: String) {
        answerListener = db.collection("calls").document(callID)
            .addSnapshotListener { [weak self] snap, _ in
                guard let self,
                      let data = snap?.data(),
                      let answerSDP = data["answerSDP"] as? String,
                      let status    = data["status"] as? String, status == "active"
                else { return }

                let answer = RTCSessionDescription(type: .answer, sdp: answerSDP)
                self.peerConnection?.setRemoteDescription(answer) { _ in }

                // Listen for callee candidates
                self.listenForCandidates(callID: callID, senderField: "calleeCandidates")
            }
    }

    private func listenForCandidates(callID: String, senderField: String) {
        let listener = db.collection("calls").document(callID)
            .collection(senderField)
            .addSnapshotListener { [weak self] snap, _ in
                snap?.documentChanges.filter { $0.type == .added }.forEach { change in
                    let d = change.document.data()
                    guard
                        let sdp           = d["sdp"]           as? String,
                        let sdpMid        = d["sdpMid"]        as? String,
                        let sdpMLineIndex = d["sdpMLineIndex"]  as? Int32
                    else { return }
                    let candidate = RTCIceCandidate(sdp: sdp, sdpMLineIndex: sdpMLineIndex, sdpMid: sdpMid)
                    self?.peerConnection?.add(candidate) { _ in }
                }
            }
        candidateListeners.append(listener)
    }

    // MARK: - CallKit Incoming Report

    private func reportIncomingCall(from user: VXUser, callID: String) {
        let uuid   = UUID()
        activeCallUUID = uuid
        let update = CXCallUpdate()
        update.remoteHandle     = CXHandle(type: .generic, value: user.displayName)
        update.hasVideo         = false
        update.supportsHolding  = false
        provider.reportNewIncomingCall(with: uuid, update: update) { _ in }
    }

    // MARK: - Audio Session

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do { try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP]) } catch {}
        do { try session.setActive(true) } catch {}
    }

    private func deactivateAudioSession() {
        do { try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) } catch {}
    }

    // MARK: - Duration Timer

    private func startDurationTimer() {
        callDuration  = 0
        durationTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.callDuration += 1
            }
        }
    }
}

// MARK: - RTCPeerConnectionDelegate

extension CallManager: RTCPeerConnectionDelegate {

    nonisolated func peerConnection(_ pc: RTCPeerConnection, didChange state: RTCSignalingState) {}
    nonisolated func peerConnection(_ pc: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    nonisolated func peerConnection(_ pc: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    nonisolated func peerConnectionShouldNegotiate(_ pc: RTCPeerConnection) {}
    nonisolated func peerConnection(_ pc: RTCPeerConnection, didChange state: RTCIceGatheringState) {}
    nonisolated func peerConnection(_ pc: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    nonisolated func peerConnection(_ pc: RTCPeerConnection, didOpen channel: RTCDataChannel) {}

    nonisolated func peerConnection(_ pc: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        Task { @MainActor [weak self] in
            guard let self, let callID = self.activeCallID, let myUID = self.myUID else { return }
            let isCaller: Bool
            if case .outgoing = self.callState { isCaller = true }
            else { isCaller = false }

            let field = isCaller ? "callerCandidates" : "calleeCandidates"
            do {
                try await self.db.collection("calls").document(callID)
                    .collection(field).addDocument(data: [
                        "sdp":           candidate.sdp,
                        "sdpMid":        candidate.sdpMid ?? "",
                        "sdpMLineIndex": candidate.sdpMLineIndex,
                        "senderUID":     myUID
                    ])
            } catch {}
        }
    }

    nonisolated func peerConnection(_ pc: RTCPeerConnection, didChange state: RTCIceConnectionState) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            switch state {
            case .connected, .completed:
                // Determine which user we're talking to
                var remoteUser: VXUser?
                if case .outgoing(let u) = self.callState { remoteUser = u }
                if case .incoming(_, let u) = self.callState { remoteUser = u }
                if let user = remoteUser {
                    self.callState = .active(user: user)
                    self.startDurationTimer()
                    self.activateAudioSession()
                }
            case .disconnected, .failed, .closed:
                self.endCallCleanup()
            default:
                break
            }
        }
    }
}

// MARK: - CXProviderDelegate

extension CallManager: CXProviderDelegate {

    nonisolated func providerDidReset(_ provider: CXProvider) {
        Task { @MainActor [weak self] in self?.endCallCleanup() }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        Task { @MainActor [weak self] in
            guard let self else { action.fail(); return }
            if case .incoming(let callID, _) = self.callState {
                do { try await self.acceptCall(callID: callID) } catch {}
            }
            action.fulfill()
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        Task { @MainActor [weak self] in
            self?.endCallCleanup()
            action.fulfill()
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        Task { @MainActor [weak self] in
            self?.activateAudioSession()
            action.fulfill()
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        Task { @MainActor [weak self] in
            self?.localAudioTrack?.isEnabled = !action.isMuted
            action.fulfill()
        }
    }

    nonisolated func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        RTCAudioSession.sharedInstance().audioSessionDidActivate(audioSession)
        RTCAudioSession.sharedInstance().isAudioEnabled = true
        VoiceModifierAudioDevice.shared.audioSessionDidActivate()
    }

    nonisolated func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        RTCAudioSession.sharedInstance().audioSessionDidDeactivate(audioSession)
        RTCAudioSession.sharedInstance().isAudioEnabled = false
        VoiceModifierAudioDevice.shared.audioSessionDidDeactivate()
    }
}
