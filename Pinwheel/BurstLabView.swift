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
            PhotoSorter.requestAccess { granted in
                hasAccess = granted
                if granted { lab.scanIfAuthorized() }
            }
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
    @State private var isSplitting = false

    var body: some View {
        let window = lab.window(for: candidate)
        let selected = lab.selectedAssets(in: candidate)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(selected.first?.creationDate.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Unknown date")
                    .font(.headline)
                Text("\(selected.count) photos over \(spanText(span(of: selected))) · max distance \(candidate.maxDistance, specifier: "%.2f")")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(window.visible, id: \.self) { index in
                        // A cut can go in any gap between two photos inside the batch
                        if isSplitting, index > window.lower, index <= window.upper {
                            splitMarker(before: index, enabled: window.split(before: index) != nil)
                        }
                        thumbnail(index, state: window.state(of: index), window: window)
                    }
                }
                .animation(.easeOut(duration: 0.15), value: window)
            }

            HStack {
                if isSplitting {
                    Button("Cancel") { isSplitting = false }
                    Spacer()
                    Text("Click a scissors line to split the batch there")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                } else {
                    Button("Make Burst from \(selected.count)") { lab.burstify(candidate) }
                        .buttonStyle(.borderedProminent)
                        .disabled(selected.count < 2)
                    Button("Split…", systemImage: "scissors") { isSplitting = true }
                        .disabled(window.lower == window.upper)
                    Button("Not a Burst") { lab.dismiss(candidate) }
                    Spacer()
                    Text("Tap photos to leave them out · tap the grey ones at either end to add them")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.45))
                }
            }
        }
        .padding(14)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func thumbnail(_ index: Int, state: BatchWindow.State, window: BatchWindow) -> some View {
        let asset = lab.library[index]
        Button { lab.tap(index, in: candidate) } label: {
            VStack(spacing: 4) {
                // Unselected photos stay recognizable; neighbors are a touch more muted
                AssetThumbnail(asset: asset, height: 130)
                    .saturation(state == .neighbor ? 0.55 : (state == .excluded ? 0.8 : 1))
                    .opacity(state == .included ? 1 : (state == .neighbor ? 0.68 : 0.75))
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: state == .included ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18))
                            .foregroundStyle(.white)
                            .background(Circle().fill(state == .included ? Color.accentColor : .black.opacity(0.3)))
                            .shadow(radius: 2)
                            .padding(6)
                    }
                // How far a neighbor sits from the batch, so big jumps are obvious
                Text(state == .neighbor ? neighborGap(index, window: window) : " ")
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(.white.opacity(0.5))
            }
        }
        .buttonStyle(.plain)
        .disabled(isSplitting)
        .help(state == .neighbor ? "Add to this batch" : (state == .included ? "Leave out" : "Put back"))
    }

    private func splitMarker(before index: Int, enabled: Bool) -> some View {
        Button {
            lab.split(candidate, before: index)
            isSplitting = false
        } label: {
            VStack(spacing: 6) {
                Rectangle()
                    .fill(Color.white.opacity(enabled ? 0.7 : 0.2))
                    .frame(width: 2)
                Image(systemName: "scissors")
                    .font(.system(size: 13, weight: .semibold))
                    .rotationEffect(.degrees(-90))
                Rectangle()
                    .fill(Color.white.opacity(enabled ? 0.7 : 0.2))
                    .frame(width: 2)
            }
            .frame(width: 26, height: 130)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundColor(.white.opacity(enabled ? 1 : 0.3))
        .disabled(!enabled)
        .help(enabled ? "Split here" : "Each side needs a selected photo")
    }

    private func neighborGap(_ index: Int, window: BatchWindow) -> String {
        let edge = index < window.lower ? window.lower : window.upper
        guard let a = lab.library[index].creationDate, let b = lab.library[edge].creationDate else { return "" }
        let seconds = a.timeIntervalSince(b)
        return (seconds < 0 ? "−" : "+") + durationText(abs(seconds))
    }

    private func span(of assets: [PHAsset]) -> TimeInterval {
        guard let first = assets.first?.creationDate, let last = assets.last?.creationDate else { return 0 }
        return last.timeIntervalSince(first)
    }

    private func spanText(_ seconds: TimeInterval) -> String { durationText(seconds) }

    private func durationText(_ seconds: TimeInterval) -> String {
        switch seconds {
        case ..<90:     return "\(Int(seconds.rounded()))s"
        case ..<5400:   return "\(Int((seconds / 60).rounded())) min"
        case ..<172800: return "\(Int((seconds / 3600).rounded())) hr"
        default:        return "\(Int((seconds / 86400).rounded())) days"
        }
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
