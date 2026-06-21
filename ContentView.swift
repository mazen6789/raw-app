import SwiftUI
import AVFoundation

struct ContentView: View {
    @StateObject private var cameraManager = CameraManager()
    
    var body: some View {
        ZStack {
            // Dark Background
            Color.black
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                // 1. TOP HUD (Status & Formats)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("RAW CAPTURE")
                            .font(.system(.caption, design: .monospaced))
                            .fontWeight(.bold)
                            .foregroundColor(.red)
                        
                        Text(cameraManager.statusMessage)
                            .font(.subheadline)
                            .foregroundColor(.white)
                            .fontWeight(.semibold)
                    }
                    
                    Spacer()
                    
                    // Format Info Pill
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("COLOR SPACE")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(.gray)
                        
                        Text(cameraManager.activeColorSpaceName)
                            .font(.system(.footnote, design: .monospaced))
                            .fontWeight(.bold)
                            .foregroundColor(.green)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.green.opacity(0.15))
                            .cornerRadius(4)
                    }
                }
                .padding()
                .background(Color.black.opacity(0.8))
                
                // 2. LIVE VIEWPORT
                ZStack {
                    if cameraManager.isSessionRunning {
                        CameraPreviewView(session: cameraManager.session)
                            .gesture(
                                TapGesture()
                                    .onEnded {
                                        // End manual overrides on double tap to restore auto settings
                                        withAnimation {
                                            cameraManager.isManualFocus = false
                                            cameraManager.isManualExposure = false
                                            cameraManager.isManualWhiteBalance = false
                                            cameraManager.statusMessage = "Restored Auto Settings"
                                        }
                                    }
                            )
                    } else {
                        VStack(spacing: 12) {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            Text("Starting Capture Session...")
                                .font(.footnote)
                                .foregroundColor(.gray)
                        }
                    }
                    
                    // Live exposure indicators overlay
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            VStack(alignment: .trailing, spacing: 4) {
                                Text("ISO: \(Int(cameraManager.iso))")
                                Text("SHT: 1/\(Int(cameraManager.shutterSpeedFraction))s")
                                Text("WB: \(Int(cameraManager.kelvin))K")
                                Text("FOC: \(String(format: "%.2f", cameraManager.lensPosition))")
                            }
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(.white.opacity(0.8))
                            .padding(8)
                            .background(Color.black.opacity(0.5))
                            .cornerRadius(6)
                            .padding(10)
                        }
                    }
                }
                .clipped()
                .background(Color(white: 0.05))
                
                // 3. MANUAL HARDWARE CONTROLS
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 20) {
                        // Section 1: Raw / Pipeline Controls
                        VStack(alignment: .leading, spacing: 12) {
                            Text("COMPUTATIONAL PIPELINE BYPASS")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(.gray)
                                .fontWeight(.bold)
                            
                            // Apple Log
                            Toggle(isOn: $cameraManager.useAppleLog) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text("Apple Log (ProRes)")
                                            .fontWeight(.semibold)
                                        if !cameraManager.isAppleLogSupported {
                                            Text("Unsupported")
                                                .font(.caption2)
                                                .foregroundColor(.red)
                                                .padding(.horizontal, 4)
                                                .background(Color.red.opacity(0.2))
                                                .cornerRadius(2)
                                        }
                                    }
                                    Text("Bypasses default local tone-mapping pipelines.")
                                        .font(.caption)
                                        .foregroundColor(.gray)
                                }
                            }
                            .disabled(!cameraManager.isAppleLogSupported)
                            .toggleStyle(SwitchToggleStyle(tint: .green))
                            
                            // Apple Log 2 (iOS 18)
                            if cameraManager.isAppleLog2Supported {
                                Toggle(isOn: $cameraManager.useAppleLog2) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Apple Log 2 (Apple Gamut)")
                                            .fontWeight(.semibold)
                                        Text("Ultra-flat color gamut mapping.")
                                            .font(.caption)
                                            .foregroundColor(.gray)
                                    }
                                }
                                .toggleStyle(SwitchToggleStyle(tint: .green))
                            }
                            
                            Divider().background(Color.gray.opacity(0.3))
                            
                            // Video Stabilization Toggle
                            Toggle(isOn: $cameraManager.useStabilization) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("EIS Video Stabilization")
                                        .fontWeight(.semibold)
                                    Text("Disabling removes frame buffering latency & crop.")
                                        .font(.caption)
                                        .foregroundColor(.gray)
                                }
                            }
                            .toggleStyle(SwitchToggleStyle(tint: .blue))
                            
                            Divider().background(Color.gray.opacity(0.3))
                            
                            // HDR Video Toggle
                            Toggle(isOn: $cameraManager.useHDR) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("HDR Dynamic Fusion")
                                        .fontWeight(.semibold)
                                    Text("Disable to avoid artificial multi-exposure merges.")
                                        .font(.caption)
                                        .foregroundColor(.gray)
                                }
                            }
                            .toggleStyle(SwitchToggleStyle(tint: .orange))
                        }
                        .padding()
                        .background(Color(white: 0.08))
                        .cornerRadius(12)
                        
                        // Section 2: Focus
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Manual Focus", systemImage: "eye.fill")
                                    .fontWeight(.bold)
                                Spacer()
                                Toggle("", isOn: $cameraManager.isManualFocus).labelsHidden()
                            }
                            
                            if cameraManager.isManualFocus {
                                VStack(spacing: 4) {
                                    HStack {
                                        Text("Near (Macro)")
                                        Spacer()
                                        Text("Far (Infinity)")
                                    }
                                    .font(.caption2)
                                    .foregroundColor(.gray)
                                    
                                    Slider(value: $cameraManager.lensPosition, in: 0.0...1.0)
                                        .accentColor(.blue)
                                }
                                .padding(.top, 4)
                            }
                        }
                        .padding()
                        .background(Color(white: 0.08))
                        .cornerRadius(12)
                        
                        // Section 3: Exposure
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Manual Exposure", systemImage: "camera.aperture")
                                    .fontWeight(.bold)
                                Spacer()
                                Toggle("", isOn: $cameraManager.isManualExposure).labelsHidden()
                            }
                            
                            if cameraManager.isManualExposure {
                                VStack(alignment: .leading, spacing: 12) {
                                    // ISO Slider
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text("ISO")
                                                .font(.caption)
                                                .foregroundColor(.gray)
                                            Spacer()
                                            Text("\(Int(cameraManager.iso))")
                                                .font(.caption)
                                                .fontWeight(.bold)
                                        }
                                        Slider(value: $cameraManager.iso, in: cameraManager.isoRange)
                                            .accentColor(.orange)
                                    }
                                    
                                    // Shutter Speed Slider
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text("Shutter Duration")
                                                .font(.caption)
                                                .foregroundColor(.gray)
                                            Spacer()
                                            Text("1/\(Int(cameraManager.shutterSpeedFraction))s")
                                                .font(.caption)
                                                .fontWeight(.bold)
                                        }
                                        // 3 represents 1/3s, 1000 represents 1/1000s
                                        Slider(value: $cameraManager.shutterSpeedFraction, in: 3...1000)
                                            .accentColor(.orange)
                                    }
                                }
                                .padding(.top, 4)
                            }
                        }
                        .padding()
                        .background(Color(white: 0.08))
                        .cornerRadius(12)
                        
                        // Section 4: White Balance
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Manual White Balance", systemImage: "slider.horizontal.3")
                                    .fontWeight(.bold)
                                Spacer()
                                Toggle("", isOn: $cameraManager.isManualWhiteBalance).labelsHidden()
                            }
                            
                            if cameraManager.isManualWhiteBalance {
                                VStack(alignment: .leading, spacing: 12) {
                                    // Kelvin
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text("Temperature (Kelvin)")
                                                .font(.caption)
                                                .foregroundColor(.gray)
                                            Spacer()
                                            Text("\(Int(cameraManager.kelvin)) K")
                                                .font(.caption)
                                                .fontWeight(.bold)
                                        }
                                        Slider(value: $cameraManager.kelvin, in: 3000...8000)
                                            .accentColor(.yellow)
                                    }
                                    
                                    // Tint
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text("Tint")
                                                .font(.caption)
                                                .foregroundColor(.gray)
                                            Spacer()
                                            Text(String(format: "%+.0f", cameraManager.tint))
                                                .font(.caption)
                                                .fontWeight(.bold)
                                        }
                                        Slider(value: $cameraManager.tint, in: -150...150)
                                            .accentColor(.purple)
                                    }
                                }
                                .padding(.top, 4)
                            }
                        }
                        .padding()
                        .background(Color(white: 0.08))
                        .cornerRadius(12)
                    }
                    .padding()
                }
                
                // 4. ACTION BAR (Trigger Buttons)
                HStack(spacing: 40) {
                    // Capture Still RAW
                    Button(action: {
                        cameraManager.captureRawPhoto()
                    }) {
                        VStack(spacing: 4) {
                            Image(systemName: "camera.fill")
                                .font(.title2)
                                .foregroundColor(.white)
                            Text("RAW Still")
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundColor(.gray)
                        }
                        .frame(width: 80, height: 80)
                        .background(Color(white: 0.15))
                        .clipShape(Circle())
                    }
                    .disabled(cameraManager.isPhotoCapturing)
                    .opacity(cameraManager.isPhotoCapturing ? 0.5 : 1.0)
                    
                    // Record Raw Video Button
                    Button(action: {
                        if cameraManager.isRecording {
                            cameraManager.stopRecording()
                        } else {
                            cameraManager.startRecording()
                        }
                    }) {
                        ZStack {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 84, height: 84)
                            
                            if cameraManager.isRecording {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.red)
                                    .frame(width: 32, height: 32)
                            } else {
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: 72, height: 72)
                            }
                        }
                    }
                    .buttonStyle(PlainButtonStyle())
                    
                    // Reset / Double Tap Helper Info
                    VStack(spacing: 4) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.title2)
                            .foregroundColor(.white.opacity(0.6))
                        Text("Reset Auto")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(.gray)
                    }
                    .frame(width: 80, height: 80)
                    .background(Color(white: 0.15))
                    .clipShape(Circle())
                    .onTapGesture {
                        withAnimation {
                            cameraManager.isManualFocus = false
                            cameraManager.isManualExposure = false
                            cameraManager.isManualWhiteBalance = false
                            cameraManager.statusMessage = "Auto Settings Restored"
                        }
                    }
                }
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.95))
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - UIViewRepresentable Camera Preview View

struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    
    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        return view
    }
    
    func updateUIView(_ uiView: PreviewUIView, context: Context) {}
    
    class PreviewUIView: UIView {
        override class var layerClass: AnyClass {
            return AVCaptureVideoPreviewLayer.self
        }
        
        var videoPreviewLayer: AVCaptureVideoPreviewLayer {
            return layer as! AVCaptureVideoPreviewLayer
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
