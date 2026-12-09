import Foundation
import Testing

@Suite("AppGroup profile parsing")
struct AppGroupProfileTests {

  /// A realistic sideloaded profile: CMS binary garbage around an XML plist whose
  /// Entitlements carry the team-prefixed group SideStore actually entitled.
  @Test
  func `extracts groups from a profile blob with binary garbage around the plist`() {
    let data = Self.profileData(groups: ["group.7Z93PZGV28.group.app.sayboard.shared"])
    #expect(
      AppGroup.parseProfileGroups(from: data)
        == ["group.7Z93PZGV28.group.app.sayboard.shared"]
    )
  }

  @Test
  func `extracts every group when the profile lists several`() {
    let groups = [
      "group.7Z93PZGV28.group.app.sayboard.shared",
      "group.7Z93PZGV28.com.example.other",
      "group.plain",
    ]
    #expect(AppGroup.parseProfileGroups(from: Self.profileData(groups: groups)) == groups)
  }

  @Test
  func `malformed data yields no groups`() {
    #expect(AppGroup.parseProfileGroups(from: Data()) == [])
    #expect(AppGroup.parseProfileGroups(from: Data("not a profile at all".utf8)) == [])
    #expect(
      AppGroup.parseProfileGroups(
        from: Data([0x00, 0xFF, 0x10, 0x80, 0x7F, 0x01, 0x02, 0x03])
      ) == []
    )
    // XML markers present but the plist is not a dictionary with Entitlements.
    #expect(
      AppGroup.parseProfileGroups(
        from: Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><array/></plist>".utf8)
      ) == []
    )
    // Truncated before the closing tag.
    #expect(
      AppGroup.parseProfileGroups(
        from: Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict>".utf8)
      ) == []
    )
  }

  @Test
  func `a profile without an application-groups entitlement yields no groups`() {
    let xml = """
      <?xml version="1.0" encoding="UTF-8"?>
      <plist version="1.0">
      <dict>
        <key>Entitlements</key>
        <dict>
          <key>application-identifier</key>
          <string>7Z93PZGV28.app.sayboard</string>
        </dict>
      </dict>
      </plist>
      """
    #expect(AppGroup.parseProfileGroups(from: Data(xml.utf8)) == [])
  }

  /// Builds a fake `.mobileprovision`: random-looking binary, then the XML plist,
  /// then more binary — the shape of the real CMS-wrapped file.
  private static func profileData(groups: [String]) -> Data {
    let groupEntries = groups
      .map { "      <string>\($0)</string>" }
      .joined(separator: "\n")
    let xml = """
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
      <plist version="1.0">
      <dict>
        <key>AppIDName</key>
        <string>BolaBoard</string>
        <key>Entitlements</key>
        <dict>
          <key>application-identifier</key>
          <string>7Z93PZGV28.app.sayboard</string>
          <key>application-groups</key>
          <array>
      \(groupEntries)
          </array>
          <key>com.apple.developer.team-identifier</key>
          <string>7Z93PZGV28</string>
        </dict>
        <key>Name</key>
        <string>iOS Team Provisioning Profile: app.sayboard</string>
      </dict>
      </plist>
      """
    var data = Data([0x30, 0x82, 0x1A, 0x2B, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D])
    data.append(Data(xml.utf8))
    data.append(Data([0x00, 0xA0, 0x82, 0x04, 0x99, 0x31, 0x82, 0x04, 0x95, 0x30, 0x82]))
    return data
  }
}
