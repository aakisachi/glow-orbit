import SpriteKit
import UIKit

final class GameScene: SKScene {
    weak var state: GameState?

    // MARK: - レイアウト
    private let world = SKNode()
    private var builtSize: CGSize = .zero
    private var orbitCenter = CGPoint.zero
    private var laneRadii: [CGFloat] = []
    private var laneCount = 2
    private let maxLanes = 4
    private let laneAddTimes: [TimeInterval] = [25, 65] // 3本目・4本目が増える時刻（秒）
    private var ringNodes: [SKShapeNode] = []

    // MARK: - プレイヤー
    private var player: SKNode!
    private var trail: SKEmitterNode!
    private var angle: CGFloat = .pi / 2
    private var lane = 1 // 0が最も内側
    private var laneDir = -1 // 次のジャンプ方向（+1=外側へ, -1=内側へ）
    private var dirIndicator: SKShapeNode!
    private var currentR: CGFloat = 0

    // MARK: - 進行状態
    private var phase: GamePhase = .title {
        didSet { state?.phase = phase }
    }
    private var elapsed: TimeInterval = 0
    private var lastTime: TimeInterval = 0
    private var now: TimeInterval = 0
    private var spawnCountdown: TimeInterval = 1.2
    private var deathTime: TimeInterval = 0
    private var lastGemTime: TimeInterval = -10
    private var combo = 1
    private var score = 0 {
        didSet { state?.score = score }
    }

    // MARK: - 軌道上のアイテム
    private enum ItemKind { case spike, gem, shield }
    private final class Item {
        let node: SKNode
        let kind: ItemKind
        var isSpike: Bool { kind == .spike }
        let lane: Int
        let angle: CGFloat
        let bornAt: TimeInterval
        let lifetime: TimeInterval
        var fading = false
        var finished = false

        init(node: SKNode, kind: ItemKind, lane: Int, angle: CGFloat, bornAt: TimeInterval, lifetime: TimeInterval) {
            self.node = node
            self.kind = kind
            self.lane = lane
            self.angle = angle
            self.bornAt = bornAt
            self.lifetime = lifetime
        }
    }
    private var items: [Item] = []

    // MARK: - シールド（取ると1回だけトゲを防ぐ）
    private var hasShield = false
    private var invulnUntil: TimeInterval = 0 // 防御直後の無敵猶予
    private var shieldRing: SKNode!
    private let shieldColor = UIColor(red: 0.78, green: 0.48, blue: 1, alpha: 1)

    // MARK: - ハプティクス（振動）
    private let tapHaptic = UIImpactFeedbackGenerator(style: .light)
    private let gemHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let deathHaptic = UINotificationFeedbackGenerator()

    // MARK: - セットアップ
    override func didMove(to view: SKView) {
        backgroundColor = UIColor(red: 0.02, green: 0.005, blue: 0.07, alpha: 1)
        if world.parent == nil {
            addChild(world)
        }
        rebuildIfNeeded()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        rebuildIfNeeded()
    }

    private func rebuildIfNeeded() {
        guard size.width > 10, size.height > 10, size != builtSize else { return }
        builtSize = size
        orbitCenter = CGPoint(x: size.width / 2, y: size.height / 2)
        computeLaneRadii()
        buildScenery()
        syncRings(animated: false)
        buildPlayerIfNeeded()
        currentR = laneRadii[min(lane, laneRadii.count - 1)]
        player.position = orbitPoint(angle, currentR)
    }

    // レーン数に応じて各軌道の半径を均等に割り付ける
    private func computeLaneRadii() {
        let outer = min(size.width, size.height) * 0.38
        let inner = outer * 0.5
        laneRadii = (0..<laneCount).map { i in
            inner + (outer - inner) * CGFloat(i) / CGFloat(max(laneCount - 1, 1))
        }
    }

    // リングのノード数と半径を現在のレーン構成に同期させる
    private func syncRings(animated: Bool) {
        while ringNodes.count > laneCount {
            let ring = ringNodes.removeLast()
            ring.run(.sequence([.fadeOut(withDuration: 0.3), .removeFromParent()]))
        }
        while ringNodes.count < laneCount {
            let ring = SKShapeNode(circleOfRadius: 100)
            ring.strokeColor = UIColor(white: 1, alpha: 0.16)
            ring.lineWidth = 1.5
            ring.glowWidth = 1.5
            ring.zPosition = -2
            ring.setScale(0.01)
            world.addChild(ring)
            ringNodes.append(ring)
        }
        for (i, ring) in ringNodes.enumerated() {
            ring.position = orbitCenter
            let target = laneRadii[i] / 100
            if animated {
                let move = SKAction.scale(to: target, duration: 0.5)
                move.timingMode = .easeOut
                ring.run(move)
            } else {
                ring.removeAllActions()
                ring.setScale(target)
            }
        }
    }

    // 時間経過で軌道を1本追加する
    private func addLane() {
        laneCount += 1
        computeLaneRadii()
        syncRings(animated: true)

        // 既存アイテムを再配置後の半径へなめらかに移動
        for item in items where !item.finished {
            let move = SKAction.move(to: orbitPoint(item.angle, laneRadii[item.lane]), duration: 0.5)
            move.timingMode = .easeOut
            item.node.run(move)
        }

        // 新しい一番外の軌道に光の波紋を走らせる
        if let newR = laneRadii.last {
            let pulse = SKShapeNode(circleOfRadius: newR)
            pulse.position = orbitCenter
            pulse.strokeColor = UIColor(red: 0.5, green: 0.95, blue: 1, alpha: 0.9)
            pulse.lineWidth = 3
            pulse.glowWidth = 6
            pulse.zPosition = 6
            world.addChild(pulse)
            pulse.run(.sequence([
                .group([.scale(to: 1.12, duration: 0.6), .fadeOut(withDuration: 0.6)]),
                .removeFromParent(),
            ]))
        }

        gemHaptic.impactOccurred()
        announce("ORBIT +1!")
    }

    private func announce(_ text: String) {
        let label = SKLabelNode(fontNamed: "HelveticaNeue-Bold")
        label.text = text
        label.fontSize = 26
        label.fontColor = UIColor(red: 0.55, green: 0.95, blue: 1, alpha: 1)
        label.position = CGPoint(x: orbitCenter.x, y: orbitCenter.y + (laneRadii.last ?? 120) + 46)
        label.zPosition = 30
        label.alpha = 0
        label.setScale(0.6)
        world.addChild(label)
        label.run(.sequence([
            .group([.fadeIn(withDuration: 0.15), .scale(to: 1.0, duration: 0.2)]),
            .wait(forDuration: 1.1),
            .group([.fadeOut(withDuration: 0.3), .moveBy(x: 0, y: 14, duration: 0.3)]),
            .removeFromParent(),
        ]))
    }

    private func buildScenery() {
        world.childNode(withName: "scenery")?.removeFromParent()
        let scenery = SKNode()
        scenery.name = "scenery"
        scenery.zPosition = -10
        world.addChild(scenery)

        // 星雲（大きく淡い光のにじみ）
        let nebulaColors: [UIColor] = [
            UIColor(red: 0.35, green: 0.1, blue: 0.7, alpha: 1),
            UIColor(red: 0.05, green: 0.3, blue: 0.7, alpha: 1),
            UIColor(red: 0.6, green: 0.1, blue: 0.45, alpha: 1),
        ]
        for (i, color) in nebulaColors.enumerated() {
            let blob = SKSpriteNode(texture: Visual.radialGlow(diameter: 256, color: color))
            blob.size = CGSize(width: size.width * 1.3, height: size.width * 1.3)
            blob.position = CGPoint(
                x: size.width * [0.15, 0.9, 0.5][i],
                y: size.height * [0.85, 0.55, 0.1][i]
            )
            blob.alpha = 0.16
            blob.blendMode = .add
            scenery.addChild(blob)
        }

        // またたく星々
        for _ in 0..<70 {
            let star = SKSpriteNode(texture: Visual.glowDot)
            let s = CGFloat.random(in: 1.5...4.5)
            star.size = CGSize(width: s, height: s)
            star.position = CGPoint(
                x: .random(in: 0...size.width),
                y: .random(in: 0...size.height)
            )
            star.alpha = .random(in: 0.15...0.7)
            star.blendMode = .add
            let twinkle = SKAction.sequence([
                .fadeAlpha(to: .random(in: 0.05...0.25), duration: .random(in: 0.8...2.4)),
                .fadeAlpha(to: .random(in: 0.4...0.85), duration: .random(in: 0.8...2.4)),
            ])
            star.run(.repeatForever(twinkle))
            scenery.addChild(star)
        }

        // 中央の恒星
        let starNode = SKNode()
        starNode.position = orbitCenter
        starNode.zPosition = 2
        let halo = SKSpriteNode(texture: Visual.radialGlow(diameter: 128, color: UIColor(red: 1, green: 0.75, blue: 0.35, alpha: 1)))
        halo.size = CGSize(width: 150, height: 150)
        halo.blendMode = .add
        halo.alpha = 0.85
        let core = SKSpriteNode(texture: Visual.radialGlow(diameter: 64, color: .white))
        core.size = CGSize(width: 44, height: 44)
        core.blendMode = .add
        starNode.addChild(halo)
        starNode.addChild(core)
        let pulse = SKAction.sequence([
            .scale(to: 1.08, duration: 1.4),
            .scale(to: 1.0, duration: 1.4),
        ])
        pulse.timingMode = .easeInEaseOut
        starNode.run(.repeatForever(pulse))
        scenery.addChild(starNode)
    }

    private func buildPlayerIfNeeded() {
        guard player == nil else { return }
        let node = SKNode()
        node.zPosition = 10

        let glow = SKSpriteNode(texture: Visual.radialGlow(diameter: 96, color: UIColor(red: 0.3, green: 0.95, blue: 1, alpha: 1)))
        glow.size = CGSize(width: 64, height: 64)
        glow.blendMode = .add
        node.addChild(glow)

        let core = SKSpriteNode(texture: Visual.radialGlow(diameter: 48, color: .white))
        core.size = CGSize(width: 22, height: 22)
        core.blendMode = .add
        node.addChild(core)

        let emitter = SKEmitterNode()
        emitter.particleTexture = Visual.glowDot
        emitter.particleBirthRate = 110
        emitter.particleLifetime = 0.55
        emitter.particleAlpha = 0.55
        emitter.particleAlphaSpeed = -1.0
        emitter.particleScale = 0.55
        emitter.particleScaleSpeed = -0.7
        emitter.particleBlendMode = .add
        emitter.particleColorBlendFactor = 1
        emitter.particleColorSequence = SKKeyframeSequence(
            keyframeValues: [
                UIColor(red: 0.3, green: 0.95, blue: 1, alpha: 1),
                UIColor(red: 0.85, green: 0.3, blue: 1, alpha: 1),
            ],
            times: [0, 1]
        )
        emitter.targetNode = world
        node.addChild(emitter)
        trail = emitter

        // 次のジャンプ方向を示す矢印（軌道3本以上で表示）
        let chevronPath = CGMutablePath()
        chevronPath.move(to: CGPoint(x: 10, y: 0))
        chevronPath.addLine(to: CGPoint(x: -4, y: 6))
        chevronPath.addLine(to: CGPoint(x: -4, y: -6))
        chevronPath.closeSubpath()
        let chevron = SKShapeNode(path: chevronPath)
        chevron.fillColor = UIColor(red: 0.6, green: 0.98, blue: 1, alpha: 0.85)
        chevron.strokeColor = .clear
        chevron.glowWidth = 2
        chevron.isHidden = true
        node.addChild(chevron)
        dirIndicator = chevron

        // シールド所持中にオーブを囲む回転リング＋光点
        let sRing = SKShapeNode(circleOfRadius: 25)
        sRing.fillColor = .clear
        sRing.strokeColor = shieldColor.withAlphaComponent(0.9)
        sRing.lineWidth = 3
        sRing.glowWidth = 3
        sRing.zPosition = 9
        sRing.isHidden = true
        for i in 0..<3 {
            let dot = SKSpriteNode(texture: Visual.radialGlow(diameter: 32, color: UIColor(red: 0.87, green: 0.72, blue: 1, alpha: 1)))
            dot.size = CGSize(width: 12, height: 12)
            dot.blendMode = .add
            let a = CGFloat(i) / 3 * 2 * .pi
            dot.position = CGPoint(x: cos(a) * 25, y: sin(a) * 25)
            sRing.addChild(dot)
        }
        sRing.run(.repeatForever(.rotate(byAngle: 2 * .pi, duration: 2)))
        node.addChild(sRing)
        shieldRing = sRing

        world.addChild(node)
        player = node
    }

    // MARK: - 入力（タップのみ）
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        switch phase {
        case .title:
            startGame()
        case .playing:
            hop()
        case .dead:
            if CACurrentMediaTime() - deathTime > 0.7 {
                startGame()
            }
        }
    }

    private func hop() {
        var next = lane + laneDir
        if next < 0 || next >= laneCount {
            laneDir *= -1
            next = lane + laneDir
        }
        lane = next
        tapHaptic.impactOccurred()

        let pop = SKAction.sequence([
            .scale(to: 1.35, duration: 0.07),
            .scale(to: 1.0, duration: 0.12),
        ])
        player.run(pop)

        // 跳んだ位置に波紋を残す
        let ripple = SKShapeNode(circleOfRadius: 14)
        ripple.position = player.position
        ripple.strokeColor = UIColor(red: 0.4, green: 0.95, blue: 1, alpha: 0.8)
        ripple.lineWidth = 2
        ripple.glowWidth = 3
        ripple.zPosition = 8
        world.addChild(ripple)
        ripple.run(.sequence([
            .group([.scale(to: 2.6, duration: 0.35), .fadeOut(withDuration: 0.35)]),
            .removeFromParent(),
        ]))
    }

    private func startGame() {
        for item in items {
            item.node.removeFromParent()
        }
        items.removeAll()
        elapsed = 0
        score = 0
        combo = 1
        state?.combo = 1
        state?.isNewRecord = false
        spawnCountdown = 1.0
        lastGemTime = -10
        laneCount = 2
        computeLaneRadii()
        syncRings(animated: false)
        lane = 1
        laneDir = -1
        hasShield = false
        invulnUntil = 0
        shieldRing.isHidden = true
        player.isHidden = false
        trail.particleBirthRate = 110
        phase = .playing
        tapHaptic.impactOccurred()
    }

    // MARK: - メインループ
    override func update(_ currentTime: TimeInterval) {
        if lastTime == 0 { lastTime = currentTime }
        let dt = min(currentTime - lastTime, 1.0 / 30.0)
        lastTime = currentTime
        now = currentTime

        guard player != nil, !laneRadii.isEmpty else { return }

        switch phase {
        case .title:
            angle += dt * 0.9
        case .playing:
            elapsed += dt
            let speed = min(3.4, 1.6 + elapsed * 0.03)
            // どの軌道でも見た目の速さ（線速度）を一定にする：角速度を半径で補正
            let refR = laneRadii.last ?? currentR
            angle += dt * speed * (refR / max(currentR, 1))

            if laneCount < maxLanes && laneCount - 2 < laneAddTimes.count && elapsed > laneAddTimes[laneCount - 2] {
                addLane()
            }

            spawnCountdown -= dt
            if spawnCountdown <= 0 {
                // 軌道が多いほど出現テンポも上げる
                let laneFactor = laneCount == 2 ? 1.0 : (laneCount == 3 ? 0.85 : 0.7)
                spawnCountdown = max(0.4, (1.2 - elapsed * 0.012) * laneFactor)
                trySpawn()
            }
        case .dead:
            break
        }
        if angle > 2 * .pi {
            angle -= 2 * .pi
        }

        let targetR = laneRadii[min(lane, laneRadii.count - 1)]
        currentR += (targetR - currentR) * min(1, dt * 14)
        player.position = orbitPoint(angle, currentR)

        // 次のジャンプ方向の矢印（軌道3本以上のときだけ表示）
        dirIndicator.isHidden = !(phase == .playing && laneCount >= 3)
        if !dirIndicator.isHidden {
            let offset = 30 * CGFloat(laneDir)
            dirIndicator.position = CGPoint(x: cos(angle) * offset, y: sin(angle) * offset)
            dirIndicator.zRotation = laneDir == 1 ? angle : angle + .pi
        }

        // シールド所持中（または防御直後の猶予中）はリングを表示
        shieldRing.isHidden = !(phase != .title && (hasShield || now < invulnUntil))

        if phase == .playing {
            checkCollisions()
        }
        expireItems()
    }

    // MARK: - 出現
    private func trySpawn() {
        let spikeProb = 0.45 + min(0.15, elapsed * 0.002)
        for _ in 0..<6 {
            let candAngle = normalized(angle + .random(in: (0.5 * .pi)...(1.6 * .pi)))
            let candLane = Int.random(in: 0..<laneCount)
            // 種別を決める：トゲ / シールド（未所持時のみ稀に） / ジェム
            let kind: ItemKind
            if Double.random(in: 0...1) < spikeProb { kind = .spike }
            else if !hasShield && Double.random(in: 0...1) < 0.16 { kind = .shield }
            else { kind = .gem }
            let isSpike = kind == .spike

            var blocked = false
            var spikeLanes: Set<Int> = isSpike ? [candLane] : []
            for item in items where !item.finished {
                let d = angularDistance(item.angle, candAngle)
                // 同じレーンで近すぎる場所には置かない
                if item.lane == candLane && d < 0.5 { blocked = true; break }
                if isSpike && item.isSpike && d < 0.55 { spikeLanes.insert(item.lane) }
            }
            // トゲが全レーンをふさぐ配置は禁止（必ず逃げ道を残す）
            if isSpike && spikeLanes.count >= laneCount { blocked = true }
            if blocked { continue }

            spawn(kind: kind, lane: candLane, at: candAngle)
            return
        }
    }

    private func spawn(kind: ItemKind, lane: Int, at itemAngle: CGFloat) {
        let r = laneRadii[min(lane, laneRadii.count - 1)]
        let node: SKNode
        switch kind {
        case .spike: node = makeSpikeNode()
        case .gem: node = makeGemNode()
        case .shield: node = makeShieldNode()
        }
        node.position = orbitPoint(itemAngle, r)
        node.zPosition = 5
        node.alpha = 0
        node.setScale(0.2)
        world.addChild(node)
        node.run(.group([
            .fadeIn(withDuration: 0.25),
            .scale(to: 1.0, duration: 0.25),
        ]))
        items.append(Item(
            node: node,
            kind: kind,
            lane: lane,
            angle: itemAngle,
            bornAt: now,
            lifetime: kind == .spike ? 7.0 : 9.0
        ))
    }

    private func makeShieldNode() -> SKNode {
        let node = SKNode()
        let glow = SKSpriteNode(texture: Visual.radialGlow(diameter: 64, color: shieldColor))
        glow.size = CGSize(width: 44, height: 44)
        glow.blendMode = .add
        glow.alpha = 0.6
        node.addChild(glow)

        let ring = SKShapeNode(circleOfRadius: 11)
        ring.fillColor = .clear
        ring.strokeColor = UIColor(red: 0.87, green: 0.72, blue: 1, alpha: 1)
        ring.lineWidth = 2.5
        ring.glowWidth = 2
        node.addChild(ring)

        let core = SKSpriteNode(texture: Visual.radialGlow(diameter: 32, color: .white))
        core.size = CGSize(width: 8, height: 8)
        core.blendMode = .add
        node.addChild(core)

        let pulse = SKAction.sequence([
            .scale(to: 1.12, duration: 0.5),
            .scale(to: 0.92, duration: 0.5),
        ])
        pulse.timingMode = .easeInEaseOut
        node.run(.repeatForever(pulse))
        return node
    }

    private func makeSpikeNode() -> SKNode {
        let node = SKNode()
        let glow = SKSpriteNode(texture: Visual.radialGlow(diameter: 64, color: UIColor(red: 1, green: 0.15, blue: 0.35, alpha: 1)))
        glow.size = CGSize(width: 44, height: 44)
        glow.blendMode = .add
        glow.alpha = 0.55
        node.addChild(glow)

        let shape = SKShapeNode(path: Visual.spikePath(points: 8, outerRadius: 14, innerRadius: 5.5))
        shape.fillColor = UIColor(white: 0.04, alpha: 1)
        shape.strokeColor = UIColor(red: 1, green: 0.25, blue: 0.45, alpha: 1)
        shape.lineWidth = 1.5
        shape.glowWidth = 3
        node.addChild(shape)

        shape.run(.repeatForever(.rotate(byAngle: 2 * .pi, duration: 6)))
        return node
    }

    private func makeGemNode() -> SKNode {
        let node = SKNode()
        let glow = SKSpriteNode(texture: Visual.radialGlow(diameter: 64, color: UIColor(red: 1, green: 0.82, blue: 0.4, alpha: 1)))
        glow.size = CGSize(width: 38, height: 38)
        glow.blendMode = .add
        node.addChild(glow)

        let core = SKSpriteNode(texture: Visual.radialGlow(diameter: 32, color: .white))
        core.size = CGSize(width: 12, height: 12)
        core.blendMode = .add
        node.addChild(core)

        let pulse = SKAction.sequence([
            .scale(to: 1.15, duration: 0.5),
            .scale(to: 0.9, duration: 0.5),
        ])
        pulse.timingMode = .easeInEaseOut
        node.run(.repeatForever(pulse))
        return node
    }

    // MARK: - 当たり判定
    private func checkCollisions() {
        let playerPos = player.position
        for item in items where !item.finished && !item.fading {
            let age = now - item.bornAt
            guard age > 0.25 else { continue }
            let dx = item.node.position.x - playerPos.x
            let dy = item.node.position.y - playerPos.y
            let dist = sqrt(dx * dx + dy * dy)
            if item.isSpike {
                if dist < 20 {
                    if hasShield || now < invulnUntil {
                        blockSpike(item)
                    } else {
                        die(at: playerPos)
                        return
                    }
                }
            } else if item.kind == .shield {
                if dist < 26 { collectShield(item) }
            } else if dist < 26 {
                collectGem(item)
            }
        }
    }

    private func collectShield(_ item: Item) {
        item.finished = true
        let pos = item.node.position
        item.node.removeFromParent()
        hasShield = true
        gemHaptic.impactOccurred()
        burst(at: pos, color: shieldColor, count: 26, speed: 150, life: 0.55)
        floatLabel("SHIELD!", at: pos, color: UIColor(red: 0.85, green: 0.7, blue: 1, alpha: 1), size: 17)
    }

    private func blockSpike(_ item: Item) {
        item.finished = true
        let pos = item.node.position
        item.node.removeFromParent()
        hasShield = false
        invulnUntil = now + 0.6 // 連続死を防ぐ短い猶予
        gemHaptic.impactOccurred()
        burst(at: pos, color: shieldColor, count: 44, speed: 220, life: 0.6)
        shake(9)
        floatLabel("BLOCK!", at: player.position, color: UIColor(red: 0.85, green: 0.7, blue: 1, alpha: 1), size: 24)
    }

    private func floatLabel(_ text: String, at pos: CGPoint, color: UIColor, size: CGFloat) {
        let label = SKLabelNode(fontNamed: "HelveticaNeue-Bold")
        label.text = text
        label.fontSize = size
        label.fontColor = color
        label.position = pos
        label.zPosition = 20
        world.addChild(label)
        label.run(.sequence([
            .group([.moveBy(x: 0, y: 36, duration: 0.7), .fadeOut(withDuration: 0.7)]),
            .removeFromParent(),
        ]))
    }

    private func collectGem(_ item: Item) {
        item.finished = true
        item.node.removeFromParent()

        if now - lastGemTime < 2.6 {
            combo = min(combo + 1, 99)
        } else {
            combo = 1
        }
        lastGemTime = now
        state?.combo = combo
        let points = 10 * combo
        score += points
        gemHaptic.impactOccurred()

        burst(
            at: item.node.position,
            color: UIColor(red: 1, green: 0.85, blue: 0.45, alpha: 1),
            count: 26, speed: 130, life: 0.5
        )

        let label = SKLabelNode(fontNamed: "HelveticaNeue-Bold")
        label.text = combo > 1 ? "+\(points) ×\(combo)" : "+\(points)"
        label.fontSize = 17
        label.fontColor = UIColor(red: 1, green: 0.88, blue: 0.55, alpha: 1)
        label.position = item.node.position
        label.zPosition = 20
        world.addChild(label)
        label.run(.sequence([
            .group([.moveBy(x: 0, y: 36, duration: 0.7), .fadeOut(withDuration: 0.7)]),
            .removeFromParent(),
        ]))
    }

    private func die(at position: CGPoint) {
        phase = .dead
        deathTime = CACurrentMediaTime()
        state?.saveBestIfNeeded()
        deathHaptic.notificationOccurred(.error)

        player.isHidden = true
        trail.particleBirthRate = 0

        burst(
            at: position,
            color: UIColor(red: 0.4, green: 0.95, blue: 1, alpha: 1),
            count: 90, speed: 280, life: 0.9
        )
        shake()

        // 一瞬の白フラッシュ
        let flash = SKSpriteNode(color: .white, size: size)
        flash.position = CGPoint(x: size.width / 2, y: size.height / 2)
        flash.zPosition = 50
        flash.alpha = 0.0
        addChild(flash)
        flash.run(.sequence([
            .fadeAlpha(to: 0.45, duration: 0.05),
            .fadeOut(withDuration: 0.3),
            .removeFromParent(),
        ]))
    }

    // MARK: - 演出ヘルパー
    private func burst(at position: CGPoint, color: UIColor, count: Int, speed: CGFloat, life: CGFloat) {
        let emitter = SKEmitterNode()
        emitter.particleTexture = Visual.glowDot
        emitter.numParticlesToEmit = count
        emitter.particleBirthRate = 2000
        emitter.particleLifetime = life
        emitter.particleSpeed = speed
        emitter.particleSpeedRange = speed * 0.6
        emitter.emissionAngleRange = 2 * .pi
        emitter.particleAlpha = 0.9
        emitter.particleAlphaSpeed = -1.1
        emitter.particleScale = 0.6
        emitter.particleScaleSpeed = -0.7
        emitter.particleBlendMode = .add
        emitter.particleColorBlendFactor = 1
        emitter.particleColor = color
        emitter.position = position
        emitter.zPosition = 15
        world.addChild(emitter)
        emitter.run(.sequence([.wait(forDuration: TimeInterval(life) + 0.3), .removeFromParent()]))
    }

    private func shake(_ amount: CGFloat = 14) {
        var actions: [SKAction] = []
        for i in 0..<6 {
            let a = amount * pow(0.7, CGFloat(i))
            actions.append(.moveBy(
                x: .random(in: -a...a),
                y: .random(in: -a...a),
                duration: 0.035
            ))
        }
        actions.append(.move(to: .zero, duration: 0.04))
        world.run(.sequence(actions))
    }

    private func expireItems() {
        for item in items where !item.finished && !item.fading {
            if now - item.bornAt > item.lifetime {
                item.fading = true
                item.node.run(.sequence([
                    .repeat(.sequence([.fadeAlpha(to: 0.2, duration: 0.12), .fadeAlpha(to: 0.8, duration: 0.12)]), count: 3),
                    .fadeOut(withDuration: 0.2),
                ])) { [weak item] in
                    item?.finished = true
                }
            }
        }
        for item in items where item.finished {
            item.node.removeFromParent()
        }
        items.removeAll { $0.finished }
    }

    // MARK: - 幾何ヘルパー
    private func orbitPoint(_ a: CGFloat, _ r: CGFloat) -> CGPoint {
        CGPoint(x: orbitCenter.x + cos(a) * r, y: orbitCenter.y + sin(a) * r)
    }

    private func normalized(_ a: CGFloat) -> CGFloat {
        var v = a.truncatingRemainder(dividingBy: 2 * .pi)
        if v < 0 { v += 2 * .pi }
        return v
    }

    private func angularDistance(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        var d = (a - b).truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d -= 2 * .pi }
        if d < -.pi { d += 2 * .pi }
        return abs(d)
    }
}
