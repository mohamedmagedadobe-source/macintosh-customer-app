import SwiftUI
#if os(macOS)
import AppKit
#endif

// MARK: - Customer signature pad (draw with finger / Apple Pencil / mouse)
// The signature PNG is stored on the Intake and included in the report.
// This is the legal protection for the exterior-condition record.

struct SignatureView: View {
    @Binding var signatureData: Data?
    @State private var lines: [[CGPoint]] = []
    @State private var currentLine: [CGPoint] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.gray.opacity(0.4), lineWidth: 1)
                    .background(Color.white.cornerRadius(12))
                Canvas { context, size in
                    for line in lines + [currentLine] {
                        guard line.count > 1 else { continue }
                        var path = Path()
                        path.move(to: line[0])
                        for p in line.dropFirst() { path.addLine(to: p) }
                        context.stroke(path, with: .color(.black), lineWidth: 2)
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in currentLine.append(v.location) }
                        .onEnded { _ in
                            if !currentLine.isEmpty { lines.append(currentLine) }
                            currentLine = []
                            signatureData = renderPNG()
                        }
                )
            }
            .frame(height: 160)
            HStack {
                Button("مسح التوقيع") { lines = []; currentLine = []; signatureData = nil }
                    .buttonStyle(.bordered)
                Spacer()
                Text(signatureData == nil ? "وقّع هنا" : "تم التوقيع")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func renderPNG() -> Data? {
        // Render the drawn lines to a real PNG via ImageRenderer (iOS 16+ / macOS 13+).
        guard !lines.isEmpty else { return nil }
        let snapshot = lines
        let view = SignaturePathView(lines: snapshot).frame(width: 600, height: 160)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        #if os(iOS)
        guard let uiImage = renderer.uiImage else { return nil }
        return uiImage.pngData()
        #elseif os(macOS)
        guard let nsImage = renderer.nsImage,
              let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        return png
        #else
        return nil
        #endif
    }
}

// The drawn path, re-rendered off-screen for the PNG export.
struct SignaturePathView: View {
    var lines: [[CGPoint]]
    var body: some View {
        ZStack {
            Color.white
            Canvas { context, _ in
                for line in lines where line.count > 1 {
                    var path = Path()
                    path.move(to: line[0])
                    for p in line.dropFirst() { path.addLine(to: p) }
                    context.stroke(path, with: .color(.black), lineWidth: 2)
                }
            }
        }
    }
}
