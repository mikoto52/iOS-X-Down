import SwiftUI

@main
struct XDownApp: App {
    var body: some Scene {
        WindowGroup {
            DownloadView()
        }
    }
}

struct DownloadView: View {
    @State private var link = ""
    @State private var isLookingUp = false
    @State private var lookupError: String?
    @State private var videos: [VideoPreview] = []
    @State private var showsResults = false
    @FocusState private var linkFocused: Bool

    var body: some View {
        NavigationStack {
            form
                .navigationDestination(isPresented: $showsResults) {
                    VideoResultsView(videos: videos)
                }
        }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 56, height: 56)
                    .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 17))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 8) {
                    Text("X Downloader").font(.largeTitle.bold())
                    Text("공개 X 게시글에 첨부된 영상을 사진 보관함에 저장하세요.")
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("게시글 링크").font(.subheadline.weight(.semibold))

                    TextField("https://x.com/…/status/…", text: $link)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($linkFocused)
                        .submitLabel(.go)
                        .onSubmit(lookUp)
                        .padding(14)
                        .background(.background, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("게시글 링크")

                    HStack {
                        Spacer()
                        PasteButton(payloadType: String.self) { items in
                            guard let first = items.first else { return }
                            link = first
                        }
                        .labelStyle(.titleOnly)
                    }
                }
                .disabled(isLookingUp)

                Button(action: lookUp) {
                    HStack {
                        if isLookingUp {
                            ProgressView().tint(.white)
                            Text("게시글 확인 중")
                        } else {
                            Label("영상 조회", systemImage: "magnifyingglass")
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isLookingUp || link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if let lookupError {
                    Label(lookupError, systemImage: "exclamationmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }

                Text("영상 조회에 FxTwitter를 사용합니다.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: 460, alignment: .leading)
            .padding(24)
            .padding(.top, 32)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .onChange(of: link) { _, _ in lookupError = nil }
    }

    private func lookUp() {
        let input = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isLookingUp, !input.isEmpty else { return }
        linkFocused = false
        lookupError = nil
        isLookingUp = true

        Task {
            defer { isLookingUp = false }
            do {
                videos = try await VideoDownloader.previews(for: input)
                showsResults = true
            } catch {
                lookupError = error.localizedDescription
            }
        }
    }
}
