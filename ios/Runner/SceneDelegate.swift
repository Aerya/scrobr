import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
      options connectionOptions: UIScene.ConnectionOptions) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    if let response = connectionOptions.notificationResponse,
        let link = response.notification.request.content.userInfo["link"] as? String,
        let url = URL(string: link) { ScrobrNative.shared.open(url) }
    for context in connectionOptions.urlContexts { ScrobrNative.shared.open(context.url) }
  }

  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    for context in contexts { ScrobrNative.shared.open(context.url) }
    super.scene(scene, openURLContexts: contexts)
  }
}
