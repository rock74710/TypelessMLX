// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TypelessCoreAI",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .target(name: "TypelessCoreAITextSupport", path: "TypelessMLX/TextSupport"),
        .executableTarget(name: "TypelessCoreAIGainAndTextTests", dependencies: ["TypelessCoreAIAudioTapSupport", "TypelessCoreAITextSupport"], path: "TypelessMLX/Tests/GainAndText"),
        .executableTarget(name: "TypelessCoreAITranslationTests", dependencies: ["TypelessCoreAITextSupport"], path: "TypelessMLX/Tests/Translation"),
        .target(name: "TypelessCoreAIWorkflowSupport", path: "TypelessMLX/WorkflowSupport"),
        .executableTarget(name: "TypelessCoreAIWorkflowTests", dependencies: ["TypelessCoreAIWorkflowSupport"], path: "TypelessMLX/Tests/Workflow"),
        .target(
            name: "TypelessCoreAIHotkeySupport",
            path: "TypelessMLX/HotkeySupport"
        ),
        .target(
            name: "TypelessCoreAIAudioTapSupport",
            path: "TypelessMLX/AudioSupport",
            linkerSettings: [
                .linkedFramework("AVFoundation")
            ]
        ),
        .target(
            name: "TypelessCoreAIAudioInputSupport",
            path: "TypelessMLX/AudioInputSupport"
        ),
        .executableTarget(
            name: "TypelessCoreAI",
            dependencies: [
                "TypelessCoreAIHotkeySupport",
                "TypelessCoreAIAudioTapSupport",
                "TypelessCoreAIAudioInputSupport",
                "TypelessCoreAISpeechBackendPolicy",
                "TypelessCoreAIWorkflowSupport",
                "TypelessCoreAITextSupport"
            ],
            path: "TypelessMLX/Sources",
            linkerSettings: [
                .linkedFramework("Cocoa"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
                .unsafeFlags([
                    "-Xlinker", "-weak_framework", "-Xlinker", "FoundationModels",
                    "-Xlinker", "-weak_framework", "-Xlinker", "Translation"
                ])
            ]
        ),
        .executableTarget(
            name: "TypelessCoreAIAudioTapFormatTests",
            dependencies: ["TypelessCoreAIAudioTapSupport"],
            path: "TypelessMLX/Tests/AudioTapFormat"
        ),
        .executableTarget(
            name: "TypelessCoreAIAudioInputAvailabilityTests",
            dependencies: ["TypelessCoreAIAudioInputSupport"],
            path: "TypelessMLX/Tests/AudioInputAvailability"
        ),
        .executableTarget(
            name: "TypelessCoreAIHotkeySupportTests",
            dependencies: ["TypelessCoreAIHotkeySupport"],
            path: "TypelessMLX/Tests/HotkeySupport"
        ),
        .target(
            name: "TypelessCoreAISpeechBackendPolicy",
            path: "TypelessMLX/SpeechBackendPolicy"
        ),
        .executableTarget(
            name: "TypelessCoreAISpeechBackendPolicyTests",
            dependencies: ["TypelessCoreAISpeechBackendPolicy"],
            path: "TypelessMLX/Tests/SpeechBackendPolicy"
        )
    ]
)
