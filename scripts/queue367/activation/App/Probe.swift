import UIKit

@main final class App: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = Scene.self
        return config
    }
}

final class Scene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: ws)
        w.rootViewController = Control()
        window = w
        w.makeKeyAndVisible()
    }
}
final class Control: UIViewController {
    let result = UILabel()
    @objc func invoke(_ action: UIAccessibilityCustomAction) -> Bool {
        result.text = "Custom performed"
        return true
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let button = UIButton(type: .system)
        button.setTitle("Sample", for: .normal)
        button.addAction(UIAction { [weak self] _ in self?.result.text = "Default performed" }, for: .touchUpInside)
        let heading = UILabel()
        heading.text = "Group"
        heading.accessibilityTraits.insert(.header)
        result.text = "Waiting"
        result.accessibilityIdentifier = "result"
        for item in [button as UIView,heading] {
            item.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "Inspect", target: self, selector: #selector(invoke(_:)))]
        }
        let stack = UIStackView(arrangedSubviews:[button,heading,result])
        stack.axis = .vertical
        stack.spacing = 55
        stack.frame = CGRect(x:60,y:180,width:280,height:245)
        view.addSubview(stack)
    }
}
