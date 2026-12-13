import Foundation
import OpenInkCore
import os
import Speech

/// Turns a recording into text on the device (decision 0031). Nothing is
/// sent to a server: when on-device recognition isn't available for the
/// language, there is no transcript.
enum Dictation {
    enum Failure: Error, Equatable {
        case notAuthorized
        case unavailable
        case failed(String)
    }

    /// The recognizer's locale: the app's language (Korean or English).
    static var locale: Locale {
        let language = Bundle.main.preferredLocalizations.first ?? "ko"
        return Locale(identifier: language.hasPrefix("en") ? "en-US" : "ko-KR")
    }

    static var isAuthorized: Bool { SFSpeechRecognizer.authorizationStatus() == .authorized }

    /// Whether this device can recognize `locale` without a network.
    static func isAvailableOnDevice(_ locale: Locale = locale) -> Bool {
        guard let recognizer = SFSpeechRecognizer(locale: locale) else { return false }
        return recognizer.supportsOnDeviceRecognition
    }

    /// Asks for speech recognition permission if it hasn't been asked.
    static func requestAuthorization() async -> Bool {
        let status = SFSpeechRecognizer.authorizationStatus()
        if status != .notDetermined { return status == .authorized }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }

    /// Recognizes the audio file at `url`.
    static func transcribe(_ url: URL, locale: Locale = locale) async -> Result<Transcript, Failure> {
        guard isAuthorized else { return .failure(.notAuthorized) }
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.supportsOnDeviceRecognition else {
            return .failure(.unavailable)
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        request.taskHint = .dictation
        let identifier = locale.identifier
        // The handler may be called more than once (an error after the final
        // result); only the first call resumes.
        let resumed = OSAllocatedUnfairLock(initialState: false)
        // The recognizer and its task must live until the result arrives.
        var task: SFSpeechRecognitionTask?
        defer { withExtendedLifetime((recognizer, task)) {} }
        return await withCheckedContinuation { continuation in
            func finish(_ result: Result<Transcript, Failure>) {
                let first = resumed.withLock { done in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(returning: result) }
            }
            task = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    let words = result.bestTranscription.segments.map { (text: $0.substring, start: $0.timestamp, duration: $0.duration) }
                    finish(.success(Transcript(locale: identifier, segments: Transcript.grouping(words: words))))
                } else if let error {
                    // "No speech detected" ends with an error and no result.
                    let code = (error as NSError).code
                    finish(code == 1110 ? .success(Transcript(locale: identifier)) : .failure(.failed(error.localizedDescription)))
                }
            }
        }
    }
}
