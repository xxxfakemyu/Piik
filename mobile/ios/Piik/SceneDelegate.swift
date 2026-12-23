import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        let runtime = PiikRuntime.shared
        let controller = WebViewController(runtime: runtime)
        window.rootViewController = UINavigationController(rootViewController: controller)
        window.makeKeyAndVisible()
        self.window = window

        for context in connectionOptions.urlContexts {
            controller.activate(context.url)
        }
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        guard let navigation = window?.rootViewController as? UINavigationController,
              let controller = navigation.topViewController as? WebViewController else { return }
        for context in contexts {
            controller.activate(context.url)
        }
    }
}
