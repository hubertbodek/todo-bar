import XCTest
@testable import TodoCore

final class LinkClassifierTests: XCTestCase {
    func label(_ url: String, title: String? = nil) -> String? { LinkClassifier.classify(url, title: title)?.label }
    func kind(_ url: String) -> LinkKind? { LinkClassifier.classify(url)?.kind }

    func testGitHub() {
        XCTAssertEqual(label("https://github.com/acme/widgets/pull/1283"), "widgets#1283")
        XCTAssertEqual(label("https://github.com/o/r/issues/12#issuecomment-1"), "r#12")
        XCTAssertEqual(label("https://github.com/o/r/commit/0123456789abcdef"), "r@0123456")
        XCTAssertEqual(label("https://github.com/o/r/actions/runs/123"), "r CI")
        XCTAssertEqual(label("https://github.com/o/r"), "o/r")
        XCTAssertEqual(kind("https://github.com/o/r"), .github)
    }

    func testLinear() {
        XCTAssertEqual(label("https://linear.app/acme/issue/eng-471/fix-primitives"), "ENG-471")
        XCTAssertEqual(kind("https://linear.app/acme/issue/eng-471"), .linear)
    }

    func testSlackFirefliesT3() {
        XCTAssertEqual(label("https://acme.slack.com/archives/C123/p1700000000123456"), "Slack thread")
        XCTAssertEqual(label("https://app.fireflies.ai/view/01ABCDEF?t=972"), "Fireflies 16:12")
        XCTAssertEqual(label("https://app.fireflies.ai/view/x?t=3725"), "Fireflies 1:02:05")
        XCTAssertEqual(kind("t3-thread://v2/env/thread"), .t3)
    }

    func testTitleWinsAndFallback() {
        XCTAssertEqual(label("https://github.com/o/r/pull/1", title: "Guardrails PR"), "Guardrails PR")
        XCTAssertEqual(label("https://www.example.com/a"), "example.com")
        XCTAssertNil(LinkClassifier.classify("not a url"))
    }

    func testExtractLinks() {
        let text = "See [PR](https://github.com/o/r/pull/1), then https://linear.app/x/issue/ENG-2. And t3-thread://v2/a/b"
        let links = LinkClassifier.extractLinks(from: text)
        XCTAssertEqual(links, [
            TodoLink(url: "https://github.com/o/r/pull/1", title: "PR"),
            TodoLink(url: "https://linear.app/x/issue/ENG-2"),
            TodoLink(url: "t3-thread://v2/a/b"),
        ])
        XCTAssertEqual(LinkClassifier.bareURLs(in: text), ["https://linear.app/x/issue/ENG-2", "t3-thread://v2/a/b"])
    }

    func testAllLinksDeduplicates() {
        let todo = Todo(id: "a", title: "Do [x](https://a.dev)", notes: "https://a.dev and https://b.dev", links: [TodoLink(url: "https://a.dev", title: "A")])
        XCTAssertEqual(todo.allLinks.map(\.url), ["https://a.dev", "https://b.dev"])
        XCTAssertEqual(todo.allLinks.first?.title, "A")
    }
}

final class MarkdownBlockTests: XCTestCase {
    func testBlocks() {
        let md = """
        ## Context
        Alex asked for a sync.
        Second line.

        - one
          - nested
        - [ ] open task
        - [x] done task
        1. first
        > quote
        ```
        let x = 1
        ```
        """
        XCTAssertEqual(MarkdownBlock.parse(md), [
            .heading(level: 2, text: "Context"),
            .paragraph("Alex asked for a sync.\nSecond line."),
            .spacer,
            .bullet(indent: 0, text: "one"),
            .bullet(indent: 1, text: "nested"),
            .task(indent: 0, done: false, text: "open task"),
            .task(indent: 0, done: true, text: "done task"),
            .numbered(indent: 0, marker: "1.", text: "first"),
            .quote("quote"),
            .code("let x = 1"),
        ])
    }

    func testNotHeadingsOrLists() {
        XCTAssertEqual(MarkdownBlock.parse("#hashtag\n2024 was fine"), [.paragraph("#hashtag\n2024 was fine")])
    }
}
