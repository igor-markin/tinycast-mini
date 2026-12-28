import Foundation
import Testing

@testable import Tinycast

struct LinkDestinationTests {
    @Test(arguments: [
        ("https://apple.com/a?b=c", "https://apple.com/a?b=c"), (" http://apple.com\n", "http://apple.com"),
        ("apple.com", "https://apple.com"), ("example.com:8080/path", "https://example.com:8080/path"),
        ("https://example.com/a b", "https://example.com/a%20b")
    ])
    func aWebAddressOpensInTheBrowser(_ link: String, _ url: String) throws {
        #expect(Self.detect(link) == .web(try #require(URL(string: url))))
    }

    @Test(arguments: ["smb://server/share", "afp://server", "nfs://server/x", "ftp://host", "sftp://host"])
    func aShareIsMounted(_ link: String) throws {
        #expect(Self.detect(link) == .network(try #require(URL(string: link))))
    }

    @Test(arguments: ["mailto:hi@example.com", "vscode://file/a", "com.example.app://callback"])
    func anyOtherSchemeGoesToItsApp(_ link: String) throws {
        #expect(Self.detect(link) == .deeplink(try #require(URL(string: link))))
    }

    @Test(arguments: [
        ("/Applications", "/Applications"), ("~", "/Users/me"), ("~/Documents", "/Users/me/Documents"),
        ("file:///tmp/a%20b", "/tmp/a b")
    ])
    func aLocalPathIsExpanded(_ link: String, _ path: String) {
        #expect(Self.detect(link) == .path(path))
    }

    @Test(arguments: ["", "  ", "prose", "two words.com", "1.2.3", "3.14", "C:", "~someone", "a..com"])
    func anythingElseIsNoLink(_ text: String) {
        #expect(Self.detect(text) == nil)
    }

    @Test func aDraggedClipCarriesWhatItIs() throws {
        let url = try #require(URL(string: "https://apple.com"))
        #expect(ClipboardItem(text: "https://apple.com", sourceBundleID: nil).dragPayload == .link(url, "https://apple.com"))
        let callback = "com.example.app://callback"
        #expect(
            ClipboardItem(text: callback, sourceBundleID: nil).dragPayload
                == .link(try #require(URL(string: callback)), callback))
        #expect(ClipboardItem(text: "just prose", sourceBundleID: nil).dragPayload == .text("just prose"))
        #expect(
            ClipboardItem(filePath: "/scratch/a.pdf", sourceBundleID: nil).dragPayload
                == .file(URL(fileURLWithPath: "/scratch/a.pdf")))
    }

    private static func detect(_ link: String) -> LinkDestination? {
        LinkDestination.detect(link, homeDirectory: "/Users/me/")
    }
}
