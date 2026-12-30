import SwiftUI
import SharedCore
import UniformTypeIdentifiers

public struct AssetSidebarView: View {
    @ObservedObject var viewModel: EditorViewModel
    @State private var showAudioImporter = false
    @State private var showSampleImporter = false
    @State private var showAssetImporter = false
    @State private var assetDropTargeted = false
    @State private var audioDropTargeted = false
    @State private var replaceAudioTrackId: String?

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Label("Project Assets", systemImage: "folder.fill")
                    .font(.headline)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. Sample Folder (Strictly isolated to this project)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("SAMPLE (STYLE COMES FROM HERE)")
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                showSampleImporter = true
                            } label: {
                                Label("Add", systemImage: "plus.circle")
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                            .help("Import a reference sample video into this project's sample/ folder")
                        }
                        .padding(.horizontal, 12)

                        if viewModel.sampleFiles.isEmpty {
                            Button {
                                showSampleImporter = true
                            } label: {
                                Label("Add Sample Video...", systemImage: "video.badge.plus")
                                    .font(.caption)
                                    .frame(maxWidth: .infinity)
                            }
                            .controlSize(.small)
                            .padding(.horizontal, 12)
                        } else {
                            ForEach(viewModel.sampleFiles, id: \.path) { fileURL in
                                HStack(spacing: 8) {
                                    Image(systemName: "film.fill")
                                        .foregroundStyle(.blue)
                                    Text(fileURL.lastPathComponent)
                                        .font(.caption.bold())
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    Divider()


                    Divider()

                    // Assets to USE in the video (logo replaces sample logo)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("ASSETS (USE IN VIDEO)")
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button { viewModel.copyAssetsFolderPath() } label: {
                                Image(systemName: "doc.on.doc").font(.caption)
                            }
                            .buttonStyle(.plain)
                            .help("Copy assets/ folder path")
                            Button { viewModel.openAssetsFolder() } label: {
                                Image(systemName: "folder").font(.caption)
                            }
                            .buttonStyle(.plain)
                            .help("Open assets/ folder")
                            Button { showAssetImporter = true } label: {
                                Label("Add", systemImage: "plus.circle").font(.caption)
                            }
                            .buttonStyle(.plain)
                            .help("Add logo/image/clip to assets/")
                        }
                        .padding(.horizontal, 12)

                        Text("Style follows the sample video; assets come from here. Drop your logo (logo.svg/png), images or clips — logo replaces the sample video's logo.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 12)

                        if viewModel.assetFiles.isEmpty {
                            Text("No assets yet — drag files here or click Add.")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 12)
                        } else {
                            ForEach(viewModel.assetFiles, id: \.name) { asset in
                                HStack(spacing: 8) {
                                    Image(systemName: asset.kind == .logo ? "seal.fill" : asset.kind == .video ? "film" : asset.kind == .audio ? "waveform" : "photo")
                                        .foregroundStyle(asset.kind == .logo ? .green : .secondary)
                                    Text(asset.name)
                                        .font(.caption.bold())
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    if asset.kind == .logo {
                                        Text("LOGO").font(.caption2.bold()).foregroundStyle(.green)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    .background(assetDropTargeted ? Color.green.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    .onDrop(of: [.fileURL], isTargeted: $assetDropTargeted) { providers in
                        for provider in providers {
                            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                                if let url {
                                    DispatchQueue.main.async { viewModel.importAssetFile(from: url) }
                                }
                            }
                        }
                        return true
                    }

                    Divider()

                    // 2. Voice & Audio Layers
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("VOICE & AUDIO LAYERS")
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                showAudioImporter = true
                            } label: {
                                Label("Add", systemImage: "plus.circle")
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                            .help("Add generated voiceover/audio — copied into audio/. Or drag an audio file here.")
                        }
                        .padding(.horizontal, 12)

                        if viewModel.project.audioTracks.isEmpty {
                            Button {
                                showAudioImporter = true
                            } label: {
                                Label("Add Audio (mp3/wav/m4a)...", systemImage: "waveform.badge.plus")
                                    .font(.caption)
                                    .frame(maxWidth: .infinity)
                            }
                            .controlSize(.small)
                            .padding(.horizontal, 12)
                        } else {
                            ForEach(Array(viewModel.project.audioTracks.enumerated()), id: \.element.id) { idx, track in
                                HStack(spacing: 8) {
                                    Image(systemName: "waveform")
                                        .foregroundStyle(viewModel.selectedAudioId == track.id ? .green : .secondary)
                                    VStack(alignment: .leading) {
                                        Text("A\(idx + 1): \(track.name)")
                                            .font(.caption.bold())
                                            .lineLimit(1)
                                        Text("\(Int(track.volume * 100))% vol • \(track.detectedPausesSec.count) pauses")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button {
                                        replaceAudioTrackId = track.id
                                        showAudioImporter = true
                                    } label: {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Replace this audio file")
                                    Button(role: .destructive) {
                                        viewModel.removeAudioTrack(id: track.id)
                                    } label: {
                                        Label("Remove", systemImage: "trash")
                                            .font(.caption.bold())
                                            .foregroundStyle(.red)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .help("Remove this audio (deletes the file from audio/)")
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    viewModel.selectedAudioId = track.id
                                }
                            }
                        }
                    }

                    .padding(.vertical, 6)
                    .background(audioDropTargeted ? Color.green.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    .onDrop(of: [.fileURL], isTargeted: $audioDropTargeted) { providers in
                        for provider in providers {
                            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                                if let url {
                                    DispatchQueue.main.async { viewModel.importAudio(from: url) }
                                }
                            }
                        }
                        return true
                    }

                    Divider()

                    // 3. Project Scenes Outline
                    VStack(alignment: .leading, spacing: 6) {
                        Text("PROJECT SCENES (\(viewModel.project.scenes.count))")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)

                        if viewModel.project.scenes.isEmpty {
                            Text("No scenes yet. Add a sample video & prompt Antigravity with @AGENTS.md.")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 12)
                        } else {
                            ForEach(Array(viewModel.project.scenes.enumerated()), id: \.element.id) { idx, scene in
                                Button {
                                    viewModel.selectedSceneId = scene.id
                                    viewModel.currentFrame = viewModel.project.sceneStartFrame(at: idx)
                                } label: {
                                    HStack(spacing: 8) {
                                        Circle()
                                            .fill(viewModel.selectedSceneId == scene.id ? Color.green : Color.secondary.opacity(0.5))
                                            .frame(width: 8, height: 8)
                                        Text("\(idx + 1). \(scene.title)")
                                            .font(.system(size: 12, weight: viewModel.selectedSceneId == scene.id ? .bold : .medium))
                                            .lineLimit(1)
                                        Spacer()
                                        Text(String(format: "%.1fs", Double(scene.durationFrames) / Double(max(1, viewModel.project.composition.fps))))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(viewModel.selectedSceneId == scene.id ? Color.green.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .frame(minWidth: 200, idealWidth: 255, maxWidth: 290)
        .background(Color(nsColor: .windowBackgroundColor))
        .fileImporter(
            isPresented: $showAudioImporter,
            allowedContentTypes: [.audio, .wav, .mp3, .mpeg4Audio],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                viewModel.importAudio(from: url, replacingTrackId: replaceAudioTrackId)
            }
            replaceAudioTrackId = nil
        }
        .fileImporter(
            isPresented: $showAssetImporter,
            allowedContentTypes: [.image, .movie, .audio, .data],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                urls.forEach { viewModel.importAssetFile(from: $0) }
            }
        }
        .fileImporter(
            isPresented: $showSampleImporter,
            allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie, .image],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                viewModel.importSampleFile(from: url)
            }
        }
    }
}
