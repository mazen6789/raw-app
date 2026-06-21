import Foundation
import AVFoundation

class MovieRecorder {
    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    
    private let outputURL: URL
    private let width: Int
    private let height: Int
    private let useAppleLog: Bool
    
    private var isWriting = false
    private let writeQueue = DispatchQueue(label: "com.rawcamera.writerQueue")
    private var firstSampleTime: CMTime?
    
    init(outputURL: URL, width: Int, height: Int, useAppleLog: Bool) {
        self.outputURL = outputURL
        self.width = width
        self.height = height
        self.useAppleLog = useAppleLog
    }
    
    func start(completion: @escaping (Error?) -> Void) {
        writeQueue.async {
            do {
                // Clear any existing file at output path
                if FileManager.default.fileExists(atPath: self.outputURL.path) {
                    try FileManager.default.removeItem(at: self.outputURL)
                }
                
                let writer = try AVAssetWriter(outputURL: self.outputURL, fileType: .mov)
                
                // Video settings configuration
                var videoSettings: [String: Any] = [
                    AVVideoWidthKey: self.width,
                    AVVideoHeightKey: self.height
                ]
                
                if self.useAppleLog {
                    // ProRes 422 HQ is the industry standard for bypassing tone mapping and standard ISP compression
                    videoSettings[AVVideoCodecKey] = AVVideoCodecType.proRes422HQ
                } else {
                    // Fallback to high bitrate HEVC (H.265)
                    videoSettings[AVVideoCodecKey] = AVVideoCodecType.hevc
                    videoSettings[AVVideoCompressionPropertiesKey] = [
                        AVVideoAverageBitRateKey: 25_000_000, // 25 Mbps
                        AVVideoProfileLevelKey: AVVideoProfileLevelHEVCMainAutoLevel
                    ]
                }
                
                // Create Video Input
                let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
                videoInput.expectsMediaDataInRealTime = true
                
                // Attempt to add video input
                if writer.canAdd(videoInput) {
                    writer.add(videoInput)
                    self.videoInput = videoInput
                } else {
                    print("Failed to add target video input settings (possibly ProRes not supported on this model). Retrying with HEVC...")
                    
                    // Fallback configuration if ProRes is unsupported
                    let fallbackSettings: [String: Any] = [
                        AVVideoCodecKey: AVVideoCodecType.hevc,
                        AVVideoWidthKey: self.width,
                        AVVideoHeightKey: self.height,
                        AVVideoCompressionPropertiesKey: [
                            AVVideoAverageBitRateKey: 25_000_000
                        ]
                    ]
                    let fallbackInput = AVAssetWriterInput(mediaType: .video, outputSettings: fallbackSettings)
                    fallbackInput.expectsMediaDataInRealTime = true
                    
                    if writer.canAdd(fallbackInput) {
                        writer.add(fallbackInput)
                        self.videoInput = fallbackInput
                    } else {
                        throw NSError(domain: "MovieRecorder", code: -1, userInfo: [NSLocalizedDescriptionKey: "Could not add video input to asset writer."])
                    }
                }
                
                // Configure Audio Settings (AAC stereo)
                let audioSettings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVNumberOfChannelsKey: 2,
                    AVSampleRateKey: 44100.0,
                    AVEncoderBitRateKey: 128000
                ]
                
                let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                audioInput.expectsMediaDataInRealTime = true
                
                if writer.canAdd(audioInput) {
                    writer.add(audioInput)
                    self.audioInput = audioInput
                }
                
                // Begin recording session
                if writer.startWriting() {
                    self.assetWriter = writer
                    self.isWriting = true
                    completion(nil)
                } else {
                    completion(writer.error ?? NSError(domain: "MovieRecorder", code: -2, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed to start writing."]))
                }
                
            } catch {
                completion(error)
            }
        }
    }
    
    func appendVideo(sampleBuffer: CMSampleBuffer) {
        guard isWriting, let writer = assetWriter, let videoInput = videoInput else { return }
        
        writeQueue.async {
            if !CMSampleBufferDataIsReady(sampleBuffer) { return }
            
            let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            
            if self.firstSampleTime == nil {
                self.firstSampleTime = presentationTime
                writer.startSession(atSourceTime: presentationTime)
            }
            
            if videoInput.isReadyForMoreMediaData {
                let success = videoInput.append(sampleBuffer)
                if !success {
                    print("Error appending video frame: \(String(describing: writer.error))")
                }
            }
        }
    }
    
    func appendAudio(sampleBuffer: CMSampleBuffer) {
        guard isWriting, let writer = assetWriter, let audioInput = audioInput, firstSampleTime != nil else { return }
        
        writeQueue.async {
            if !CMSampleBufferDataIsReady(sampleBuffer) { return }
            
            if audioInput.isReadyForMoreMediaData {
                let success = audioInput.append(sampleBuffer)
                if !success {
                    print("Error appending audio sample: \(String(describing: writer.error))")
                }
            }
        }
    }
    
    func stop(completion: @escaping (URL?, Error?) -> Void) {
        writeQueue.async {
            self.isWriting = false
            
            guard let writer = self.assetWriter else {
                completion(nil, NSError(domain: "MovieRecorder", code: -3, userInfo: [NSLocalizedDescriptionKey: "MovieRecorder is not currently writing."]))
                return
            }
            
            self.videoInput?.markAsFinished()
            self.audioInput?.markAsFinished()
            
            writer.finishWriting {
                if writer.status == .completed {
                    completion(self.outputURL, nil)
                } else {
                    completion(nil, writer.error ?? NSError(domain: "MovieRecorder", code: -4, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed to finish writing."]))
                }
                
                self.assetWriter = nil
                self.videoInput = nil
                self.audioInput = nil
                self.firstSampleTime = nil
            }
        }
    }
}
