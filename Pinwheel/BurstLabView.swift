import SwiftUI
import Photos

// MARK: - Burst Lab View

/// The Bursts tab: scan for photo sets that look like unmarked bursts and
/// try turning a set into a real Photos burst.
struct BurstLabView: View {
    let lab: BurstLab
    @State private var hasAccess: Bool? = nil

    private let gapChoices: [(label: String, seconds: TimeInterval)] = [
        ("10 sec", 10), ("30 sec", 30), ("1 min", 60), ("5 min", 300),
    ]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                header

                if !lab.trials.isEmpty {
                    sectionTitle("Experiments")
                    ForEach(lab.trials) { trial in
                        TrialCard(trial: trial, lab: lab)
                    }
                }

                if lab.hasScanned || lab.isScanning {
                    let candidates = lab.candidates
                    sectionTitle(candidates.isEmpty && !lab.isScanning
                                 ? "No candidates found"
                                 : "Candidates (\(candidates.count))")
                    ForEach(candidates) { candidate in
                        CandidateCard(candidate: candidate, lab: lab)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
            .frame(maxWidth: 960)
            .frame(maxWidth: .infinity)
        }
        .foregroundColor(.white)
        .onAppear {
            PhotoSorter.requestAccess { hasAccess = $0 }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Burst Lab")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text("EXPERIMENT")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.85), in: Capsule())
            }
            Text("Finds photos taken close together that look alike. \"Make Burst\" imports copies sharing one burst ID into the “\(BurstLab.albumTitle)” album, then checks whether Photos stacks them. Your originals aren't changed.")
                .font(.callout)
                .foregroundColor(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)

            if hasAccess == false {
                Text("Pinwheel needs access to your photo library to scan.")
                    .foregroundColor(.orange)
            }

            HStack(spacing: 16) {
                Picker("Taken within", selection: Binding(get: { lab.maxGap }, set: { lab.maxGap = $0 })) {
                    ForEach(gapChoices, id: \.seconds) { Text($0.label).tag($0.seconds) }
                }
                .fixedSize()
                .disabled(lab.isScanning)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Similarity cutoff \(lab.threshold, specifier: "%.2f")")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                    Slider(value: Binding(get: { lab.threshold }, set: { lab.threshold = $0 }), in: 0.2...1.2)
                        .frame(maxWidth: 220)
                }
                .help("Lower is stricter: neighbors must look more alike to stay in one set")

                Spacer(minLength: 0)

                if lab.isScanning {
                    Button("Stop") { lab.cancelScan() }
                } else {
                    Button(lab.hasScanned ? "Rescan" : "Scan Library") { lab.scan() }
                        .buttonStyle(.borderedProminent)
                        .disabled(hasAccess != true)
                }
            }

            if lab.isScanning {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: Double(lab.photosChecked), total: Double(max(lab.photosToCheck, 1)))
                    Text("Comparing photos: \(lab.photosChecked) of \(lab.photosToCheck)")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                        .monospacedDigit()
                }
            }
        }
        .padding(18)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundColor(.white.opacity(0.6))
            .textCase(.uppercase)
            .padding(.top, 6)
    }
}

// MARK: - Candidate Card

private struct CandidateCard: View {
    let candidate: BurstCandidate
    let lab: BurstLab

    var body: some View {
        let selected = lab.selectedAssets(in: candidate).count
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(candidate.start.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Unknown date")
                    .font(.headline)
                Text("\(candidate.assets.count) photos over \(spanText(candidate.span)) · max distance \(candidate.maxDistance, specifier: "%.2f")")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(candidate.assets, id: \.localIdentifier) { asset in
                        let included = lab.isIncluded(asset, in: candidate)
                        Button { lab.toggle(asset, in: candidate) } label: {
                            AssetThumbnail(asset: asset, height: 130)
                                .opacity(included ? 1 : 0.35)
                                .overlay(alignment: .topTrailing) {
                                    Image(systemName: included ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 18))
                                        .foregroundStyle(.white, included ? Color.accentColor : .clear)
                                        .shadow(radius: 2)
                                        .padding(6)
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack {
                Button("Make Burst from \(selected)") { lab.burstify(candidate) }
                    .buttonStyle(.borderedProminent)
                    .disabled(selected < 2)
                Button("Not a Burst") { lab.dismiss(candidate) }
                Spacer()
                Text("Tap photos to leave them out")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.45))
            }
        }
        .padding(14)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
    }

    private func spanText(_ seconds: TimeInterval) -> String {
        seconds < 90 ? "\(Int(seconds.rounded()))s" : "\(Int((seconds / 60).rounded())) min"
    }
}

// MARK: - Trial Card

private struct TrialCard: View {
    let trial: BurstTrial
    let lab: BurstLab

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(trial.assets, id: \.localIdentifier) { AssetThumbnail(asset: $0, height: 70) }
                }
            }

            switch trial.status {
            case .working(let message):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(message).font(.callout)
                }
            case .failed(let message):
                Label(message, systemImage: "xmark.octagon.fill")
                    .foregroundColor(.red)
            case .done(let report):
                results(report)
            }
        }
        .padding(14)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func results(_ report: BurstReport) -> some View {
        let total = trial.assets.count
        VStack(alignment: .leading, spacing: 5) {
            Label(report.worked ? "Photos stacked them as one burst" : "Photos didn't stack them as a burst",
                  systemImage: report.worked ? "checkmark.seal.fill" : "questionmark.diamond.fill")
                .font(.headline)
                .foregroundColor(report.worked ? .green : .orange)
            step("Exported originals", "\(report.exported) of \(total)", ok: report.exported == total)
            step("Burst ID written and read back", "\(report.idWritten) of \(report.exported)",
                 ok: report.idWritten == report.exported)
            step("Already had an iPhone maker note", "\(report.hadAppleMakerNote) of \(report.exported)", ok: nil)
            step("Written without re-encoding", "\(report.lossless) of \(report.exported)", ok: nil)
            if report.hadAuxiliaryData > 0 {
                step("HDR / depth data kept (\(report.auxiliaryKinds.sorted().joined(separator: ", ")))",
                     "\(report.keptAuxiliaryData) of \(report.hadAuxiliaryData)",
                     ok: report.keptAuxiliaryData == report.hadAuxiliaryData)
            }
            if report.edited > 0 {
                step("Edits carried over (\(report.editsMode?.rawValue ?? "not imported"))",
                     "\(report.copiesWithEdits) of \(report.edited)", ok: report.editsCarried)
            }
            step("Imported into “\(BurstLab.albumTitle)”", "\(report.importedIDs.count)",
                 ok: report.importedIDs.count == report.exported)
            step("Copies Photos reports as a burst", "\(report.recognized) of \(report.importedIDs.count)",
                 ok: report.worked)
            if report.photosBurstIDs.count > 1 {
                step("Distinct burst IDs Photos sees", "\(report.photosBurstIDs.count)", ok: false)
            }
            if !report.makerNoteKeys.isEmpty {
                Text("Original maker note keys: \(report.makerNoteKeys.joined(separator: ", "))")
                    .font(.caption.monospaced())
                    .foregroundColor(.white.opacity(0.5))
            }
            ForEach(report.notes, id: \.self) { note in
                Text(note).font(.caption).foregroundColor(.white.opacity(0.6))
            }
        }

        HStack {
            Button("Check Again") { lab.recheck(trial) }
                .disabled(report.copiesDeleted)
            Button(report.originalsMoved ? "Originals in ForDeletion" : "Move Originals to ForDeletion") {
                lab.moveOriginalsToForDeletion(trial)
            }
            .disabled(report.originalsMoved || report.copiesDeleted)
            Button(report.copiesDeleted ? "Copies Deleted" : "Delete Test Copies", role: .destructive) {
                lab.deleteCopies(trial)
            }
            .disabled(report.copiesDeleted)
        }
    }

    private func step(_ title: String, _ value: String, ok: Bool?) -> some View {
        HStack(spacing: 6) {
            Image(systemName: ok == nil ? "info.circle" : (ok! ? "checkmark.circle.fill" : "xmark.circle.fill"))
                .foregroundColor(ok == nil ? .white.opacity(0.5) : (ok! ? .green : .orange))
            Text(title)
            Spacer()
            Text(value).monospacedDigit().foregroundColor(.white.opacity(0.7))
        }
        .font(.callout)
        .frame(maxWidth: 420)
    }
}

// MARK: - Asset Thumbnail

struct AssetThumbnail: View {
    let asset: PHAsset
    let height: CGFloat
    @State private var image: PlatformImage? = nil

    private var width: CGFloat {
        guard asset.pixelHeight > 0 else { return height }
        let aspect = CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight)
        return height * min(max(aspect, 0.5), 1.8)
    }

    var body: some View {
        ZStack {
            Color.white.opacity(0.08)
            if let image {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: asset.localIdentifier) {
            image = await PhotoThumbnails.load(asset, side: height * 2)
        }
    }
}
