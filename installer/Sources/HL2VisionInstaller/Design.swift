import SwiftUI

enum VisionStyle {
    static let orange = Color(red: 1, green: 0.49, blue: 0.12)
    static let graphite = Color(red: 0.085, green: 0.094, blue: 0.103)
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"

    // The same three crops as the headset launcher, from the bundled project.
    static let covers: [NSImage] = {
        let path = "visionos/Assets.xcassets/HL2Artwork.imageset/art.png"
        let source = InstallerCore.payloadURL()?.appendingPathComponent(path)
        let local = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(path)
        guard let image = source.flatMap(NSImage.init(contentsOf:)) ?? NSImage(contentsOf: local),
              let atlas = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        return [126, 424, 722].compactMap { x in
            atlas.cropping(to: CGRect(x: x, y: 239, width: 271, height: 271))
                .map { NSImage(cgImage: $0, size: NSSize(width: 271, height: 271)) }
        }
    }()
}

struct ChapterRail: View {
    let screen: Screen
    private var index: Int { screen == .setup ? 0 : screen == .install ? 1 : 2 }
    private let titles = ["System check", "Build & install", "Finish"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                if VisionStyle.covers.indices.contains(index) {
                    Image(nsImage: VisionStyle.covers[index]).resizable().scaledToFill()
                        .frame(width: 278, height: 324).clipped()
                }
                LinearGradient(stops: [.init(color: .black.opacity(0.36), location: 0),
                                       .init(color: .clear, location: 0.34),
                                       .init(color: VisionStyle.graphite, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 6) {
                    Text("HALF-LIFE ²").font(.system(size: 26, weight: .medium)).tracking(4)
                    Text("V I S I O N").font(.system(size: 15, weight: .bold)).tracking(4)
                        .foregroundStyle(VisionStyle.orange)
                }.padding(.leading, 26).padding(.bottom, 11)
            }.frame(width: 278, height: 324)
            .overlay(alignment: .topLeading) {
                ZStack {
                    Circle().strokeBorder(lineWidth: 2.5)
                    Text("λ").font(.system(size: 28, weight: .bold)).rotationEffect(.degrees(12))
                }.frame(width: 39, height: 39)
                    .overlay(alignment: .topTrailing) {
                        Text("2").font(.system(size: 14, weight: .bold)).offset(x: 7, y: -5)
                    }.foregroundStyle(VisionStyle.orange).shadow(radius: 4).padding(24)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(titles.indices, id: \.self) { step in
                    HStack(spacing: 14) {
                        ZStack {
                            Circle().fill(step == index ? VisionStyle.orange : .clear)
                            Circle().strokeBorder(step <= index ? VisionStyle.orange : .white.opacity(0.24))
                            if step < index {
                                Image(systemName: "checkmark").foregroundStyle(VisionStyle.orange)
                            } else {
                                Text("0\(step + 1)").font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(step == index ? .black : .secondary)
                            }
                        }.frame(width: 30, height: 30)
                        Text(titles[step]).font(.system(size: 14, weight: .medium))
                            .foregroundStyle(step == index ? .primary : .secondary)
                    }
                    if step < 2 {
                        Rectangle().fill(step < index ? VisionStyle.orange : .white.opacity(0.17))
                            .frame(width: 1, height: 22).padding(.leading, 15)
                    }
                }
            }.padding(.leading, 28)
            Spacer()
            HStack {
                Text("KLEPTON").tracking(2)
                Spacer()
                Text("v" + VisionStyle.version)
            }.font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary).padding(28)
        }
        .frame(width: 278, height: 638)
        .background(VisionStyle.graphite)
        .accessibilityElement(children: .combine)
    }
}

struct InstallAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
            Image(systemName: "arrow.right")
        }.font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 22).frame(height: 40)
            .foregroundStyle(enabled ? .black : Color.white.opacity(0.48))
            .background(enabled ? VisionStyle.orange : Color.white.opacity(0.1),
                        in: RoundedRectangle(cornerRadius: 9))
            .opacity(configuration.isPressed ? 0.74 : 1)
            .contentShape(Rectangle())
    }
}

struct HeaderView: View {
    @EnvironmentObject var model: InstallerModel
    var body: some View {
        let setup = model.screen == .setup
        let count = [model.diskOK, model.xcodeState == .ok, model.sdkVersion != nil,
                     model.selectedTeam != nil, model.headsetState == .ok].filter { $0 }.count
        HStack {
            VStack(alignment: .leading, spacing: 7) {
                Text(setup ? "System check" : model.isInstalling ? "Installing" : "Confirm installation")
                    .font(.system(size: 25, weight: .bold))
                Text(setup ? "Build on this Mac and install on Apple Vision Pro." : "Half-Life 2 Vision  ·  visionOS")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
            }
            Spacer()
            if setup {
                VStack(alignment: .trailing, spacing: 7) {
                    Text("\(count) of 5 ready").monospacedDigit().font(.callout)
                    HStack(spacing: 4) {
                        ForEach(0..<5) { n in
                            Capsule().fill(n < count ? VisionStyle.orange : .white.opacity(0.13))
                                .frame(width: 16, height: 4)
                        }
                    }
                }
            }
        }
    }
}
