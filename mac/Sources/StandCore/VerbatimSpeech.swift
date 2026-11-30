import Foundation

/// Speaks a piece of text exactly as written, in a named voice, as a stream of audio
/// (`syntheticsVerbatim`): mono 16-bit little-endian PCM at 24 kHz, as the voice model's own.
/// `onAudio` gets each chunk as it comes; `onEnd` comes once, with nil when the stream
/// finished and with what went wrong when it did not. Neither comes after `cancel()`.
public protocol VerbatimSpeaker: AnyObject {
    func speak(_ text: String, voice: String, apiKey: String,
               onAudio: @escaping (Data) -> Void, onEnd: @escaping (String?) -> Void) -> VerbatimStream
}

public protocol VerbatimStream: AnyObject {
    func cancel()
}

/// What an employee's answer is spoken as: its own words, with only the symbols of Markdown
/// taken out, so that nobody hears "asterisk". Nothing is shortened, reordered or reworded.
public enum Verbatim {
    public static func spoken(_ answer: String) -> String {
        answer // stub

    }
}

/// Gemini's text-to-speech model, streamed (docs: ai.google.dev speech-generation, "Streaming
/// speech generation" and "Audio output formats", read 2026-11-30). It takes the voice names the
/// live model takes. The text is sent as a transcript: no style, no tags added.
public final class GeminiSpeech: VerbatimSpeaker {
    public static let model = "gemini-3.8-flash-tts"
    static let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!

    public init() {}

    /// The request's body. Kept apart from the call so `--probe synthetics` can check its bytes.
    public static func request(text: String, voice: String) -> [String: Any] {
        [:] // stub
    }

    /// One line of the streamed reply. `data:` lines carry an event; an audio delta is speech,
    /// an error is the end. Anything else (start, stop, other deltas) is nothing to act on.
    public enum Piece: Equatable { case audio(Data), failed(String), nothing }
    public static func piece(_ line: String) -> Piece {
        .nothing // stub
    }

    public func speak(_ text: String, voice: String, apiKey: String,
                      onAudio: @escaping (Data) -> Void, onEnd: @escaping (String?) -> Void) -> VerbatimStream {
        let stream = Stream() // stub: says nothing
        return stream
    }

    final class Stream: VerbatimStream {
        var task: Task<Void, Never>?
        func cancel() { task?.cancel() }
    }
}
