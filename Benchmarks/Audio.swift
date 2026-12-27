#if os(macOS)
import Foundation
import AVFoundation

enum Audio {
    static func replay(_ file: URL, kit: (Locale, AVAudioFormat)) async throws -> (String, Double) {
        let f = try AVAudioFile(forReading: file, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard f.processingFormat.sampleRate == 16000, f.processingFormat.channelCount == 1,
              f.length > 0, f.length <= 16000 * 20,
              let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))
        else { throw BenchError("Expected mono 16 kHz WAV of up to 20 seconds.") }
        try f.read(into: b)
        guard let data = b.floatChannelData?[0], b.frameLength > 0 else { throw BenchError("Empty audio.") }
        let samples = Array(UnsafeBufferPointer(start: data, count: Int(b.frameLength)))
        let hearing = Hearing(kit.0, kit.1, hints: ["Kairo", "काइरो"]) { _ in }
        // Give the live transcriber the same 16 kHz input in real time.
        for i in stride(from: 0, to: samples.count, by: 1600) {
            let end = min(samples.count, i + 1600)
            hearing.feed(Array(samples[i..<end]))
            try await Task.sleep(nanoseconds: UInt64(end - i) * 62_500)
        }
        let start = ProcessInfo.processInfo.systemUptime
        let result = await hearing.finish()
        return (result, (ProcessInfo.processInfo.systemUptime - start) * 1000)
    }

    private static func capture(_ temp: URL) async throws {
        let r = try AVAudioRecorder(url: temp, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000.0,
            AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
        ])
        guard r.record(forDuration: 5) else { throw BenchError("Could not begin recording.") }
        print("Recording now…")
        try await Task.sleep(nanoseconds: 5_150_000_000)
        r.stop()
        let check = try AVAudioFile(forReading: temp)
        guard check.length > 0, check.processingFormat.sampleRate == 16000,
              check.processingFormat.channelCount == 1 else { throw BenchError("Invalid recording.") }
    }

    static func temporaryTake(_ kit: (Locale, AVAudioFormat)) async throws -> (String, Double)? {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw BenchError("Microphone permission is off.") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kairo-take-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o700])
        defer {
            do { try FileManager.default.removeItem(at: folder) }
            catch { print("Temporary audio cleanup failed. Remove the folder at " + folder.path) }
        }
        let file = folder.appendingPathComponent("take.wav")
        try await capture(file)
        print("Return to score locally, or type any letter and Return to discard.")
        guard let choice = readLine(), choice.isEmpty else { return nil }
        return try await replay(file, kit: kit)
    }

    static func record(_ cases: [Example], folder: URL) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        print("Quit Kairo first. Only read the displayed sample. Each take saves 5 seconds locally.")
        for row in cases {
            let file = folder.appendingPathComponent(row.id + ".wav")
            if FileManager.default.fileExists(atPath: file.path) { continue }
            print("\n\(row.id)   \(row.text)\nReturn to record, s to skip, q to quit")
            guard let answer = readLine(), answer != "q" else { return }
            guard answer.isEmpty else { continue }
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw BenchError("Microphone permission is off.") }
            let temp = folder.appendingPathComponent(UUID().uuidString + ".wav")
            defer { try? FileManager.default.removeItem(at: temp) }
            try await capture(temp)
            print("Return to keep this take, any other key and Return to discard")
            guard let keep = readLine() else { return }
            if keep.isEmpty { try FileManager.default.moveItem(at: temp, to: file) }
        }
    }
}
#endif
