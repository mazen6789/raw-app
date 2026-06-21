# Raw Video & Image Capture Camera App (iOS SwiftUI)

This project contains the complete Swift code for an iPhone app that configures the device's camera to bypass standard computational photography processing (like local tone mapping, digital video stabilization, and HDR multi-frame fusion) to record flat-profile Apple Log videos and capture RAW stills.

Since you are running on **Windows**, we have set up a **Cloud-based compilation workflow (GitHub Actions)** so you can build the iOS app and install it on your iPhone without ever needing a Mac.

---

## 🚀 Option 1: Build & Sideload on Windows (No Mac Needed!)

This method uses a free GitHub Actions workflow to compile the app in the cloud, and a Windows utility to install it on your iPhone.

### 1. Build the App on GitHub
1. Create a free account on [GitHub](https://github.com) (if you don't have one).
2. Create a new repository (it can be **Private** or **Public**).
3. Initialize git in your local project folder and push the files to GitHub:
   ```bash
   git init
   git add .
   git commit -m "Initial commit"
   git branch -M main
   git remote add origin <your-github-repo-url>
   git push -u origin main
   ```
4. Once pushed, open your repository page on GitHub in your web browser and click on the **Actions** tab.
5. You will see a workflow run named **Build iOS IPA** in progress. Once it completes (takes ~2 minutes), click on the run.
6. Scroll down to the **Artifacts** section and download the **`RawCameraApp-Unsigned-IPA`** zip file. Extract it to get `RawCameraApp.ipa`.

### 2. Sideload the IPA onto Your iPhone from Windows
To install the unsigned `.ipa` on your iPhone, you can use a free sideloading tool on Windows like **Sideloadly** (recommended) or **AltStore**:

1. Download and install **Sideloadly** on your Windows PC ([sideloadly.io](https://sideloadly.io)).
2. Ensure you have the standard Apple **iTunes** installed on Windows (use the direct installer from Apple, not the Microsoft Store version, to ensure USB drivers load correctly).
3. Connect your iPhone to your PC via USB.
4. Open Sideloadly:
   * It should detect your connected iPhone.
   * Enter your Apple ID (used to sign the app for personal use).
   * Drag and drop the downloaded `RawCameraApp.ipa` into the **IPA** box.
   * Click **Start**.
5. Sideloadly will prompt you for your Apple ID password (sent securely to Apple to register the app signing certificate) and then install the app onto your phone.
6. **Trust the Developer Profile on iPhone:**
   * On your iPhone, open **Settings > General > VPN & Device Management**.
   * Under *Developer App*, tap your Apple ID email.
   * Tap **Trust [Your Email]** and confirm.
7. Open the **RAW Capture** app on your iPhone and start recording!

---

## 💻 Option 2: Build Locally on macOS (If you have a Mac)

If you acquire access to a Mac, you can build and deploy the app locally using Xcode:

### 1. Generate the Project
1. Copy this folder to your Mac.
2. Install XcodeGen using Homebrew:
   ```bash
   brew install xcodegen
   ```
3. Generate the Xcode project:
   ```bash
   xcodegen generate
   ```
   *This will dynamically generate a complete `RawCameraApp.xcodeproj` project folder.*

### 2. Open and Run in Xcode
1. Double-click the generated `RawCameraApp.xcodeproj` to open it in Xcode.
2. Select your connected iPhone from the build targets at the top.
3. In the project settings under **Signing & Capabilities**, select your developer team.
4. Click **Run** (or press `Cmd + R`) to compile and launch the app.
