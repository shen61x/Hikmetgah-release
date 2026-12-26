import Foundation
import AVFoundation
import whisper

@main struct HikmetgahAudioWorker {
    struct Failure: LocalizedError {
        let detail: String
        var errorDescription: String? { detail }
    }
    static func report(_ value: String, _ folder: URL) {
        try? value.write(to:folder.appendingPathComponent("progress"), atomically:true, encoding:.utf8)
    }
    static func timestamp(_ ticks: Int64) -> String {
        let ms = max(0,ticks) * 10
        return String(format:"%02lld:%02lld:%02lld,%03lld", ms/3_600_000, (ms/60_000)%60, (ms/1_000)%60, ms%1_000)
    }
    static func samples(_ url: URL) async throws -> [Float] {
        let asset = AVURLAsset(url:url)
        guard let track = try await asset.loadTracks(withMediaType:.audio).first else {
            throw Failure(detail:"No audio track")
        }
        let reader = try AVAssetReader(asset:asset)
        let settings: [String:Any] = [
            AVFormatIDKey:kAudioFormatLinearPCM,
            AVSampleRateKey:16000, AVNumberOfChannelsKey:1,
            AVLinearPCMBitDepthKey:32, AVLinearPCMIsFloatKey:true,
            AVLinearPCMIsBigEndianKey:false, AVLinearPCMIsNonInterleaved:false
        ]
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:settings)
        guard reader.canAdd(output) else { throw Failure(detail:"Unsupported audio format") }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? Failure(detail:"Cannot decode audio") }
        var result: [Float] = []
        let maximum = 16000 * 7200
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let bytes = CMBlockBufferGetDataLength(block)
            guard bytes > 0 else { continue }
            guard bytes % MemoryLayout<Float>.size == 0 else { throw Failure(detail:"Invalid PCM") }
            let count = bytes / MemoryLayout<Float>.size
            guard count <= maximum - result.count else {
                reader.cancelReading(); throw Failure(detail:"Audio exceeds the 2-hour limit")
            }
            var chunk = [Float](repeating:0,count:count)
            let status = chunk.withUnsafeMutableBytes { raw in
                CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:bytes,destination:raw.baseAddress!)
            }
            guard status == noErr else { throw Failure(detail:"Cannot read PCM") }
            result.append(contentsOf:chunk)
        }
        guard reader.status == .completed else { throw reader.error ?? Failure(detail:"Audio decoding failed") }
        guard !result.isEmpty else { throw Failure(detail:"Empty audio track") }
        return result
    }
    static func main() async {
        let args = CommandLine.arguments
        guard args.count == 5 else { exit(64) }
        let input = URL(fileURLWithPath:args[1])
        let model = args[2], language = args[3]
        let folder = URL(fileURLWithPath:args[4],isDirectory:true)
        do {
            report("decode",folder)
            let pcm = try await samples(input)
            report("load",folder)
            var cp = whisper_context_default_params()
            cp.use_gpu = true
            guard let ctx = model.withCString({ whisper_init_from_file_with_params($0,cp) }) else {
                throw Failure(detail:"Whisper model could not be loaded")
            }
            defer { whisper_free(ctx) }
            let progressPath = strdup(folder.appendingPathComponent("progress").path)!
            defer { free(progressPath) }
            var p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
            p.n_threads = Int32(min(6, ProcessInfo.processInfo.activeProcessorCount))
            p.translate = false
            p.print_progress = false
            p.print_realtime = false
            p.print_timestamps = false
            p.print_special = false
            p.progress_callback_user_data = UnsafeMutableRawPointer(progressPath)
            p.progress_callback = { _,_,progress,opaque in
                guard let opaque else { return }
                let path = String(cString:opaque.assumingMemoryBound(to:CChar.self))
                try? String(progress).write(toFile:path,atomically:true,encoding:.utf8)
            }
            report("0",folder)
            let status = language.withCString { lang in
                p.language = lang
                return pcm.withUnsafeBufferPointer { ptr in
                    whisper_full(ctx,p,ptr.baseAddress,Int32(ptr.count))
                }
            }
            guard status == 0 else { throw Failure(detail:"Whisper returned error \(status)") }
            var lines: [String] = [], srt: [String] = []
            for i in 0..<whisper_full_n_segments(ctx) {
                guard let ptr = whisper_full_get_segment_text(ctx,i) else { continue }
                let text = String(cString:ptr).trimmingCharacters(in:.whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                lines.append(text)
                let t0 = timestamp(whisper_full_get_segment_t0(ctx,i)), t1 = timestamp(whisper_full_get_segment_t1(ctx,i))
                srt.append("\(srt.count + 1)\n\(t0) --> \(t1)\n\(text)")
            }
            try lines.joined(separator:"\n").write(to:folder.appendingPathComponent("transcript.txt"),atomically:true,encoding:.utf8)
            try (srt.joined(separator:"\n\n") + "\n").write(to:folder.appendingPathComponent("transcript.srt"),atomically:true,encoding:.utf8)
            report("100",folder)
        } catch {
            try? error.localizedDescription.write(to:folder.appendingPathComponent("error.txt"),atomically:true,encoding:.utf8)
            exit(1)
        }
    }
}

