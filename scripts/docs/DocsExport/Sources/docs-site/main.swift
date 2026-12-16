import Foundation

// docs-site: renders README.md, CHANGELOG.md and docs/**/*.md (without the internal
// specification in docs/plan and docs/research) to standalone HTML for offline reading and
// validates every relative link and #anchor, also those of the specification (run by
// scripts/render-docs.sh).
//
//   docs-site <repository root> <output directory>         render and check
//   docs-site <repository root> --check-links               check only
//
// Links to rendered Markdown files become links to their .html pages; files under docs/ (images,
// examples) are copied next to the pages; links to other repository files, including the
// specification, point at the files themselves. A rendered page must not link to a folder
// without a README.md (the HTML set cannot show folders). Every image needs alternative text
// (A11Y-G141). The tool exits with status 1 when a link or anchor is broken or an image has no
// alternative text.

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: docs-site <repository root> (<output directory> | --check-links)\n".utf8))
    exit(2)
}
let root = URL(fileURLWithPath: arguments[0]).standardizedFileURL
let output: URL? = arguments[1] == "--check-links" ? nil : URL(fileURLWithPath: arguments[1]).standardizedFileURL

do {
    let site = try DocumentationSite(root: root)
    let problems = site.validateLinks()
    if let output {
        try site.write(to: output)
        print("✓ \(site.renderedPageCount) pages rendered into \(DocumentationSite.relativePath(of: output, from: root))/")
    }
    if problems.isEmpty {
        print("✓ \(site.linkCount) links checked in \(site.pages.count) documents, no broken links, every image has alternative text")
    } else {
        for problem in problems { FileHandle.standardError.write(Data("✗ \(problem)\n".utf8)) }
        FileHandle.standardError.write(Data("✗ \(problems.count) problems (broken links or images without alternative text)\n".utf8))
        exit(1)
    }
} catch {
    FileHandle.standardError.write(Data("✗ \(error)\n".utf8))
    exit(1)
}
