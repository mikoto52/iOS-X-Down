import Foundation
import Photos

struct VideoPreview {
    let downloadURL: URL
    let thumbnailURL: URL?
}

enum VideoDownloader {
    enum SaveProgress {
        case downloading(index: Int, total: Int, fraction: Double?)
        case savingToPhotos
    }

    private static let session = URLSession(configuration: .ephemeral)

    private struct PostLink {
        let id: String
        let handle: String?
    }

    private static func postLink(from input: String) throws -> PostLink {
        let link = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = link.contains("://") ? link : "https://" + link

        guard let url = URLComponents(string: normalized),
              let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = url.host?.lowercased(),
              ["x.com", "twitter.com", "www.x.com", "www.twitter.com", "mobile.x.com", "mobile.twitter.com"].contains(host),
              url.user == nil, url.password == nil, url.port == nil else {
            throw DownloadError.invalidLink
        }

        let parts = url.path.split(separator: "/")
        let statusIndex = parts.starts(with: ["i", "web"]) ? 2 : 1
        guard parts.count > statusIndex + 1, parts[statusIndex] == "status" else {
            throw DownloadError.invalidLink
        }

        let id = String(parts[statusIndex + 1])
        guard id.range(of: #"^[0-9]{2,20}$"#, options: .regularExpression) != nil else {
            throw DownloadError.invalidLink
        }
        let account = String(parts[0])
        let handle = statusIndex == 1 && account.lowercased() != "i"
            && account.range(of: #"^[A-Za-z0-9_]{1,15}$"#, options: .regularExpression) != nil
            ? account : nil
        return PostLink(id: id, handle: handle)
    }

    static func previews(for input: String) async throws -> [VideoPreview] {
        let link = try postLink(from: input)
        let base = URL(string: "https://api.fxtwitter.com")!
        let post: Post
        do {
            post = try await fetchPost(at: base.appendingPathComponent("2/status").appendingPathComponent(link.id))
        } catch DownloadError.postUnavailable {
            guard let handle = link.handle else { throw DownloadError.postUnavailable }
            let endpoint = base.appendingPathComponent(handle)
                .appendingPathComponent("status")
                .appendingPathComponent(link.id)
            do {
                post = try await fetchPost(at: endpoint)
            } catch DownloadError.postUnavailable {
                // FxEmbed's direct-media endpoint can resolve videos independently of its JSON API.
                let direct = URL(string: "https://d.fxtwitter.com")!
                    .appendingPathComponent(handle)
                    .appendingPathComponent("status")
                    .appendingPathComponent(link.id)
                var request = URLRequest(url: direct)
                request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
                let (_, response) = try await network { try await session.bytes(for: request) }
                guard let http = response as? HTTPURLResponse else { throw DownloadError.lookupFailed }
                if http.statusCode == 429 { throw DownloadError.rateLimited }
                guard [200, 206].contains(http.statusCode), let url = http.url, isTwitterMP4(url),
                      isMP4ContentType(http.mimeType) else { throw DownloadError.postUnavailable }
                return [VideoPreview(downloadURL: url, thumbnailURL: nil)]
            }
        }

        guard post.id == link.id else { throw DownloadError.lookupFailed }
        let videos = post.media?.videos ?? []
        guard !videos.isEmpty else { throw DownloadError.noVideo }
        return try videos.map { video in
            guard let url = video.mp4URL else { throw DownloadError.noMP4 }
            return VideoPreview(downloadURL: url, thumbnailURL: video.thumbnailURL)
        }
    }

    private static func fetchPost(at endpoint: URL) async throws -> Post {
        let (data, response) = try await network { try await session.data(from: endpoint) }
        try checkPostStatus((response as? HTTPURLResponse)?.statusCode ?? 0)

        guard let payload = try? JSONDecoder().decode(PostResponse.self, from: data) else {
            throw DownloadError.lookupFailed
        }
        try checkPostStatus(payload.code)
        if let post = payload.status, post.type == "status" { return post }
        if let post = payload.tweet { return post }
        throw DownloadError.postUnavailable
    }

    static func requestPhotoAccess() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw DownloadError.photoAccess
        }
    }

    @MainActor
    static func downloadAndSave(
        _ videos: [VideoPreview],
        onProgress: @escaping @MainActor (SaveProgress) -> Void
    ) async throws {
        var files: [URL] = []
        defer {
            for file in files { try? FileManager.default.removeItem(at: file) }
        }

        for (offset, video) in videos.enumerated() {
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("mp4")
            files.append(file)
            let index = offset + 1
            let total = videos.count
            onProgress(.downloading(index: index, total: total, fraction: nil))

            try await withCheckedThrowingContinuation { continuation in
                let download = DownloadTransfer(
                    destination: file,
                    onProgress: { fraction in
                        onProgress(.downloading(index: index, total: total, fraction: fraction))
                    },
                    continuation: continuation
                )
                let transferSession = URLSession(
                    configuration: .ephemeral, delegate: download, delegateQueue: .main
                )
                transferSession.downloadTask(with: video.downloadURL).resume()
            }
        }

        onProgress(.savingToPhotos)
        let assets = files
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for file in assets {
                    PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: file, options: nil)
                }
            }
        } catch {
            throw DownloadError.saveFailed
        }
    }

    fileprivate static func validateDownload(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200, let finalURL = http.url, isTwitterMP4(finalURL),
              isMP4ContentType(http.mimeType) else {
            throw DownloadError.downloadFailed
        }
    }

    private static func network<Value>(_ operation: () async throws -> Value) async throws -> Value {
        do {
            return try await operation()
        } catch {
            throw DownloadError.network
        }
    }

    private static func checkPostStatus(_ code: Int) throws {
        switch code {
        case 200: return
        case 401, 403, 404, 410: throw DownloadError.postUnavailable
        case 429: throw DownloadError.rateLimited
        default: throw DownloadError.lookupFailed
        }
    }

    private static func isMP4ContentType(_ type: String?) -> Bool {
        type == "video/mp4" || type == "application/octet-stream"
    }

    private static func isTwitterMP4(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "video.twimg.com" && url.pathExtension.lowercased() == "mp4"
    }

    private struct PostResponse: Decodable {
        let code: Int
        let status: Post?
        let tweet: Post?
    }

    private struct Post: Decodable {
        let id: String?
        let type: String?
        let media: Media?
    }

    private struct Media: Decodable {
        let videos: [Video]?
    }

    private struct Video: Decodable {
        let url: URL?
        let formats: [Format]?
        let thumbnailURL: URL?

        enum CodingKeys: String, CodingKey {
            case url, formats
            case thumbnailURL = "thumbnail_url"
        }

        var mp4URL: URL? {
            let best = formats?
                .filter { $0.container == "mp4" && isTwitterMP4($0.url) }
                .max { ($0.bitrate ?? 0) < ($1.bitrate ?? 0) }
            if let best { return best.url }
            return url.flatMap { isTwitterMP4($0) ? $0 : nil }
        }
    }

    private struct Format: Decodable {
        let container: String?
        let bitrate: Double?
        let url: URL
    }
}

// Each transfer owns one session and delivers all delegate callbacks on the main queue.
private final class DownloadTransfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let onProgress: @MainActor (Double) -> Void
    private let continuation: CheckedContinuation<Void, Error>
    private var result: Result<Void, Error> = .failure(DownloadError.downloadFailed)

    init(
        destination: URL,
        onProgress: @escaping @MainActor (Double) -> Void,
        continuation: CheckedContinuation<Void, Error>
    ) {
        self.destination = destination
        self.onProgress = onProgress
        self.continuation = continuation
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        MainActor.assumeIsolated { onProgress(fraction) }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        result = Result {
            guard let response = downloadTask.response else { throw DownloadError.downloadFailed }
            try VideoDownloader.validateDownload(response)
            do {
                try FileManager.default.moveItem(at: location, to: destination)
            } catch {
                throw DownloadError.downloadFailed
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        if error != nil {
            continuation.resume(throwing: DownloadError.network)
        } else {
            continuation.resume(with: result)
        }
    }
}

private enum DownloadError: LocalizedError {
    case invalidLink, postUnavailable, rateLimited, lookupFailed, noVideo, noMP4
    case photoAccess, network, downloadFailed, saveFailed

    var errorDescription: String? {
        switch self {
        case .invalidLink: "X 또는 트위터의 게시글 링크를 입력해 주세요."
        case .postUnavailable: "게시글을 열 수 없어요. 공개 게시글 링크인지 확인해 주세요."
        case .rateLimited: "요청이 많아요. 잠시 후 다시 시도해 주세요."
        case .lookupFailed: "게시글 정보를 불러오지 못했어요. 잠시 후 다시 시도해 주세요."
        case .noVideo: "게시글에 첨부된 영상이 없어요."
        case .noMP4: "저장할 수 있는 MP4 영상 주소를 찾지 못했어요."
        case .photoAccess: "설정에서 X Downloader의 사진 추가 권한을 허용해 주세요."
        case .network: "연결에 문제가 생겼어요. 인터넷 연결을 확인해 주세요."
        case .downloadFailed: "영상 파일을 다운로드하지 못했어요."
        case .saveFailed: "사진 보관함에 영상을 저장하지 못했어요."
        }
    }
}
