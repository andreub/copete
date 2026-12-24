import AppKit
import CopeteCore
import QuickLookUI
import SwiftUI

/// Shows the selected clip in full, beside the panel.
struct PreviewView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let clip = model.selectedClip {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(clip.title).font(.headline).lineLimit(1).foregroundStyle(model.theme.heading)
                        Text(details(clip)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    // The whole preview takes the click: see ClickPanel.
                    Label(tr("Click to edit", "Clic para editar"), systemImage: "pencil")
                        .font(.caption)
                        .foregroundStyle(model.theme.accent)
                        .fixedSize()
                }
                .padding(12)
                ThemeDivider(theme: model.theme)
                content(clip)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(clip.id)
            }
        }
        .frame(width: PanelController.previewSize.width, height: PanelController.previewSize.height)
        .background(model.theme.background)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(model.theme.border))
        .foregroundStyle(model.theme.text, model.theme.mutedText)
    }

    @ViewBuilder private func content(_ clip: Clip) -> some View {
        if clip.files.count == 1 {
            FilePreview(path: clip.files[0])
        } else if clip.imageSize != nil {
            ImagePreview(model: model, clip: clip).padding(12)
        } else {
            FullText(text: clip.text, color: NSColor(model.theme.text))
        }
    }

    private func details(_ clip: Clip) -> String {
        let size: String? = if let size = clip.imageSize {
            "\(size.width) × \(size.height)"
        } else if clip.files.isEmpty {
            tr("\(clip.text.count) characters", "\(clip.text.count) caracteres")
        } else { nil }
        return [clip.sourceName, clip.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Language.locale)), size]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// Loads the full image once, not on every redraw.
private struct ImagePreview: View {
    let model: AppModel
    let clip: Clip
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFit() } else { Color.clear }
        }
        .onAppear { image = model.fullImage(of: clip) }
    }
}

/// The system Quick Look, for any file it supports.
private struct FilePreview: NSViewRepresentable {
    let path: String

    func makeNSView(context: Context) -> NSView {
        guard let view = QLPreviewView(frame: .zero, style: .compact) else { return NSView() }
        view.previewItem = URL(filePath: path) as NSURL
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// NSTextView stays fast with long texts, unlike Text.
private struct FullText: NSViewRepresentable {
    let text: String
    let color: NSColor

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        if let view = scroll.documentView as? NSTextView {
            view.string = text
            view.isEditable = false
            view.isSelectable = false
            view.drawsBackground = false
            view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            view.textColor = color
            view.textContainerInset = NSSize(width: 8, height: 10)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {}
}
