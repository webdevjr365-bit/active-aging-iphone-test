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

    // 2. Add to Home Screen, from the three dots beside the address. Each
    // picture waits until the iPhone has drawn everything.
    tap(["MoreMenuButton", "More"], in: safari)
    _ = find(["Share", "ShareButton"], in: safari, wait: 20)
    rest(3)
    keep("dots-menu", safari)
    tap(["Share", "ShareButton", "Share*"], in: safari)
    if find(["View More", "Add to Home Screen"], in: safari, wait: 30) == nil {
      say("NOT FOUND: the share sheet")
    }
    rest(8)
    keep("share", safari)
    if find(["Add to Home Screen"], in: safari, wait: 2) == nil {
      say("Add to Home Screen is behind View More")
      tap(["View More"], in: safari)
      _ = find(["Add to Home Screen"], in: safari, wait: 20)
      rest(4)
      keep("share-more", safari)
    }
    tap(["Add to Home Screen"], in: safari)
    let toggle = safari.switches["Open as Web App"]
    say(toggle.waitForExistence(timeout: 60)
      ? "Open as Web App is \(toggle.value ?? "?")" : "NOT FOUND: Open as Web App")
    rest(6)
    keep("add", safari)
    let added = tap(["Add"], in: safari, wait: 30)
    rest(5)
    keep("added", home)
    XCTAssertTrue(added, "Add to Home Screen didn't finish")

    // 3. from the Home Screen, the way a person opens it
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

    // 4. round the demo
    tap(["Try demo"], in: web)
    _ = find(["1 of 4 goals*", "2 of 4 goals*", "0 of 4 goals*"], in: web, wait: 40)
    rest(4)
    keep("demo-home", web)
    web.swipeUp()
    rest(2)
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

    // 5. closed and opened again: it goes on where it was
    web.terminate()
    rest(2)
    XCUIDevice.shared.press(.home)
    rest(3)
    if find(["Active Aging"], in: home, wait: 3) == nil {
      home.swipeLeft()
      rest(2)
    }
    tap(["Active Aging"], in: home)
    if find(["Enable accessibility", "Week, tab*"], in: web, wait: 60) == nil {
      say("NOT FOUND: the app, opened again")
    }
    tap(["Enable accessibility"], in: web, wait: 2)
    let on = find(["Week, tab*"], in: web, wait: 30) != nil
    say(on ? "still in the demo after closing it" : "NOT FOUND: the demo, after closing it")
    rest(3)
    keep("opened-again", web)
    XCTAssertTrue(on, "The demo is gone after closing the app")

    // 6. and once more in Safari, to see it start again with everything kept
    safari.activate()
    rest(3)
    keep("safari-again", safari)
  }
}
