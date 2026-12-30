import AppKit
import CoreGraphics
import AVFoundation
import ServiceManagement

extension Kairo {
    var shouldWelcome: Bool {
        #if PROBE
        return false
        #else
        return store.settings.welcomePending
        #endif
    }

    func pushSettings() { ui(["t": "settings", "settings": payload()]) }
    func payload() -> [String: Any] {
        let s = store.settings
        let book = personal.snapshot
        let memoryPanel: [String: Any] = [
            "revision": book.revision, "unavailable": personal.unavailable,
            "entries": book.entries.map { ["label": $0.label, "value": $0.value] },
            "apps": PreferredApp.catalog.map { ["role": $0.role, "name": $0.name] }
        ]
        let workspaces: [[String: Any]] = desks.book.entries.map { item in
            ["name": item.name, "apps": item.apps.count, "items": item.count]
        }
        return ["workspaces": workspaces, "deskUnavailable": desks.unavailable, "welcomePending": shouldWelcome, "personal": memoryPanel,
                "micDenied": AVCaptureDevice.authorizationStatus(for: .audio) == .denied,
                "showWindowOnLaunch": s.showWindowOnLaunch,
                "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                "build": Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
                "routines": s.routines.map { ["name": $0.name, "steps": $0.lines.joined(separator: "\n")] },
                "name": s.name, "sound": s.sound, "voiceOn": s.voiceOn, "deep": s.deep, "speed": s.speed, "wake": s.wake, "follow": s.follow, "followSeconds": s.followSeconds, "widget": s.widget, "hands": Hands.allowed, "screen": CGPreflightScreenCaptureAccess(), "mic": Ears.authorized, "login": SMAppService.mainApp.status == .enabled, "voice": s.voice,
                "voices": Voice.all.map { ["id": $0.id, "name": $0.name, "note": $0.note] }, "memory": store.memory.map { ["id": $0.id, "text": $0.text] }, "allowed": s.allowed.sorted { $0.value < $1.value }.map { ["id": $0.key, "title": $0.value] },
                "replyLanguage": s.replyLanguage.rawValue, "briefReplies": s.briefReplies,
                "canSwitch": s.canSwitch, "automatic": s.automatic,
                "brain": "\(s.service.label), \(s.service.source)",
                "about": s.automatic ? "Automatic AI uses separate conversations for Ollama and Groq. Weather data by Open-Meteo.com." : "Answers come from \(s.service.label), \(s.service.source). Listening and speaking happen on this Mac. Weather data by Open-Meteo.com."]
    }
}
