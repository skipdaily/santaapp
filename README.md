# Avatar Voice Chat

A production-ready native iOS app for real-time voice conversation with an AI, featuring an animated on-screen avatar that speaks back to you.

**Architecture**: SwiftUI + WebRTC + OpenAI Realtime API  
**Avatar**: Locally rendered 2D animated face (no SaaS subscription)  
**Cost model**: Pay-per-use via OpenAI API only

---

## Features

- **Real-time voice-to-voice** conversation via WebRTC
- **Animated avatar** with idle, listening, thinking, and speaking states
- **Mouth animation** driven by speech playback energy
- **Push-to-talk** and **continuous conversation** (VAD) modes
- **Live transcript** of user and AI utterances
- **Swappable avatar system** – modular protocol for future photoreal backends
- **Secure credential handling** – Keychain storage + ephemeral token pattern
- **Reconnection** with exponential back-off on connection loss

---

## Project Structure

```
AvatarVoiceChat/
├── AvatarVoiceChat/
│   ├── App/                          # App entry point, ContentView
│   ├── Features/
│   │   ├── Home/                     # Main conversation screen
│   │   └── Settings/                 # API key, model, voice, avatar config
│   ├── Services/
│   │   ├── Audio/                    # AudioSession, AmplitudeAnalyzer
│   │   └── Realtime/                 # WebRTCClient, OpenAIRealtimeService
│   ├── Avatar/                       # AvatarView, LocalCartoonAvatarView
│   ├── Models/                       # ConversationMessage, SessionConfig
│   ├── Config/                       # APIKeyManager, AppSettings
│   ├── Utilities/                    # AppLogger, HapticsManager
│   └── Info.plist
├── AvatarVoiceChatTests/
├── BackendSpec/                      # Ephemeral token backend contract
├── project.yml                       # XcodeGen project definition
└── README.md
```

---

## Prerequisites

| Tool       | Version      |
| ---------- | ------------ |
| Xcode      | 14.2+        |
| iOS Target | 16.0+        |
| Swift      | 5.7+         |
| macOS      | Ventura 13.0+|

You also need:
- An **OpenAI API key** with access to the Realtime API
- (Optional) **XcodeGen** for generating the `.xcodeproj` from `project.yml`

---

## Setup Instructions

### Option A: Using XcodeGen (recommended)

1. Install XcodeGen if you don't have it:
   ```bash
   brew install xcodegen
   ```

2. Generate the Xcode project:
   ```bash
   cd AvatarVoiceChat
   xcodegen generate
   ```

3. Open `AvatarVoiceChat.xcodeproj` in Xcode.

4. Xcode will automatically resolve the **WebRTC** Swift Package dependency.
   If the package URL in `project.yml` doesn't resolve, you may need to update it:
   - In Xcode: File → Add Package Dependencies
   - Search for a pre-compiled WebRTC package for iOS (e.g., `nickmossdev/WebRTC`, `nicolo-ribaudo/webrtc-build`)
   - The import name must be `import WebRTC`

5. Set your **Development Team** in the target's Signing & Capabilities.

6. Build and run on a **physical iPhone** (WebRTC audio requires real hardware).

### Option B: Manual Xcode Project

1. Open Xcode → File → New → Project → iOS App (SwiftUI, Swift).
2. Name it `AvatarVoiceChat`, set deployment target to **iOS 17.0**.
3. Delete the auto-generated `ContentView.swift`.
4. Drag the `AvatarVoiceChat/` source folder into the project navigator.
5. Add the WebRTC Swift Package:
   - File → Add Package Dependencies
   - URL: A pre-compiled WebRTC package for iOS
   - Add `WebRTC` to your app target.
6. Set `Info.plist` path in Build Settings → `INFOPLIST_FILE`.
7. Build and run.

### WebRTC Package Note

Google does not publish an official Swift Package for WebRTC. Several community
maintainers provide pre-compiled binary xcframeworks as SPM packages. If the URL
in `project.yml` is outdated, search GitHub for **"WebRTC iOS Swift Package"**
and pick a maintained fork. The important thing is that `import WebRTC` resolves
and provides `RTCPeerConnection`, `RTCPeerConnectionFactory`, etc.

---

## Configuration

### Development Mode (Quick Start)

1. Launch the app → tap the **gear icon** → Settings.
2. Under **Authentication**, ensure **Development** mode is selected.
3. Paste your OpenAI API key into the field and tap **Save Key**.
   - The key is stored in the iOS Keychain (not in source code).
4. Go back to the home screen and tap **Start**.

### Production Mode

1. Deploy a backend that implements `POST /session` (see `BackendSpec/`).
2. In Settings, switch to **Production** mode and enter your backend URL.
3. The app will request an ephemeral token from your server on each session start.

---

## Architecture Overview

```
┌──────────────┐
│   HomeView   │  SwiftUI
│ + AvatarView │
└──────┬───────┘
       │ observes
┌──────┴───────┐
│HomeViewModel │  @MainActor, Combine
└──────┬───────┘
       │ delegates
┌──────┴──────────────┐
│OpenAIRealtimeService│  Orchestration layer
└──────┬──────────────┘
       │ uses
┌──────┴───────┐     ┌──────────────────┐
│ WebRTCClient │────▶│ OpenAI Realtime   │
│              │◀────│ (WebRTC + DC)     │
└──────────────┘     └──────────────────┘
       │
┌──────┴──────────────┐
│  AmplitudeAnalyzer  │  Audio level → mouth animation
└─────────────────────┘
```

**Data flow:**
1. Mic audio → WebRTC `localAudioTrack` → OpenAI Realtime
2. OpenAI → WebRTC `remoteAudioTrack` → speakers
3. Events (transcripts, state) → `oai-events` data channel → service → UI
4. Audio stats polling (~30fps) → AmplitudeAnalyzer → avatar mouth

---

## Avatar System

### Current (v1): Local Cartoon Avatar

A 2D face drawn in SwiftUI with:
- Gradient face with blush
- Blinking eyes on random intervals
- Audio-driven mouth animation
- Breathing idle motion and speaking head bob
- State-colored glow ring (green=listening, orange=thinking, blue=speaking)

### Future: Pluggable Renderers

The avatar view is designed to be swapped out:

```swift
// In AvatarView.swift
switch style {
case .cartoon:  LocalCartoonAvatarView(...)
case .minimal:  MinimalWaveformAvatarView(...)
// TODO: Future renderers:
// case .local3D:    Local3DAvatarView(...)
// case .photoreal:  RemotePhotorealAvatarView(...)
}
```

To add a photoreal avatar (e.g., MuseTalk):
1. Create a new `View` that takes `phase` + `mouthOpenness` inputs.
2. Stream audio amplitude to a lip-sync server.
3. Display the returned video frames.
4. Add a new case to `AppSettings.AvatarStyle`.
5. Add the case to the `switch` in `AvatarView`.

---

## Cost Optimization

| Component       | Cost Model                              |
| --------------- | --------------------------------------- |
| Voice AI        | OpenAI Realtime – per-minute usage      |
| Avatar          | Free – rendered locally on device       |
| Audio transport | Free – WebRTC peer-to-peer              |
| Backend (prod)  | Minimal – only proxies key creation     |

No monthly SaaS subscriptions required.

---

## Key Files Reference

| File | Purpose |
|------|---------|
| `Services/Realtime/WebRTCClient.swift` | WebRTC peer connection + SDP exchange |
| `Services/Realtime/OpenAIRealtimeService.swift` | Session lifecycle + event handling |
| `Services/Audio/AmplitudeAnalyzer.swift` | Audio level smoothing for avatar |
| `Avatar/LocalCartoonAvatarView.swift` | 2D animated avatar face |
| `Avatar/AvatarRenderer.swift` | Protocol for pluggable renderers |
| `Config/APIKeyManager.swift` | Keychain storage + ephemeral tokens |
| `Config/AppSettings.swift` | Persistent user preferences |

---

## Default System Prompt

```
You are a warm, responsive, concise voice assistant inside an iPhone app.
Speak naturally, be helpful, keep responses fairly short for voice conversation,
and allow interruption gracefully.
```

Customize in Settings → System Prompt.

---

## Testing

Unit tests cover:
- Model serialization (`ConversationMessage`, `SessionConfig`)
- Event parsing (`RealtimeServerEvent`)
- Amplitude analyzer smoothing behavior
- Token expiry logic

Run tests in Xcode: `⌘ + U` or Product → Test.

For UI testing without a live API, use `MockRealtimeService` which cycles through
conversation phases on a timer.

---

## TODO / Future Work

- [ ] Add viseme-driven mouth shapes for more accurate lip sync
- [ ] SceneKit/RealityKit 3D avatar renderer
- [ ] Remote photoreal avatar via MuseTalk or similar
- [ ] Persistent conversation history (Core Data / CloudKit)
- [ ] Function calling / tool use through the Realtime API
- [ ] iPad and landscape support
- [ ] Widget for quick voice access
- [ ] Accessibility: VoiceOver labels and dynamic type

---

## License

Private / proprietary. Update as needed for your distribution model.
