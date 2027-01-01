import UIKit

/// 실행 인자 "-이름 값"
enum Launch {
    static func value(_ key: String) -> String? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: key), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
}

/// 까닭 찾기용(-trace 파일을 준 시험에서만): 누름과 닫힘의 차례. 글 내용은 적지 않는다. 까닭을 고치면 뺀다.
enum Trace {
    private static let url = Launch.value("-trace").map { URL(fileURLWithPath: $0) }
    private static let start = Date()
    static var callers: String { Thread.callStackSymbols.dropFirst(2).prefix(5).joined(separator: " | ") }
    static func log(_ text: @autoclosure () -> String) {
        guard let url else { return }
        let line = String(format: "%8.3f ", Date().timeIntervalSince(start)) + text() + "\n"
        if let file = try? FileHandle(forWritingTo: url) {
            _ = try? file.seekToEnd()
            try? file.write(contentsOf: Data(line.utf8))
            try? file.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: session.role)
        c.delegateClass = SceneDelegate.self
        return c
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: windowScene)
        if let theme = Launch.value("-theme") { w.overrideUserInterfaceStyle = theme == "dark" ? .dark : .light }
        window = w
        // 지어낸 글은 시연(-demo)에서만 만든다. 보통으로 켜면 본문 파일만 본다.
        if let name = Launch.value("-demo") {
            Demo.launch(scene: name, window: w)
        } else {
            let model = AppModel.standard()
            model.loadText()
            w.rootViewController = RootController(model: model)
        }
        w.makeKeyAndVisible()
    }
}
