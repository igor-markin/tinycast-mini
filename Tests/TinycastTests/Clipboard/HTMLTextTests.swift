import Testing

@testable import Tinycast

struct HTMLTextTests {
    @Test(arguments: [
        ("plain", "plain"),
        ("<meta charset='utf-8'><span>one</span> <b>two</b>", "one two"),
        ("<p>a</p>\n  <p>b\n c</p>", "a\nb c\n"),
        ("one<br>two<br/>three", "one\ntwo\nthree"),
        ("<table><tr><td>a</td><td>b</td></tr><tr><td>c</td></tr></table>", "a\tb\nc\n"),
        ("<pre>if x {\n    y\n}</pre>", "if x {\n    y\n}\n"),
        ("a<!-- <p>hidden</p> -->b", "ab"),
        ("<head><title>t</title></head><body>shown</body>", "shown"),
        ("<SCRIPT>if (a < b) {}</SCRIPT>after", "after"),
        ("<a title=\"1 > 0\">link</a>", "link"),
        ("&lt;b&gt; &#1064;&#x5D0; &euro;", "<b> \u{428}\u{5D0} €"),
        ("AT&T &unknown; a < b", "AT&T &unknown; a < b"),
        ("<img src=\"https://example.com/pixel.png\">", "")
    ])
    func markupReadsAsItsText(_ html: String, _ text: String) {
        #expect(HTMLText.text(from: html) == text)
    }

    @Test(arguments: ["<style>", "<", "&", "<a href=\"", "<!--"])
    func brokenMarkupEnds(_ piece: String) {
        #expect(HTMLText.text(from: "shown" + String(repeating: piece, count: 20_000)).hasPrefix("shown"))
    }
}
