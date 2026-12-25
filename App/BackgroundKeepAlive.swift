//  BackgroundKeepAlive.swift
//  iOS suspends an app soon after it leaves the screen, and a suspended app can't follow the
//  music. Two things keep this one running while lyrics are on:
//   - a silent sound, mixed under Apple Music
//   - coarse location updates, which also keep Apple Music reporting its position when locked
//  The locations are never read or stored. App Review does not accept these techniques, so this
//  is for an app that you install yourself.

import AVFoundation
import CoreLocation
import UIKit

@MainActor
final class BackgroundKeepAlive: NSObject, CLLocationManagerDelegate {
    private(set) var isWanted = false
    private var player: AVAudioPlayer?
    private let location = CLLocationManager()
    private var locationSession: CLBackgroundActivitySession?
    private var isLocating = false
    private var graceTask = UIBackgroundTaskIdentifier.invalid

    var isAudioRunning: Bool { player?.isPlaying == true }
    var isLocationRunning: Bool { isLocating }
    var isLocationDenied: Bool { [.denied, .restricted].contains(location.authorizationStatus) }

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        location.pausesLocationUpdatesAutomatically = false

        // A call or Siri stops the silent sound. "Ended" does not always arrive, so ask for extra
        // time; the engine calls keepRunning() on every tick until the sound is back.
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.beginGraceTime() }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.player = nil }
        }
    }

    func start() {
        isWanted = true
        keepRunning()
        if location.authorizationStatus == .notDetermined {
            location.requestWhenInUseAuthorization()
        } else {
            startLocation()
        }
    }

    func stop() {
        isWanted = false
        isLocating = false
        location.stopUpdatingLocation()
        // After iOS quit the app, the session of that launch goes on, with its blue marker, until this one takes it over.
        (locationSession ?? CLBackgroundActivitySession()).invalidate()
        locationSession = nil
        player?.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        endGraceTime()
    }

    /// Restarts the silent sound if something stopped it. Cheap: called on every tick.
    func keepRunning() {
        guard isWanted, player?.isPlaying != true else { return }
        do {
            // mixWithOthers: never interrupts or lowers Apple Music.
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            if player == nil {
                player = try AVAudioPlayer(data: Self.silence(seconds: 5))
                player?.numberOfLoops = -1
            }
            if player?.play() == true { endGraceTime() }
        } catch {
            // Expected during a call. The next tick tries again.
        }
    }

    private func startLocation() {
        let status = location.authorizationStatus
        guard isWanted, !isLocating, status == .authorizedWhenInUse || status == .authorizedAlways else { return }
        // "While Using" needs this session to go on in the background; iOS shows a blue marker.
        if status == .authorizedWhenInUse { locationSession = CLBackgroundActivitySession() }
        location.allowsBackgroundLocationUpdates = true
        location.showsBackgroundLocationIndicator = status == .authorizedWhenInUse
        location.startUpdatingLocation()
        // iOS lets that session begin only while the app is on screen. After a start from Control Center,
        // opening the app tries again.
        isLocating = status == .authorizedAlways || UIApplication.shared.applicationState != .background
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.startLocation() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private func beginGraceTime() {
        guard isWanted, graceTask == .invalid else { return }
        graceTask = UIApplication.shared.beginBackgroundTask(withName: "Restart lyrics") {
            Task { @MainActor [weak self] in self?.endGraceTime() }
        }
    }

    private func endGraceTime() {
        guard graceTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(graceTask)
        graceTask = .invalid
    }

    /// An 8 kHz, 16-bit mono WAV file of zeros.
    static func silence(seconds: Int) -> Data {
        let rate: UInt32 = 8_000
        let size = rate * UInt32(seconds) * 2
        var data = Data()
        func add<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8)); add(36 + size)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); add(UInt32(16))
        add(UInt16(1)); add(UInt16(1))        // PCM, mono
        add(rate); add(rate * 2)              // samples and bytes per second
        add(UInt16(2)); add(UInt16(16))       // block size, bits per sample
        data.append(contentsOf: Array("data".utf8)); add(size)
        data.append(Data(count: Int(size)))
        return data
    }
}
