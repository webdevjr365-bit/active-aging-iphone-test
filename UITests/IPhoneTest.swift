import XCTest

// Opens Active Aging in Safari on an iPhone, puts it on the Home Screen the
// way a person does, opens it from there and looks round the demo. Each step
// keeps a picture and a list of what was on the screen.
final class IPhoneTest: XCTestCase {
  let site = "https://active-aging-app.pages.dev/"
  let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
  let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
  let web = XCUIApplication(bundleIdentifier: "com.apple.webapp")
  let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OUT"] ?? "/tmp/iphone-test")
  let began = Date()
  var count = 0

  override func setUp() {
    super.setUp()
    continueAfterFailure = true
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  func say(_ words: String) {
    let line = String(format: "%6.1f s  %@\n", Date().timeIntervalSince(began), words)
    print(line)
    let file = folder.appendingPathComponent("steps.txt")
    if let old = try? String(contentsOf: file, encoding: .utf8) {
      try? (old + line).write(to: file, atomically: true, encoding: .utf8)
    } else {
      try? line.write(to: file, atomically: true, encoding: .utf8)
    }
  }

  // a picture of the whole screen, and what [app] shows in words
  func keep(_ name: String, _ app: XCUIApplication) {
    count += 1
    let base = String(format: "%02d-%@", count, name)
    let shot = XCUIScreen.main.screenshot()
    try? shot.pngRepresentation.write(to: folder.appendingPathComponent(base + ".png"))
    try? app.debugDescription.write(
      to: folder.appendingPathComponent(base + ".txt"), atomically: true, encoding: .utf8)
    say("picture \(base)")
  }

  // The first thing on the screen with one of these names, in this order. A
  // name that ends in * is only the beginning of the words.
  func find(_ names: [String], in app: XCUIApplication, wait: TimeInterval) -> XCUIElement? {
    let end = Date().addingTimeInterval(wait)
    repeat {
      for name in names {
        let match: NSPredicate
        if name.hasSuffix("*") {
          match = NSPredicate(format: "label BEGINSWITH[c] %@", String(name.dropLast()))
        } else {
          match = NSPredicate(format: "label ==[c] %@ OR identifier ==[c] %@", name, name)
        }
        let all = app.descendants(matching: .any).matching(match)
        let many = min(all.count, 6)
        for i in 0..<many {
          let one = all.element(boundBy: i)
          if one.exists && one.isHittable { return one }
        }
      }
      Thread.sleep(forTimeInterval: 0.4)
    } while Date() < end
    return nil
  }

  @discardableResult
  func tap(_ names: [String], in app: XCUIApplication, wait: TimeInterval = 10) -> Bool {
    guard let one = find(names, in: app, wait: wait) else {
      say("NOT FOUND: \(names.joined(separator: " or "))")
      return false
    }
    say("tap \(one.label.isEmpty ? one.identifier : one.label)")
    one.tap()
    return true
  }

  func rest(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

  func testInstallAndUse() {
    // 1. the site in Safari
    safari.launch()
    rest(3)
    keep("safari", safari)
    tap(["Continue", "Not Now"], in: safari, wait: 2)
    if let url = URL(string: site) { safari.open(url) }
    say("asked for the site")
    rest(1)
    keep("opening", safari)
    let ready = find(["Try demo", "Enable accessibility"], in: safari, wait: 90)
    say(ready == nil ? "NOT FOUND: the welcome page" : "the welcome page is up")
    rest(2)
    keep("welcome", safari)
    tap(["Enable accessibility"], in: safari, wait: 2)
    rest(2)
    keep("welcome-words", safari)

    // 2. our own steps
    tap(["Install the app", "iPhone"], in: safari)
    rest(3)
    keep("install-page", safari)

    // 3. Add to Home Screen
    if find(["Share", "ShareButton"], in: safari, wait: 2) == nil {
      tap(["PageMenu", "Page Menu", "MoreButton", "More", "PageFormatMenuButton"], in: safari)
      rest(1.5)
      keep("page-menu", safari)
    }
    tap(["Share", "ShareButton", "Share*"], in: safari)
    rest(3)
    keep("share", safari)
    if find(["Add to Home Screen"], in: safari, wait: 3) == nil {
      tap(["View More", "More"], in: safari, wait: 2)
      rest(1.5)
      if find(["Add to Home Screen"], in: safari, wait: 2) == nil {
        safari.swipeUp()
        rest(1.5)
      }
      keep("share-more", safari)
    }
    tap(["Add to Home Screen"], in: safari)
    rest(4)
    keep("add", safari)
    let added = tap(["Add"], in: safari, wait: 15)
    rest(3)
    keep("added", home)
    XCTAssertTrue(added, "Add to Home Screen didn't finish")

    // 4. from the Home Screen, the way a person opens it
    XCUIDevice.shared.press(.home)
    rest(2)
    keep("home-screen", home)
    var icon = find(["Active Aging"], in: home, wait: 5)
    if icon == nil {
      home.swipeLeft()
      rest(1.5)
      keep("home-screen-2", home)
      icon = find(["Active Aging"], in: home, wait: 5)
    }
    guard let icon = icon else {
      XCTFail("The icon isn't on the Home Screen")
      return
    }
    icon.tap()
    say("opened from the icon")
    rest(1)
    keep("app-opening", home)
    let up = find(["Try demo", "Enable accessibility"], in: web, wait: 60)
    say(up == nil ? "NOT FOUND: the welcome page in the app" : "the app is up")
    rest(2)
    keep("app-welcome", web)
    tap(["Enable accessibility"], in: web, wait: 2)
    rest(2)
    keep("app-welcome-words", web)

    // 5. round the demo
    tap(["Try demo"], in: web)
    rest(8)
    keep("demo-home", web)
    tap(["Add 1 glass of water*", "1 glass*"], in: web)
    rest(3)
    keep("demo-glass", web)
    for name in ["Week", "Family", "Me"] {
      tap(["\(name), tab*", name], in: web)
      rest(3)
      keep("demo-\(name.lowercased())", web)
    }
    tap(["Home, tab*", "Home"], in: web)
    rest(2)
    web.swipeUp()
    rest(1)
    keep("demo-scrolled", web)

    // 6. closed and opened again: it goes on where it was
    web.terminate()
    rest(2)
    XCUIDevice.shared.press(.home)
    rest(1)
    tap(["Active Aging"], in: home)
    rest(8)
    keep("opened-again", web)
  }
}
