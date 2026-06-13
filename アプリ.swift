import SpriteKit
import SwiftUI

@main
struct GlowOrbitApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

// SKSceneを1回だけ生成して保持するための入れ物
final class SceneStore: ObservableObject {
    let scene: GameScene = {
        let s = GameScene()
        s.scaleMode = .resizeFill
        return s
    }()
}

struct ContentView: View {
    @StateObject private var store = SceneStore()
    @StateObject private var state = GameState()
    @State private var pulsing = false

    var body: some View {
        ZStack {
            SpriteView(scene: store.scene, preferredFramesPerSecond: 120)
                .ignoresSafeArea()

            overlay
                .allowsHitTesting(false)
                .animation(.easeOut(duration: 0.3), value: state.phase)
        }
        .statusBarHidden(true)
        .preferredColorScheme(.dark)
        .onAppear {
            store.scene.state = state
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulsing = true
            }
        }
    }

    @ViewBuilder
    private var overlay: some View {
        VStack(spacing: 0) {
            if state.phase != .title {
                scoreHeader
                    .padding(.top, 24)
                    .transition(.opacity)
            }
            Spacer()
            if state.phase == .title {
                titleCard
                    .transition(.opacity)
            }
            if state.phase == .dead {
                gameOverCard
                    .transition(.opacity)
            }
            Spacer()
            if state.phase == .title {
                tapHint(text: "画面をタップしてスタート")
                    .padding(.bottom, 70)
            }
            if state.phase == .dead {
                tapHint(text: "タップでリトライ")
                    .padding(.bottom, 70)
            }
        }
    }

    private var neonGradient: LinearGradient {
        LinearGradient(
            colors: [.cyan, .purple, .pink],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private var scoreHeader: some View {
        VStack(spacing: 2) {
            Text("\(state.score)")
                .font(.system(size: 52, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .shadow(color: .cyan.opacity(0.8), radius: 12)
            Text("BEST \(state.best)")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.45))
            if state.combo > 1 {
                Text("×\(state.combo) COMBO")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(neonGradient)
                    .shadow(color: .pink.opacity(0.7), radius: 8)
                    .padding(.top, 6)
            }
        }
    }

    private var titleCard: some View {
        VStack(spacing: 14) {
            Text("GLOW ORBIT")
                .font(.system(size: 44, weight: .heavy, design: .rounded))
                .foregroundStyle(neonGradient)
                .shadow(color: .purple.opacity(0.8), radius: 16)
            Text("タップで軌道チェンジ\nトゲをよけて、光を集めろ")
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.7))
                .lineSpacing(5)
            if state.best > 0 {
                Text("ベストスコア \(state.best)")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.yellow.opacity(0.85))
                    .padding(.top, 4)
            }
        }
        .offset(y: -40)
    }

    private var gameOverCard: some View {
        VStack(spacing: 12) {
            Text("GAME OVER")
                .font(.system(size: 36, weight: .heavy, design: .rounded))
                .foregroundStyle(
                    LinearGradient(colors: [.pink, .red], startPoint: .leading, endPoint: .trailing)
                )
                .shadow(color: .red.opacity(0.7), radius: 14)
            Text("\(state.score)")
                .font(.system(size: 64, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .shadow(color: .cyan.opacity(0.8), radius: 12)
            if state.isNewRecord {
                Text("🏆 ベスト記録更新！")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(.yellow)
            } else {
                Text("ベストスコア \(state.best)")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .offset(y: -30)
    }

    private func tapHint(text: String) -> some View {
        Text(text)
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .foregroundStyle(.white.opacity(pulsing ? 0.95 : 0.35))
    }
}
