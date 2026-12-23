// swift-tools-version: 5.9
import PackageDescription

// Só para rodar `swift test` nas regras do board e dos MRs, sem simulador nem assinatura.
let package = Package(
    name: "GlancelaneCore",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "GlancelaneCore", path: "Shared", sources: [
            "Models.swift", "Activity.swift", "MergeRequests.swift", "DeckState.swift", "Demo.swift", "GitLabClient.swift", "Links.swift"
        ]),
        .testTarget(name: "GlancelaneCoreTests", dependencies: ["GlancelaneCore"])
    ]
)
