import SwiftUI
import AVFoundation
import OSLog
import ShakeCore
import ShakeUI

struct CameraView: View {
    private static let metrics = Logger(subsystem: "cn.shake.lifelog", category: "Capture")
    @State private var reviewBeganAt: TimeInterval?

    @ObservedObject var store: ShakeStore
    let onManual: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var processing = false
    @StateObject private var camera = CameraController()
    @StateObject private var locationTracker = CaptureLocationTracker()
    @State private var showingCamera = false
    @State private var draft: RecordDraft?
    @State private var photo: Data?
    @State private var alternatives: [Classification] = []
    @State private var classifierMessage: String?
    private let classifier = ShakeClassifier()

    var body: some View {
        GeometryReader { geometry in
            let width = min(570, max(1, geometry.size.width - 36))
            let size = min(151, width * 0.43, geometry.size.height * 0.28)
            VStack(spacing: 15) {
                ZStack {
                    CameraFinish.enamel
                    if camera.state == .ready {
                        CameraPreview(session: camera.session, onFocus: camera.focus(at:),
                                      onPinch: camera.pinch(scale:began:))
                            .accessibilityHidden(true)
                    }
                    if processing { ProgressView().tint(.white).accessibilityLabel("正在识别") }
                    if camera.state == .denied || camera.state == .failed { permissionView }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(.rect(cornerRadius: 30))
                .padding(6)
                .background {
                    RoundedRectangle(cornerRadius: 36)
                        .fill(CameraFinish.enamel
                            .shadow(.inner(color: CameraFinish.dark.opacity(0.28), radius: 5, x: 1, y: 4))
                            .shadow(.inner(color: .white.opacity(0.65), radius: 4, x: -1, y: -3)))
                }
                .accessibilityIdentifier("camera.preview")

                ZStack(alignment: .bottomTrailing) {
                    CameraDial(size: size, zoom: camera.zoom, lens: camera.lens,
                               canShoot: camera.state == .ready && draft == nil && !processing && !camera.isCapturing && !camera.isSwitching,
                               zoomTo: camera.setZoom, toggleFacing: camera.toggleFacing, shoot: camera.capture)
                        .frame(maxWidth: .infinity)
                    CameraReadyLight(isReady: camera.state == .ready)
                        .padding(12)
                }
            }
            .frame(width: width)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            showingCamera = true
            camera.prepare()
            if scenePhase == .active && camera.state == .ready { locationTracker.start() }
        }
        .onChange(of: camera.state) { _, state in
            if state == .ready && scenePhase == .active && showingCamera { locationTracker.start() }
            else { locationTracker.stop() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard showingCamera else { return }
            if phase == .active {
                camera.prepare()
                if camera.state == .ready { locationTracker.start() }
            } else {
                locationTracker.stop()
                camera.stop()
            }
        }
        .onDisappear { showingCamera = false; locationTracker.stop(); camera.stop() }
        .onChange(of: camera.capturedPhoto) { _, data in if let data { classify(data) } }
        .sheet(isPresented: Binding(get: { draft != nil }, set: { if !$0 { draft = nil; photo = nil; camera.capturedPhoto = nil; alternatives = []; classifierMessage = nil; reviewBeganAt = nil } })) {
            if let draft {
                RecordEditorView(draft: draft, photo: photo, alternatives: alternatives,
                                 classificationMessage: classifierMessage, lastWeight: store.recentWeight()) { draft, photo in
                    let saveBeganAt = ProcessInfo.processInfo.systemUptime
                    try await store.save(draft, photo: photo)
                    recordCaptureTiming(saveBeganAt: saveBeganAt)
                }
                .onAppear { reviewBeganAt = ProcessInfo.processInfo.systemUptime }
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast { Text(toast).padding(12).foregroundStyle(Alloy.ink).relief(Capsule(), depth: 3).padding(.bottom, 120) }
        }
        .alert("相机", isPresented: Binding(
            get: { camera.state == .ready && camera.error != nil },
            set: { if !$0 { camera.error = nil } }
        )) {
            Button("好") { camera.error = nil }
        } message: {
            Text(camera.error ?? "")
        }
    }

    private var permissionView: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.fill").font(.largeTitle)
            Text(camera.state == .denied ? "相机权限未开启，也可以手动记录" : "相机暂不可用，也可以手动记录")
            if let reason = camera.error { Text(reason).font(.caption2).opacity(0.8).multilineTextAlignment(.center) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { permissionActions }.fixedSize(horizontal: true, vertical: false)
                VStack(spacing: 12) { permissionActions }
            }
        }.foregroundStyle(Alloy.ink).padding(24).relief(.rect(cornerRadius: 18), depth: 4).padding()
    }

    @ViewBuilder private var permissionActions: some View {
        ReliefActionButton("手动记录", symbol: "square.and.pencil", action: onManual)
        if camera.state == .denied {
            ReliefActionButton("去设置开启", symbol: "gearshape") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        } else {
            ReliefActionButton("重试", symbol: "arrow.clockwise") { camera.error = nil; camera.prepare() }
        }
    }
    private func recordCaptureTiming(saveBeganAt: TimeInterval) {
        let completedAt = ProcessInfo.processInfo.systemUptime
        let total = (completedAt - camera.shutterUptime) * 1_000
        let confirmation = max(0, saveBeganAt - (reviewBeganAt ?? saveBeganAt)) * 1_000
        let processing = total - confirmation
        Self.metrics.info("capture_saved total_ms=\(total, privacy: .public) confirmation_ms=\(confirmation, privacy: .public) processing_ms=\(processing, privacy: .public)")
    }

    private func classify(_ data: Data) {
        let capturedAt = camera.shutterTime
        processing = true
        Task {
            async let location = locationTracker.location(at: capturedAt)
            defer { processing = false }
            let results: [Classification]
            do {
                results = try await classifier.classify(data)
            } catch {
                results = []
            }
            let decision = ClassificationPolicy.draft(from: results, at: capturedAt, lastWeight: store.recentWeight())
            var review = decision.draft
            review.payload.captureLocation = await location
            guard showingCamera else { camera.capturedPhoto = nil; return }
            photo = data
            alternatives = decision.alternatives
            classifierMessage = decision.modelUnavailable ? ClassifierError.invalidLabels.localizedDescription : nil
            draft = review
        }
    }
}

private struct CameraReadyLight: View {
    let isReady: Bool

    var body: some View {
        let glass = Capsule()
        let tint = isReady ? CameraFinish.ready : CameraFinish.edge.opacity(0.45)
        glass
            .fill(.linearGradient(colors: [CameraFinish.dark.opacity(0.44), .white.opacity(0.68)],
                                  startPoint: .top, endPoint: .bottom))
            .overlay {
                glass
                    .fill(tint.shadow(.inner(color: CameraFinish.dark.opacity(0.52), radius: 1.4, x: 0, y: 0.9)))
                    .overlay {
                        glass.strokeBorder(
                            .linearGradient(colors: [.white.opacity(0.68), .clear, .white.opacity(0.28)],
                                            startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 0.55
                        )
                    }
                    .overlay(alignment: .topLeading) {
                        Capsule()
                            .fill(.linearGradient(colors: [.white.opacity(0.86), .white.opacity(0.04)],
                                                  startPoint: .leading, endPoint: .trailing))
                            .frame(width: 9, height: 1.8)
                            .padding(.leading, 3)
                            .padding(.top, 0.95)
                    }
                    .padding(1)
            }
            .frame(width: 18, height: 8)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
