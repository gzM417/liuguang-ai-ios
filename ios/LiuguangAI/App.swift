import SwiftUI
import UIKit

@main
struct LiuguangApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject var model = AppModel.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.dl)
                .preferredColorScheme(.light)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        true
    }
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            TabView {
                ChatPage().tabItem { Label("对话", systemImage: "bubble.left.and.bubble.right.fill") }
                DrawPage().tabItem { Label("生图", systemImage: "wand.and.stars") }
                ModelsPage().tabItem { Label("模型", systemImage: "cube.box.fill") }
            }
            .tint(Palette.indigo)

            if let t = model.toast {
                VStack {
                    Spacer()
                    Text(t)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(Color.black.opacity(0.82)))
                        .padding(.horizontal, 24)
                        .padding(.bottom, 76)
                        .multilineTextAlignment(.center)
                        .transition(.opacity)
                }
                .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.toast)
    }
}
