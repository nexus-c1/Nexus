import Foundation
import AcknowList

enum OpenSourceAcknowledgements {
    static var acknowledgements: [Acknow] {
        registry
            .map(\.acknowledgement)
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private static let registry: [PackageLicense] = [
        PackageLicense(
            title: "AcknowList",
            repositoryURL: "https://github.com/vtourraine/AcknowList",
            fallbackLicenseText: OpenSourceAcknowledgementLicenseTexts.mit(
                copyright: "Copyright (c) 2015-2025 Vincent Tourraine (https://www.vtourraine.net)"
            )
        ),
        PackageLicense(
            title: "cmark-gfm",
            repositoryURL: "https://github.com/swiftlang/swift-cmark.git",
            fallbackLicenseText: OpenSourceAcknowledgementLicenseTexts.cmarkGFM
        ),
        PackageLicense(
            title: "SwiftOpenAI",
            repositoryURL: "https://github.com/SwiftBeta/SwiftOpenAI.git",
            fallbackLicenseText: OpenSourceAcknowledgementLicenseTexts.mit(
                copyright: "Copyright 2023 SwiftBeta"
            )
        ),
        PackageLicense(
            title: "SwiftTerm",
            repositoryURL: "https://github.com/migueldeicaza/SwiftTerm",
            fallbackLicenseText: OpenSourceAcknowledgementLicenseTexts.mit(
                copyright: """
                Copyright (c) 2019-2022 Miguel de Icaza (https://github.com/migueldeicaza)
                Copyright (c) 2017-2019, The xterm.js authors (https://github.com/xtermjs/xterm.js)
                Copyright (c) 2014-2016, SourceLair Private Company (https://www.sourcelair.com)
                Copyright (c) 2012-2013, Christopher Jeffrey (https://github.com/chjj/)
                """
            )
        ),
        PackageLicense(
            title: "swift-argument-parser",
            repositoryURL: "https://github.com/apple/swift-argument-parser",
            fallbackLicenseText: OpenSourceAcknowledgementLicenseTexts.apacheRuntimeException
        ),
        PackageLicense(
            title: "swift-concurrency-extras",
            repositoryURL: "https://github.com/pointfreeco/swift-concurrency-extras",
            fallbackLicenseText: OpenSourceAcknowledgementLicenseTexts.mit(
                copyright: "Copyright (c) 2023 Point-Free"
            )
        ),
        PackageLicense(
            title: "swift-llama-cpp",
            repositoryURL: "https://github.com/pgorzelany/swift-llama-cpp",
            fallbackLicenseText: OpenSourceAcknowledgementLicenseTexts.mit(
                copyright: "Copyright (c) 2025 Piotr Gorzelany"
            )
        ),
        PackageLicense(
            title: "swift-markdown",
            repositoryURL: "https://github.com/swiftlang/swift-markdown.git",
            fallbackLicenseText: OpenSourceAcknowledgementLicenseTexts.apacheRuntimeException
        ),
        PackageLicense(
            title: "swiftui-math",
            repositoryURL: "https://github.com/gonzalezreal/swiftui-math",
            fallbackLicenseText: OpenSourceAcknowledgementLicenseTexts.mit(
                copyright: """
                Copyright (c) 2026 Guille Gonzalez
                Copyright (c) 2023 Computer Inspirations (SwiftMath)
                Copyright (c) 2013 MathChat (iosMath)
                """
            )
        ),
        PackageLicense(
            title: "textual",
            repositoryURL: "https://github.com/gonzalezreal/textual",
            fallbackLicenseText: OpenSourceAcknowledgementLicenseTexts.mit(
                copyright: "Copyright (c) 2024 Guille Gonzalez"
            )
        ),
        PackageLicense(
            title: "iSH",
            repositoryURL: "https://github.com/ish-app/ish",
            fallbackLicenseText: OpenSourceAcknowledgementLicenseTexts.ish
        ),
    ]
}

private struct PackageLicense {
    let title: String
    let repositoryURL: String
    let fallbackLicenseText: String

    var repository: URL? {
        URL(string: repositoryURL)
    }

    var acknowledgement: Acknow {
        Acknow(
            title: title,
            text: fallbackLicenseText,
            repository: repository
        )
    }
}
