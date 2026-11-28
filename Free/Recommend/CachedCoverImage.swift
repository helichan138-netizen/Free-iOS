// CachedCoverImage.swift —— 带 Referer + 磁盘缓存的封面图。
// 2026-11-23（用户报电影封面加载很慢）：豆瓣图床 img*.doubanio.com
// 不带 Referer 直接回 418（反爬），AsyncImage 不发 Referer，封面要么
// 失败要么拖很久。改走 URLSession 自带 Referer 下载，并落磁盘缓存，
// 第二次打开直接读缓存，不再走网络。
import SwiftUI

/// 磁盘缓存：Caches/recommend-covers/<url hash>，内存里再挂一层 NSCache。
/// News 缩略图也走同一套（原来用裸 AsyncImage，行滚出滚回就重下）。
/// 注意：fetch 的缓存命中在调用线程直接回（调用方都在主线程），
/// 下载完成才切回主线程。
enum CoverImageCache {
    static let memory = NSCache<NSString, UIImage>()
    static let dir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let d = base.appendingPathComponent("recommend-covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    static func fileURL(for urlString: String) -> URL {
        let h = abs(urlString.hashValue)
        return dir.appendingPathComponent("\(h)")
    }

    static func load(urlString: String) -> UIImage? {
        if let img = memory.object(forKey: urlString as NSString) { return img }
        let f = fileURL(for: urlString)
        guard let data = try? Data(contentsOf: f), let img = UIImage(data: data) else { return nil }
        memory.setObject(img, forKey: urlString as NSString)
        return img
    }

    static func save(_ image: UIImage, urlString: String) {
        memory.setObject(image, forKey: urlString as NSString)
        let f = fileURL(for: urlString)
        if let data = image.jpegData(compressionQuality: 0.9) {
            try? data.write(to: f, options: .atomic)
        }
    }

    /// 取一张图：先读内存/磁盘缓存，没有就下载（带 UA，豆瓣带 Referer），
    /// 下载完写缓存；命中缓存直接回图，下载失败回 nil。
    static func fetch(urlString: String, completion: @escaping (UIImage?) -> Void) {
        if let cached = load(urlString: urlString) {
            completion(cached)
            return
        }
        guard let url = URL(string: urlString) else { completion(nil); return }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        // 豆瓣图床必须带 Referer，不然回 418；别的图床带了也无害。
        if urlString.contains("doubanio.com") {
            req.setValue("https://movie.douban.com/", forHTTPHeaderField: "Referer")
        }
        URLSession.shared.dataTask(with: req) { data, response, _ in
            guard let data = data,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let img = UIImage(data: data) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            save(img, urlString: urlString)
            DispatchQueue.main.async { completion(img) }
        }.resume()
    }
}

/// 封面图：先读缓存，没有就下载（豆瓣带 Referer），下载完写缓存。
/// 宽高由调用方定（影视海报 56x78，音乐方图 56x56）。
struct CachedCoverImage: View {
    let urlString: String
    let width: CGFloat
    let height: CGFloat

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                    .cornerRadius(8)
            } else {
                Rectangle()
                    .fill(SURFACE)
                    .frame(width: width, height: height)
                    .cornerRadius(8)
            }
        }
        .onAppear { load() }
    }

    private func load() {
        CoverImageCache.fetch(urlString: urlString) { img in
            image = img
        }
    }
}
