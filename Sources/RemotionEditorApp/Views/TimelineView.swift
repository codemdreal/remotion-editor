import SwiftUI
import SharedCore

public struct TimelineView: View {
    @ObservedObject var viewModel: EditorViewModel

    private var pxPerSecond: CGFloat {
        CGFloat(36.0 * viewModel.timelineZoom)
    }

    private var pxPerFrame: CGFloat {
        pxPerSecond / CGFloat(max(1, viewModel.project.composition.fps))
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Transport & Zoom Toolbar
            HStack(spacing: 14) {
                Button {
                    viewModel.currentFrame = 0
                    viewModel.isPlaying = false
                } label: {
                    Image(systemName: "backward.end.fill")
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.togglePlayback()
                } label: {
                    Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.green)
                }
                .buttonStyle(.plain)
                // Not focusable: a focused button + spacebar would fire
                // both the button action and the shortcut, toggling
                // play twice and looking like Play does nothing.
                .focusable(false)
                .background {
                    // Separate shortcut target so the spacebar path can
                    // refuse to fire while the user is typing.
                    Button("") { viewModel.togglePlaybackFromShortcut() }
                        .keyboardShortcut(.space, modifiers: [])
                        .focusable(false)
                        .opacity(0)
                        .accessibilityHidden(true)
                }

                Text("\(formatTimecode(viewModel.currentFrame)) / \(formatTimecode(viewModel.project.totalDurationFrames))")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)

                Spacer()

                Text(viewModel.statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "minus.magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $viewModel.timelineZoom, in: 0.4...3.0)
                        .frame(width: 100)
                    Image(systemName: "plus.magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            // Scrollable Multi-Track Timeline
            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                let totalWidth = max(900, CGFloat(viewModel.project.totalDurationFrames) * pxPerFrame + 160)
                let trackCount = max(1, viewModel.project.audioTracks.count)
                let timelineHeight = CGFloat(120 + trackCount * 58)
                ZStack(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 8) {
                        // 1. Time Ruler
                        rulerView(width: totalWidth)

                        // 2. V1 Scene Track
                        sceneTrackView(width: totalWidth)

                        // 3. A1..An Voice & Audio Layers
                        if viewModel.project.audioTracks.isEmpty {
                            emptyAudioTrackView(width: totalWidth)
                        } else {
                            ForEach(Array(viewModel.project.audioTracks.enumerated()), id: \.element.id) { idx, track in
                                audioTrackRow(track: track, index: idx, width: totalWidth)
                            }
                        }
                    }
                    .padding(.vertical, 8)

                    // Playhead Line
                    let playheadX = CGFloat(viewModel.currentFrame) * pxPerFrame + 64
                    Rectangle()
                        .fill(Color.green)
                        .frame(width: 2, height: timelineHeight)
                        .offset(x: playheadX, y: 0)
                        .allowsHitTesting(false)

                    Circle()
                        .fill(Color.green)
                        .frame(width: 10, height: 10)
                        .offset(x: playheadX - 4, y: 4)
                        .allowsHitTesting(false)
                }
                .frame(width: totalWidth, alignment: .leading)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let x = max(0, value.location.x - 64)
                            let frame = Int(round(x / pxPerFrame))
                            viewModel.isPlaying = false
                            viewModel.currentFrame = max(0, min(viewModel.project.totalDurationFrames - 1, frame))
                        }
                )
            }
            .background(Color(red: 0.08, green: 0.09, blue: 0.085))
        }
        .frame(height: 245)
    }

    private func rulerView(width: CGFloat) -> some View {
        let totalSecs = Int(ceil(Double(viewModel.project.totalDurationFrames) / Double(max(1, viewModel.project.composition.fps)))) + 2
        return ZStack(alignment: .leading) {
            Color.black.opacity(0.25).frame(height: 24)
            HStack(spacing: 0) {
                Text("TIME")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 64)
                ZStack(alignment: .leading) {
                    ForEach(0...totalSecs, id: \.self) { sec in
                        if sec % 2 == 0 {
                            Text("\(sec)s")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .offset(x: CGFloat(sec) * pxPerSecond)
                        }
                    }
                }
            }
        }
        .frame(width: width, height: 24, alignment: .leading)
    }

    private func sceneTrackView(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text("V1")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .frame(width: 64, height: 64)
                .background(Color.black.opacity(0.25))

            ZStack(alignment: .leading) {
                if viewModel.project.scenes.isEmpty {
                    Text("Empty Timeline — Click + in Scene Library to add a scene")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 12)
                } else {
                    ForEach(Array(viewModel.project.scenes.enumerated()), id: \.element.id) { idx, scene in
                        let startFrame = viewModel.project.sceneStartFrame(at: idx)
                        let xOffset = CGFloat(startFrame) * pxPerFrame
                        let blockWidth = max(36, CGFloat(scene.durationFrames) * pxPerFrame)
                        let isSelected = viewModel.selectedSceneId == scene.id

                        SceneBlockView(
                            scene: scene,
                            index: idx,
                            width: blockWidth,
                            isSelected: isSelected,
                            pxPerFrame: pxPerFrame,
                            onSelect: {
                                viewModel.selectedSceneId = scene.id
                                viewModel.currentFrame = startFrame
                            },
                            onResizeDelta: { deltaFrames in
                                let nextDur = max(60, scene.durationFrames + deltaFrames)
                                viewModel.project.scenes[idx].durationFrames = nextDur
                                viewModel.persistAndNotify(action: "Trim Scene", coalesce: true)
                            }
                        )
                        .offset(x: xOffset)
                    }
                }
            }
            .frame(height: 64, alignment: .leading)
        }
        .frame(width: width, height: 64, alignment: .leading)
    }

    private func emptyAudioTrackView(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text("A1")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .frame(width: 64, height: 50)
                .background(Color.black.opacity(0.25))

            Text("Import voiceover / audio layers from Sidebar or Inspector")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.leading, 12)
                .frame(height: 50, alignment: .leading)
        }
        .frame(width: width, height: 50, alignment: .leading)
    }

    private func audioTrackRow(track: AudioClip, index: Int, width: CGFloat) -> some View {
        let trackWidth = max(120, CGFloat(track.durationFrames) * pxPerFrame)
        let peaks = viewModel.audioWaveforms[track.id] ?? []
        let isSelected = viewModel.selectedAudioId == track.id

        return HStack(spacing: 0) {
            Text("A\(index + 1)")
                .font(.caption.bold())
                .foregroundStyle(isSelected ? .green : .secondary)
                .frame(width: 64, height: 50)
                .background(Color.black.opacity(0.25))

            ZStack(alignment: .leading) {
                AudioBlockView(
                    track: track,
                    peaks: peaks,
                    trackWidth: trackWidth,
                    pxPerSecond: pxPerSecond,
                    pxPerFrame: pxPerFrame,
                    isSelected: isSelected,
                    onSelect: {
                        viewModel.selectedAudioId = track.id
                    },
                    onMoveDeltaFrames: { delta in
                        viewModel.updateAudioStartFrame(id: track.id, startFrame: track.startFrame + delta)
                    }
                )
                .offset(x: CGFloat(track.startFrame) * pxPerFrame)
            }
            .frame(height: 50, alignment: .leading)
        }
        .frame(width: width, height: 50, alignment: .leading)
    }

    private func formatTimecode(_ frame: Int) -> String {
        let fps = max(1, viewModel.project.composition.fps)
        let totalSecs = frame / fps
        let ff = frame % fps
        let mm = totalSecs / 60
        let ss = totalSecs % 60
        return String(format: "%02d:%02d:%02d", mm, ss, ff)
    }
}

private struct SceneBlockView: View {
    let scene: SceneClip
    let index: Int
    let width: CGFloat
    let isSelected: Bool
    let pxPerFrame: CGFloat
    let onSelect: () -> Void
    let onResizeDelta: (Int) -> Void

    @State private var dragStartFrames: Int = 0

    var body: some View {
        ZStack(alignment: .trailing) {
            RoundedRectangle(cornerRadius: 8)
                .fill(scene.theme == .light
                    ? Color(red: 0.22, green: 0.56, blue: 0.16)
                    : Color(red: 0.08, green: 0.25, blue: 0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(isSelected ? Color.white : Color.white.opacity(0.22), lineWidth: isSelected ? 2 : 1)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text("\(index + 1). \(scene.title)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(String(format: "%.1fs", Double(scene.durationFrames) / 60.0))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)

            // Right-edge resize handle
            Rectangle()
                .fill(Color.white.opacity(0.25))
                .frame(width: 7)
                .cornerRadius(3)
                .padding(.vertical, 6)
                .padding(.trailing, 2)
                .gesture(
                    DragGesture()
                        .onChanged { val in
                            let deltaFrames = Int(round(val.translation.width / max(0.1, pxPerFrame)))
                            let diff = deltaFrames - dragStartFrames
                            if diff != 0 {
                                dragStartFrames = deltaFrames
                                onResizeDelta(diff)
                            }
                        }
                        .onEnded { _ in
                            dragStartFrames = 0
                        }
                )
        }
        .frame(width: width, height: 58)
        .onTapGesture {
            onSelect()
        }
    }
}

private struct AudioBlockView: View {
    let track: AudioClip
    let peaks: [Float]
    let trackWidth: CGFloat
    let pxPerSecond: CGFloat
    let pxPerFrame: CGFloat
    let isSelected: Bool
    let onSelect: () -> Void
    let onMoveDeltaFrames: (Int) -> Void

    @State private var dragStartFrames: Int = 0

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(red: 0.08, green: 0.24, blue: 0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isSelected ? Color.white : Color.green.opacity(0.45), lineWidth: isSelected ? 2 : 1)
                )

            Canvas { ctx, size in
                guard !peaks.isEmpty else { return }
                let step = size.width / CGFloat(peaks.count)
                let midY = size.height / 2
                for (i, amp) in peaks.enumerated() {
                    let barH = max(2, CGFloat(amp) * (size.height - 10))
                    let rect = CGRect(x: CGFloat(i) * step, y: midY - barH / 2, width: max(1.5, step * 0.7), height: barH)
                    ctx.fill(Path(rect), with: .color(Color.green.opacity(0.85)))
                }

                for pauseSec in track.detectedPausesSec {
                    let px = CGFloat(pauseSec) * pxPerSecond
                    if px < size.width {
                        var path = Path()
                        path.move(to: CGPoint(x: px, y: 0))
                        path.addLine(to: CGPoint(x: px, y: size.height))
                        ctx.stroke(path, with: .color(Color.yellow.opacity(0.75)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                }
            }

            Text("\(track.name) (\(Int(track.volume * 100))%)")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: trackWidth, height: 46)
        .onTapGesture {
            onSelect()
        }
        .gesture(
            DragGesture()
                .onChanged { val in
                    let deltaFrames = Int(round(val.translation.width / max(0.1, pxPerFrame)))
                    let diff = deltaFrames - dragStartFrames
                    if diff != 0 {
                        dragStartFrames = deltaFrames
                        onMoveDeltaFrames(diff)
                    }
                }
                .onEnded { _ in
                    dragStartFrames = 0
                }
        )
    }
}
