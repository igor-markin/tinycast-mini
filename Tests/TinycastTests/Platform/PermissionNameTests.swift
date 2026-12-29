import Foundation
import Testing

@testable import Tinycast

struct PermissionNameTests {
    @Test(arguments: [
        (26, 0, "Accessibility"), (26, 5, "Accessibility"),
        (27, 0, "Device Control and Data Access"), (27, 2, "Device Control and Data Access"),
        (27, 3, "System & App Protection Override"), (28, 0, "System & App Protection Override")
    ])
    func theAccessibilityGrantIsNamedAsThisMacOSNamesIt(major: Int, minor: Int, name: String) {
        let version = OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)
        #expect(Permissions.accessibilityGrantName(on: version).key == name)
    }
}
