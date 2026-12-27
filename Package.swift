// swift-tools-version:5.9
import PackageDescription

// 不碰苹果界面的那几块，在 Linux 上直接测：swift test。装到手机上的 App 由 project.yml 生成，用的是同一份源码
let package = Package(
    name: "Word",
    targets: [
<<<<<<< HEAD
        .target(name: "Word", path: "Sources", sources: ["Form.swift", "Latin.swift", "Twin.swift", "Model.swift", "Texts.swift", "AI.swift", "Request.swift", "Zip.swift", "Things.swift", "Markup.swift", "Tidy.swift", "Reader.swift", "Shelf.swift", "Gather.swift", "Track.swift"]),
=======
        .target(name: "Word", path: "Sources", sources: ["Form.swift", "Latin.swift", "Twin.swift", "Model.swift", "Texts.swift", "AI.swift", "Request.swift", "Zip.swift", "Things.swift", "Markup.swift", "Tidy.swift", "Reader.swift", "Shelf.swift", "Gather.swift", "Han.swift"]),
>>>>>>> w16
        .testTarget(name: "WordTests", dependencies: ["Word"], path: "Tests", exclude: ["Books", "Fonts"], sources: ["CoreTests.swift", "BookTests.swift", "ThingTests.swift"])
    ]
)
