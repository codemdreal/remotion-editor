import SwiftUI
import WebKit
import SharedCore

public struct PlayerBridge: NSViewRepresentable {
    @ObservedObject var viewModel: EditorViewModel

    public func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel)
    }

    public func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        config.userContentController.add(context.coordinator, name: "remotionBridge")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        loadPlayerHTML(in: webView, coordinator: context.coordinator)
        return webView
    }

    public func updateNSView(_ webView: WKWebView, context: Context) {
        let coord = context.coordinator
        if coord.lastLoadedDirectory != viewModel.projectDirectory {
            coord.isPageReady = false
            loadPlayerHTML(in: webView, coordinator: coord)
            return
        }

        guard coord.isPageReady else { return }
        coord.syncAllState(to: webView)
    }

    private func loadPlayerHTML(in webView: WKWebView, coordinator: Coordinator) {
        let baseDir = viewModel.projectDirectory ?? EditorViewModel.defaultTemplateURL
        coordinator.lastLoadedDirectory = viewModel.projectDirectory
        let htmlURL = baseDir.appendingPathComponent("public/player.html")
        if FileManager.default.fileExists(atPath: htmlURL.path) {
            webView.loadFileURL(htmlURL, allowingReadAccessTo: baseDir)
        } else {
            let fallbackHTML = EditorViewModel.defaultTemplateURL.appendingPathComponent("public/player.html")
            webView.loadFileURL(fallbackHTML, allowingReadAccessTo: EditorViewModel.defaultTemplateURL)
        }
    }

    public final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var viewModel: EditorViewModel
        weak var webView: WKWebView?
        var lastLoadedDirectory: URL?
        var isPageReady: Bool = false
        var lastProjectRevision: Int = -1
        var lastIsPlaying: Bool = false
        var lastSeekFrame: Int = -1
        var lastToolMode: CanvasToolMode = .drag
        var lastClearSelectionTick: Int = 0

        init(viewModel: EditorViewModel) {
            self.viewModel = viewModel
        }

        public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isPageReady = true
            lastProjectRevision = -1
            lastSeekFrame = -1
            syncAllState(to: webView)
        }

        @MainActor
        func syncAllState(to webView: WKWebView) {
            if lastProjectRevision != viewModel.projectRevision {
                lastProjectRevision = viewModel.projectRevision
                if let data = try? JSONEncoder().encode(viewModel.project),
                   let jsonStr = String(data: data, encoding: .utf8) {
                    let escaped = jsonStr
                        .replacingOccurrences(of: "\\", with: "\\\\")
                        .replacingOccurrences(of: "'", with: "\\'")
                        .replacingOccurrences(of: "\n", with: "")
                    webView.evaluateJavaScript("window.updateProject && window.updateProject('\(escaped)');", completionHandler: nil)
                }
            }

            if lastIsPlaying != viewModel.isPlaying {
                lastIsPlaying = viewModel.isPlaying
                webView.evaluateJavaScript("window.setPlaying && window.setPlaying(\(viewModel.isPlaying ? "true" : "false"));", completionHandler: nil)
            }

            if lastToolMode != viewModel.canvasToolMode {
                lastToolMode = viewModel.canvasToolMode
                let modeStr = viewModel.canvasToolMode == .select ? "select" : "drag"
                webView.evaluateJavaScript("window.setInteractionMode && window.setInteractionMode('\(modeStr)');", completionHandler: nil)
            }

            if lastClearSelectionTick != viewModel.clearSelectionTick {
                lastClearSelectionTick = viewModel.clearSelectionTick
                webView.evaluateJavaScript("window.clearSelection && window.clearSelection();", completionHandler: nil)
            }

            if !viewModel.isPlaying && lastSeekFrame != viewModel.currentFrame {
                lastSeekFrame = viewModel.currentFrame
                webView.evaluateJavaScript("window.seekToFrame && window.seekToFrame(\(viewModel.currentFrame));", completionHandler: nil)
            }
        }

        public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }

            if type == "playerReady" {
                Task { @MainActor in
                    self.isPageReady = true
                    self.lastProjectRevision = -1
                    self.lastSeekFrame = -1
                    if let wv = self.webView {
                        self.syncAllState(to: wv)
                    }
                }
            } else if type == "frameUpdate", let frame = body["frame"] as? Int {
                Task { @MainActor in
                    if self.viewModel.isPlaying {
                        self.lastSeekFrame = frame
                        self.viewModel.currentFrame = frame
                    }
                }
            } else if type == "elementMoved",
                      let sceneIdStr = body["sceneId"] as? String,
                      !sceneIdStr.isEmpty,
                      let elementId = body["elementId"] as? String,
                      let x = body["x"] as? Double,
                      let y = body["y"] as? Double {
                Task { @MainActor in
                    self.viewModel.updateElementOffset(sceneId: sceneIdStr, elementId: elementId, x: x, y: y)
                }
            } else if type == "areaSelected",
                      let frame = body["frame"] as? Int,
                      let regionDict = body["region"] as? [String: Any] {
                let sceneId = (body["sceneId"] as? String) ?? ""
                let region = CanvasRect(
                    x: (regionDict["x"] as? Double) ?? 0,
                    y: (regionDict["y"] as? Double) ?? 0,
                    width: (regionDict["width"] as? Double) ?? 0,
                    height: (regionDict["height"] as? Double) ?? 0
                )
                let rawElements = (body["elements"] as? [[String: Any]]) ?? []
                let elements: [SelectedCanvasElement] = rawElements.compactMap { item in
                    guard let elId = item["elementId"] as? String else { return nil }
                    let text = (item["text"] as? String) ?? ""
                    let rDict = (item["rect"] as? [String: Any]) ?? [:]
                    let oDict = (item["offset"] as? [String: Any]) ?? [:]
                    return SelectedCanvasElement(
                        elementId: elId,
                        text: text,
                        rect: CanvasRect(
                            x: (rDict["x"] as? Double) ?? 0,
                            y: (rDict["y"] as? Double) ?? 0,
                            width: (rDict["width"] as? Double) ?? 0,
                            height: (rDict["height"] as? Double) ?? 0
                        ),
                        offset: ElementOffset(
                            x: (oDict["x"] as? Double) ?? 0,
                            y: (oDict["y"] as? Double) ?? 0
                        )
                    )
                }
                Task { @MainActor in
                    self.viewModel.setAreaSelection(frame: frame, sceneId: sceneId, region: region, elements: elements)
                }
            }
        }
    }
}
