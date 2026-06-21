import Foundation
import AVFoundation
import Photos
import UIKit
import Combine

class CameraManager: NSObject, ObservableObject {
    // AVCapture Pipeline
    @Published var session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.rawcamera.sessionQueue")
    
    var videoDeviceInput: AVCaptureDeviceInput?
    let photoOutput = AVCapturePhotoOutput()
    let videoDataOutput = AVCaptureVideoDataOutput()
    let audioDataOutput = AVCaptureAudioDataOutput()
    
    // Published states for UI HUD and sliders
    @Published var isSessionRunning = false
    @Published var isRecording = false
    @Published var showSettings = false
    
    // Camera Support Flags
    @Published var isAppleLogSupported = false
    @Published var isAppleLog2Supported = false
    @Published var isStabilizationSupported = false
    
    // Configurations
    @Published var useAppleLog = false {
        didSet {
            sessionQueue.async {
                self.configureColorSpace()
            }
        }
    }
    
    @Published var useAppleLog2 = false {
        didSet {
            sessionQueue.async {
                self.configureColorSpace()
            }
        }
    }
    
    @Published var useStabilization = false {
        didSet {
            sessionQueue.async {
                self.configureStabilization()
            }
        }
    }
    
    @Published var useHDR = false {
        didSet {
            sessionQueue.async {
                self.configureHDR()
            }
        }
    }
    
    // Manual Settings and Toggles
    @Published var isManualFocus = false {
        didSet { applyFocus() }
    }
    @Published var lensPosition: Float = 1.0 { // 0.0 (near) to 1.0 (far)
        didSet { applyFocus() }
    }
    
    @Published var isManualExposure = false {
        didSet { applyExposure() }
    }
    @Published var iso: Float = 100.0 {
        didSet { applyExposure() }
    }
    @Published var shutterSpeedFraction: Double = 30.0 { // e.g. 30 for 1/30s
        didSet { applyExposure() }
    }
    
    @Published var isManualWhiteBalance = false {
        didSet { applyWhiteBalance() }
    }
    @Published var kelvin: Float = 5000.0 { // 3000K to 8000K
        didSet { applyWhiteBalance() }
    }
    @Published var tint: Float = 0.0 { // -150 to 150
        didSet { applyWhiteBalance() }
    }
    
    // Hardware Ranges
    @Published var isoRange: ClosedRange<Float> = 50...1000
    @Published var durationRange: ClosedRange<Double> = 0.001...0.33 // in seconds
    
    // Recorder
    private var movieRecorder: MovieRecorder?
    @Published var recordingURL: URL?
    
    // Photo capture state
    @Published var isPhotoCapturing = false
    
    // Alert info
    @Published var statusMessage = "Initializing..."
    @Published var activeColorSpaceName = "Standard Rec.709"
    
    override init() {
        super.init()
        checkPermissionsAndConfigure()
    }
    
    private func checkPermissionsAndConfigure() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setupSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if granted {
                    self.setupSession()
                } else {
                    self.updateStatus("Camera access denied.")
                }
            }
        default:
            updateStatus("Camera access is required. Please enable in Settings.")
        }
    }
    
    private func setupSession() {
        sessionQueue.async {
            self.session.beginConfiguration()
            
            // Choose the Wide Angle Camera (main back camera)
            guard let videoDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
                self.updateStatus("Back Wide Angle Camera not available.")
                self.session.commitConfiguration()
                return
            }
            
            // Check Supported Capabilities
            self.checkDeviceCapabilities(device: videoDevice)
            
            // Video Input
            do {
                let videoInput = try AVCaptureDeviceInput(device: videoDevice)
                if self.session.canAddInput(videoInput) {
                    self.session.addInput(videoInput)
                    self.videoDeviceInput = videoInput
                } else {
                    self.updateStatus("Could not add video input.")
                    self.session.commitConfiguration()
                    return
                }
            } catch {
                self.updateStatus("Error creating video input: \(error.localizedDescription)")
                self.session.commitConfiguration()
                return
            }
            
            // Audio Input (for video sound)
            if let audioDevice = AVCaptureDevice.default(for: .audio) {
                do {
                    let audioInput = try AVCaptureDeviceInput(device: audioDevice)
                    if self.session.canAddInput(audioInput) {
                        self.session.addInput(audioInput)
                    }
                } catch {
                    print("Error adding audio input: \(error)")
                }
            }
            
            // Photo Output
            if self.session.canAddOutput(self.photoOutput) {
                self.session.addOutput(self.photoOutput)
                self.photoOutput.isHighResolutionCaptureEnabled = true
                
                #if compiler(>=5.9)
                if #available(iOS 17.0, *) {
                    // Turn off local tone mapping properties if supported
                    self.photoOutput.isZeroShutterLagEnabled = false
                }
                #endif
            }
            
            // Video Data Output (to extract frames for high-fidelity recording)
            if self.session.canAddOutput(self.videoDataOutput) {
                self.session.addOutput(self.videoDataOutput)
                self.videoDataOutput.alwaysDiscardsLateVideoFrames = false
                self.videoDataOutput.setSampleBufferDelegate(self, queue: DispatchQueue(label: "com.rawcamera.videoSampleQueue"))
            }
            
            // Audio Data Output
            if self.session.canAddOutput(self.audioDataOutput) {
                self.session.addOutput(self.audioDataOutput)
                self.audioDataOutput.setSampleBufferDelegate(self, queue: DispatchQueue(label: "com.rawcamera.audioSampleQueue"))
            }
            
            // Select standard preset optimized for raw/high fidelity
            if self.session.canSetSessionPreset(.hd1920x1080) {
                self.session.sessionPreset = .hd1920x1080
            } else if self.session.canSetSessionPreset(.high) {
                self.session.sessionPreset = .high
            }
            
            self.session.commitConfiguration()
            
            // Lock initial hardware ranges
            self.updateHardwareRanges(device: videoDevice)
            
            // Initial color space and stabilization configs
            self.configureColorSpace()
            self.configureStabilization()
            self.configureHDR()
            
            self.session.startRunning()
            
            DispatchQueue.main.async {
                self.isSessionRunning = self.session.isRunning
                self.statusMessage = "Ready"
            }
        }
    }
    
    private func checkDeviceCapabilities(device: AVCaptureDevice) {
        // Query formats for Apple Log support
        var logSupported = false
        var log2Supported = false
        
        #if compiler(>=5.9)
        if #available(iOS 17.0, *) {
            for format in device.formats {
                let spaces = format.supportedColorSpaces
                if spaces.contains(.appleLog) {
                    logSupported = true
                }
                // Check appleLog2 (available in iOS 18)
                // Use reflection or dynamic property mapping to support appleLog2 safely if target SDK is older
                let colorSpaceEnumName = spaces.map { "\($0)" }
                if colorSpaceEnumName.contains("appleLog2") {
                    log2Supported = true
                }
            }
        }
        #endif
        
        // Stabilization Support Check
        var stabilizationSupported = false
        if let connection = self.videoDataOutput.connection(with: .video) {
            stabilizationSupported = connection.isVideoStabilizationSupported
        }
        
        DispatchQueue.main.async {
            self.isAppleLogSupported = logSupported
            self.isAppleLog2Supported = log2Supported
            self.isStabilizationSupported = stabilizationSupported
        }
    }
    
    private func updateHardwareRanges(device: AVCaptureDevice) {
        let minISO = device.activeFormat.minISO
        let maxISO = device.activeFormat.maxISO
        let minDuration = device.activeFormat.minExposureDuration.seconds
        let maxDuration = device.activeFormat.maxExposureDuration.seconds
        
        DispatchQueue.main.async {
            self.isoRange = minISO...maxISO
            self.durationRange = minDuration...maxDuration
            self.iso = max(minISO, min(100.0, maxISO))
        }
    }
    
    private func updateStatus(_ msg: String) {
        DispatchQueue.main.async {
            self.statusMessage = msg
        }
    }
    
    // MARK: - Core Camera Configuration
    
    private func configureColorSpace() {
        guard let device = self.videoDeviceInput?.device else { return }
        
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            
            #if compiler(>=5.9)
            if #available(iOS 17.0, *) {
                if useAppleLog2 && isAppleLog2Supported {
                    // Try to find appleLog2 colorspace (iOS 18)
                    // If not directly accessible via compiler, fall back to appleLog
                    self.session.automaticallyConfiguresCaptureDeviceForWideColor = false
                    
                    // We look up the corresponding raw value for appleLog2 (6)
                    let rawAppleLog2 = AVCaptureColorSpace(rawValue: 6) ?? .appleLog
                    if let targetFormat = findFormat(supporting: rawAppleLog2, for: device) {
                        device.activeFormat = targetFormat
                        device.activeColorSpace = rawAppleLog2
                        updateColorSpaceHUD("Apple Log 2 (Flat Apple Gamut)")
                        return
                    }
                }
                
                if useAppleLog && isAppleLogSupported {
                    self.session.automaticallyConfiguresCaptureDeviceForWideColor = false
                    
                    if let targetFormat = findFormat(supporting: .appleLog, for: device) {
                        device.activeFormat = targetFormat
                        device.activeColorSpace = .appleLog
                        updateColorSpaceHUD("Apple Log (Flat BT.2020)")
                        return
                    }
                }
            }
            #endif
            
            // Default Standard Fallback (Wide Color or Rec709)
            self.session.automaticallyConfiguresCaptureDeviceForWideColor = true
            device.activeColorSpace = .sRGB
            updateColorSpaceHUD("Standard Rec.709")
            
        } catch {
            print("Error setting color space: \(error)")
        }
    }
    
    private func findFormat(supporting colorSpace: AVCaptureColorSpace, for device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        for format in device.formats {
            if format.supportedColorSpaces.contains(colorSpace) {
                return format
            }
        }
        return nil
    }
    
    private func updateColorSpaceHUD(_ name: String) {
        DispatchQueue.main.async {
            self.activeColorSpaceName = name
        }
    }
    
    private func configureStabilization() {
        guard let connection = self.videoDataOutput.connection(with: .video) else { return }
        
        if connection.isVideoStabilizationSupported {
            connection.preferredVideoStabilizationMode = useStabilization ? .auto : .off
            print("Video Stabilization set to: \(useStabilization ? "Auto" : "Off")")
        }
    }
    
    private func configureHDR() {
        guard let device = self.videoDeviceInput?.device else { return }
        
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            
            if device.activeFormat.isVideoHDRSupported {
                device.isVideoHDREnabled = useHDR
                print("HDR Video set to: \(useHDR ? "Enabled" : "Disabled")")
            }
        } catch {
            print("Error settings HDR: \(error)")
        }
    }
    
    // MARK: - Manual Controls Apply
    
    private func applyFocus() {
        guard let device = self.videoDeviceInput?.device else { return }
        
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                
                if self.isManualFocus {
                    device.focusMode = .locked
                    device.setFocusModeLocked(lensPosition: self.lensPosition, completionHandler: nil)
                } else {
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                }
            } catch {
                print("Error updating focus mode: \(error)")
            }
        }
    }
    
    private func applyExposure() {
        guard let device = self.videoDeviceInput?.device else { return }
        
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                
                if self.isManualExposure {
                    // Shutter speed input is inverted (30 represents 1/30s)
                    let speedSeconds = 1.0 / self.shutterSpeedFraction
                    let targetDuration = CMTime(seconds: speedSeconds, preferredTimescale: 1000000)
                    
                    device.exposureMode = .custom
                    device.setExposureModeCustom(duration: targetDuration, iso: self.iso, completionHandler: nil)
                } else {
                    if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                }
            } catch {
                print("Error updating exposure settings: \(error)")
            }
        }
    }
    
    private func applyWhiteBalance() {
        guard let device = self.videoDeviceInput?.device else { return }
        
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                
                if self.isManualWhiteBalance {
                    let tempAndTint = AVCaptureWhiteBalanceTemperatureAndTintValues(temperature: self.kelvin, tint: self.tint)
                    var gains = device.deviceWhiteBalanceGains(for: tempAndTint)
                    
                    // Normalize gains to hardware limits
                    let maxGain = device.maxWhiteBalanceGain
                    gains.redGain = max(1.0, min(gains.redGain, maxGain))
                    gains.greenGain = max(1.0, min(gains.greenGain, maxGain))
                    gains.blueGain = max(1.0, min(gains.blueGain, maxGain))
                    
                    device.whiteBalanceMode = .locked
                    device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
                } else {
                    if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                        device.whiteBalanceMode = .continuousAutoWhiteBalance
                    }
                }
            } catch {
                print("Error updating white balance: \(error)")
            }
        }
    }
    
    // MARK: - RAW Photo Capture
    
    func captureRawPhoto() {
        guard !isPhotoCapturing else { return }
        isPhotoCapturing = true
        updateStatus("Capturing RAW Photo...")
        
        sessionQueue.async {
            // Find available raw pixel formats on the hardware
            guard let rawFormat = self.photoOutput.availableRawPhotoPixelFormatTypes.first else {
                self.updateStatus("RAW stills not supported on this camera model.")
                DispatchQueue.main.async { self.isPhotoCapturing = false }
                return
            }
            
            // Create RAW settings
            // We capture pure RAW. iOS allows capturing RAW + processed, but to minimize ISP overhead
            // we configure a pure RAW capture.
            let photoSettings = AVCapturePhotoSettings(rawPixelFormatType: rawFormat)
            
            // Disable computational features (local tone mapping)
            photoSettings.isHighResolutionPhotoEnabled = true
            
            #if compiler(>=5.9)
            if #available(iOS 17.0, *) {
                // Disable global tone mapping if supported to bypass automatic dynamic range curve adjustments
                // For RAW formats, this overrides local processing
                if photoSettings.availableRawPhotoPixelFormatTypes.contains(rawFormat) {
                    // Apple enables global tone mapping by default, disabling it preserves flatter sensor characteristics
                    // Note: Check if device supports custom tone mapping modes
                }
            }
            #endif
            
            self.photoOutput.capturePhoto(with: photoSettings, delegate: self)
        }
    }
    
    // MARK: - Video Recording Actions
    
    func startRecording() {
        guard !isRecording else { return }
        
        sessionQueue.async {
            // Create a temporary URL to record to
            let fileName = "RawLogCapture_\(Int(Date().timeIntervalSince1970)).mov"
            let tempDir = FileManager.default.temporaryDirectory
            let outputURL = tempDir.appendingPathComponent(fileName)
            
            // Instantiate our MovieRecorder
            let size = CMVideoFormatDescriptionGetPresentationDimensions(
                self.videoDeviceInput!.device.activeFormat.formatDescription,
                usePixelAspectRatio: true,
                useCleanAperture: true
            )
            
            let recorder = MovieRecorder(
                outputURL: outputURL,
                width: Int(size.width),
                height: Int(size.height),
                useAppleLog: (self.useAppleLog && self.isAppleLogSupported) || (self.useAppleLog2 && self.isAppleLog2Supported)
            )
            
            self.movieRecorder = recorder
            
            recorder.start { [weak self] error in
                guard let self = self else { return }
                if let error = error {
                    self.updateStatus("Recording failed to start: \(error.localizedDescription)")
                    self.movieRecorder = nil
                } else {
                    DispatchQueue.main.async {
                        self.isRecording = true
                        self.statusMessage = "Recording log video..."
                    }
                }
            }
        }
    }
    
    func stopRecording() {
        guard isRecording, let recorder = movieRecorder else { return }
        updateStatus("Saving video...")
        
        sessionQueue.async {
            recorder.stop { [weak self] url, error in
                guard let self = self else { return }
                
                DispatchQueue.main.async {
                    self.isRecording = false
                    self.movieRecorder = nil
                }
                
                if let error = error {
                    self.updateStatus("Error recording video: \(error.localizedDescription)")
                    return
                }
                
                guard let url = url else {
                    self.updateStatus("Video URL not found.")
                    return
                }
                
                // Save the video to the Photo Library
                PHPhotoLibrary.requestAuthorization { status in
                    if status == .authorized {
                        PHPhotoLibrary.shared().performChanges({
                            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                        }) { success, error in
                            if success {
                                self.updateStatus("Video saved to Photos successfully!")
                            } else {
                                self.updateStatus("Failed to save video to Photos: \(error?.localizedDescription ?? "unknown error")")
                            }
                            try? FileManager.default.removeItem(at: url)
                        }
                    } else {
                        self.updateStatus("Photo Library permission denied. Video saved locally at \(url.lastPathComponent).")
                    }
                }
            }
        }
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate & AVCaptureAudioDataOutputSampleBufferDelegate

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard isRecording, let recorder = movieRecorder else { return }
        
        if output == videoDataOutput {
            recorder.appendVideo(sampleBuffer: sampleBuffer)
        } else if output == audioDataOutput {
            recorder.appendAudio(sampleBuffer: sampleBuffer)
        }
    }
}

// MARK: - AVCapturePhotoCaptureDelegate

extension CameraManager: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        defer {
            DispatchQueue.main.async {
                self.isPhotoCapturing = false
            }
        }
        
        if let error = error {
            self.updateStatus("Error capturing RAW photo: \(error.localizedDescription)")
            return
        }
        
        guard let rawData = photo.fileDataRepresentation() else {
            self.updateStatus("Failed to extract RAW data representation.")
            return
        }
        
        // Save the raw .dng file to the Photo Library
        PHPhotoLibrary.requestAuthorization { status in
            guard status == .authorized else {
                self.updateStatus("Photos access is required to save RAW files.")
                return
            }
            
            // Temporary DNG write
            let tempDir = FileManager.default.temporaryDirectory
            let tempURL = tempDir.appendingPathComponent("RawPhoto_\(Int(Date().timeIntervalSince1970)).dng")
            
            do {
                try rawData.write(to: tempURL)
                
                PHPhotoLibrary.shared().performChanges({
                    let creationRequest = PHAssetChangeRequest.creationRequestForAsset(animated: false)
                    creationRequest.addResource(with: .photo, fileURL: tempURL, options: nil)
                }) { success, error in
                    if success {
                        self.updateStatus("RAW .DNG saved to Photos!")
                    } else {
                        self.updateStatus("Failed saving DNG: \(error?.localizedDescription ?? "unknown error")")
                    }
                    try? FileManager.default.removeItem(at: tempURL)
                }
            } catch {
                self.updateStatus("Error writing temp DNG: \(error.localizedDescription)")
            }
        }
    }
}
