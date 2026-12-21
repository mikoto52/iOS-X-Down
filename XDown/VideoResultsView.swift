import AVFoundation
import SwiftUI

struct VideoResultsView: View {
    let videos: [VideoPreview]

    @State private var selectedVideo = 0
    @State private var isSaving = false
    @State private var progress: VideoDownloader.SaveProgress?
    @State private var result: Result<Int, Error>?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                thumbnails
                if let result {
                    status(result)
                }
            }
            .frame(maxWidth: 460)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(videos.count == 1 ? "영상 미리보기" : "영상 \(videos.count)개")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSaving)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                if isSaving {
                    saveProgress
                }
                Button(action: save) {
                    Label(
                        videos.count == 1 ? "사진 보관함에 저장" : "영상 모두 저장",
                        systemImage: "square.and.arrow.down"
                    )
                        .frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isSaving)
            }
            .frame(maxWidth: 460)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }

    @ViewBuilder
    private var thumbnails: some View {
        if videos.count == 1, let video = videos.first {
            VideoThumbnail(video: video)
        } else if !videos.isEmpty {
            Color.clear
                .aspectRatio(16 / 10, contentMode: .fit)
                .overlay {
                    TabView(selection: $selectedVideo) {
                        ForEach(videos.indices, id: \.self) { index in
                            VideoThumbnail(video: videos[index])
                                .accessibilityLabel("영상 \(index + 1) 썸네일")
                                .tag(index)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                }

            Text("\(selectedVideo + 1) / \(videos.count)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel("영상 \(videos.count)개 중 \(selectedVideo + 1)번째")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: selectedVideo = min(selectedVideo + 1, videos.count - 1)
                    case .decrement: selectedVideo = max(selectedVideo - 1, 0)
                    @unknown default: break
                    }
                }
        }
    }

    @ViewBuilder
    private var saveProgress: some View {
        switch progress {
        case .downloading(let index, let total, let fraction):
            let title = total == 1 ? "영상 다운로드 중" : "영상 \(index)/\(total) 다운로드 중"
            if let fraction {
                ProgressView(value: fraction) {
                    HStack {
                        Text(title)
                        Spacer()
                        Text(fraction, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                    }
                }
                .font(.subheadline)
            } else {
                ProgressView(title)
            }
        case .savingToPhotos:
            ProgressView("사진 보관함에 저장 중")
        case nil:
            ProgressView("사진 추가 권한 확인 중")
        }
    }

    private func status(_ result: Result<Int, Error>) -> some View {
        Group {
            switch result {
            case .success(let count):
                Label("영상 \(count)개를 저장했어요.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .failure(let error):
                Label(error.localizedDescription, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.red)
            }
        }
        .font(.subheadline)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        progress = nil
        result = nil

        Task {
            defer { isSaving = false }
            do {
                try await VideoDownloader.requestPhotoAccess()
                try await VideoDownloader.downloadAndSave(videos) { progress = $0 }
                result = .success(videos.count)
            } catch {
                result = .failure(error)
            }
        }
    }
}

private struct VideoThumbnail: View {
    let video: VideoPreview

    @State private var frame: UIImage?
    @State private var isLoadingFrame = true

    var body: some View {
        Color(uiColor: .secondarySystemGroupedBackground)
            .aspectRatio(16 / 10, contentMode: .fit)
            .overlay {
                if let thumbnail = video.thumbnailURL,
                   thumbnail.scheme == "https", thumbnail.host == "pbs.twimg.com" {
                    AsyncImage(url: thumbnail) { phase in
                        switch phase {
                        case .success(let image): image.resizable().scaledToFit()
                        case .failure: generatedFrame
                        default: ProgressView()
                        }
                    }
                } else {
                    generatedFrame
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel("영상 썸네일")
    }

    private var generatedFrame: some View {
        Group {
            if let frame {
                Image(uiImage: frame)
                    .resizable()
                    .scaledToFit()
            } else if isLoadingFrame {
                ProgressView()
            } else {
                Label("썸네일을 불러올 수 없어요", systemImage: "film")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .task {
            defer { isLoadingFrame = false }
            let asset = AVURLAsset(url: video.downloadURL)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 900, height: 900)
            if let image = try? await generator.image(at: .zero) {
                frame = UIImage(cgImage: image.image)
            }
        }
    }
}
