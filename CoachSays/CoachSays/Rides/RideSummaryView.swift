import SwiftUI
import UniformTypeIdentifiers
import WorkoutCore
#if os(iOS)
import Photos
#endif

/// After a ride (and from Rides ▸ Share Summary): the summary card, with
/// Share (Strava, Messages…) and a save button: Save to Photos on iPad and
/// iPhone (Save to Files… beside it), Save Image… (a PNG on disk) on the Mac.
struct RideSummaryView: View {
    let ride: Ride
    let samples: [RideSample]
    /// Nil hides the Done button (when shown in a sheet with its own).
    var onDone: (() -> Void)?

    @State private var png: Data?
    @State private var image: Image?
    @State private var exporting = false
    @State private var saveResult: String?
    @State private var savingToPhotos = false
    @State private var aiSummary: String?
    @State private var writingSummary = false
    @Environment(RideStore.self) private var rideStore: RideStore?
    @Environment(CoachAIStore.self) private var coachAI: CoachAIStore?

    /// The ride with its AI summary once Claude has written it.
    private var shown: Ride {
        var r = ride
        if let aiSummary { r.aiSummary = aiSummary }
        return r
    }

    var body: some View {
        VStack(spacing: 18) {
            GeometryReader { geo in
                let s = min(geo.size.width / RideSummaryCard.size.width, geo.size.height / RideSummaryCard.size.height, 1.4)
                RideSummaryCard(ride: shown, samples: samples)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .scaleEffect(s)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
                    .accessibilityElement(children: .combine)
            }
            if writingSummary {
                Label("Writing the AI summary…", systemImage: "sparkles")
                    .font(.footnote).foregroundStyle(.secondary)
            } else if let saveResult {
                Text(saveResult).font(.footnote).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                #if os(iOS)
                Button { Task { await saveToPhotos() } } label: {
                    Label("Save to Photos", systemImage: "photo.badge.plus")
                        .frame(minWidth: 150, minHeight: 34)
                }
                .buttonStyle(.bordered)
                .disabled(png == nil || savingToPhotos)
                Button { exporting = true } label: {
                    Label("Save to Files…", systemImage: "folder")
                        .frame(minHeight: 34)
                }
                .buttonStyle(.bordered)
                .disabled(png == nil)
                #else
                Button { exporting = true } label: {
                    Label("Save Image…", systemImage: "square.and.arrow.down")
                        .frame(minWidth: 150, minHeight: 34)
                }
                .buttonStyle(.bordered)
                .disabled(png == nil)
                #endif
                if let image {
                    ShareLink(item: image, preview: SharePreview(ride.name, image: image)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .frame(minWidth: 150, minHeight: 34)
                    }
                    .buttonStyle(.bordered)
                }
                if let onDone {
                    Button(action: onDone) {
                        Text("Done").font(.headline)
                            .frame(minWidth: 150, minHeight: 34)
                            .foregroundStyle(Color.brandBlack)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.brandYellow)
                }
            }
            .controlSize(.large)
        }
        .padding(24)
        .fileExporter(isPresented: $exporting, document: PNGDocument(data: png ?? Data()),
                      contentType: .png, defaultFilename: RideSummaryCard.filename(ride)) { result in
            switch result {
            case .success(let url): saveResult = "Saved \(url.lastPathComponent)"
            case .failure(let error): saveResult = "Couldn't save: \(error.localizedDescription)"
            }
        }
        .task {
            render()
            guard ride.aiSummary == nil, let rideStore, let coachAI, coachAI.hasKey else { return }
            writingSummary = true
            aiSummary = await rideStore.aiSummary(for: ride, samples: samples, coachAI: coachAI)
            writingSummary = false
            if aiSummary != nil { render() }
        }
    }

    private func render() {
        png = RideSummaryCard.pngData(ride: shown, samples: samples)
        if let cg = RideSummaryCard.cgImage(ride: shown, samples: samples) {
            image = Image(decorative: cg, scale: 1)
        }
    }
}

#if os(iOS)
extension RideSummaryView {
    /// Adds the card to the photo library (add-only permission).
    private func saveToPhotos() async {
        guard let png else { return }
        savingToPhotos = true
        defer { savingToPhotos = false }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            saveResult = "Coach Says can't add to Photos. Allow it in Settings ▸ Privacy & Security ▸ Photos."
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
            }
            saveResult = "Saved to Photos."
        } catch {
            saveResult = "Couldn't save to Photos: \(error.localizedDescription)"
        }
    }
}
#endif

/// The PNG for `fileExporter`.
struct PNGDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.png]
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
