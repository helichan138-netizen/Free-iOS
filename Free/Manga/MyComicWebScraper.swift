import Foundation
import WebKit

/// MyComic 列表抓取器：用藏起来的 WKWebView 加载页面，再跑 JS 提漫画列表。
/// MyComic 被 Cloudflare 拦，URLSession 拿不到真 HTML（首页失败、搜索失败），
/// 真浏览器（WKWebView）能跑 JS、有机会过验证。做法：后台建一个不显示的
/// WKWebView，加载首页/搜索页，等加载完成跑 JS 把列表提出来，转成 [MangaItem]。
/// 首次加载慢 2~4 秒（浏览器要把整页跑完），列表有缓存，之后秒开；列表本身
/// 还是原生 SwiftUI，滚动、点按不走浏览器，和现在一样顺。
/// 注意：WKWebView 即使不进视图层级也能加载（只要强持有），但必须在主线程创建。
final class MyComicWebScraper: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var pending: (([MangaItem]?) -> Void)?
    private var timeoutTimer: Timer?
    private var finished = false
    private var extractAttempts = 0

    func loadHome(completion: @escaping ([MangaItem]?) -> Void) {
        load(urlString: "https://mycomic.com/", completion: completion)
    }

    func search(keyword: String, completion: @escaping ([MangaItem]?) -> Void) {
        let q = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        // 两个候选搜索地址都试：先 /comics?search=，不行再 /search?q=。
        load(urlString: "https://mycomic.com/comics?search=\(q)", fallbackURLString: "https://mycomic.com/search?q=\(q)", completion: completion)
    }

    private var fallbackURLString: String?

    private func load(urlString: String, fallbackURLString: String? = nil, completion: @escaping ([MangaItem]?) -> Void) {
        // 串行：一次只抓一个；正抓着时新请求直接失败（调用方会走缓存/报错）。
        guard pending == nil else { completion(nil); return }
        guard let url = URL(string: urlString) else { completion(nil); return }
        self.fallbackURLString = fallbackURLString
        pending = completion
        finished = false
        extractAttempts = 0
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.webView == nil {
                let config = WKWebViewConfiguration()
                // 用默认 Safari UA，不加 MoonTV 标识，避免被识别为爬虫。
                let wv = WKWebView(frame: .zero, configuration: config)
                wv.navigationDelegate = self
                self.webView = wv
            }
            self.webView?.load(URLRequest(url: url))
        }
        timeoutTimer?.invalidate()
        timeoutTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
            self?.finish(with: nil)
        }
    }

    private func finish(with items: [MangaItem]?) {
        guard !finished else { return }
        finished = true
        timeoutTimer?.invalidate()
        timeoutTimer = nil
        fallbackURLString = nil
        let cb = pending
        pending = nil
        DispatchQueue.main.async { cb?(items) }
    }

    /// 从已渲染的页面里提漫画列表：找所有 /comics/<数字> 链接，取标题和附近封面。
    private func extract() {
        guard let wv = webView else { finish(with: nil); return }
        let js = """
        (() => {
          const out = [];
          const seen = new Set();
          document.querySelectorAll('a[href^="/comics/"]').forEach(a => {
            const m = a.getAttribute('href').match(/^\\/comics\\/(\\d+)/);
            if (!m) return;
            const id = m[1];
            if (seen.has(id)) return;
            seen.add(id);
            let title = (a.textContent || '').trim();
            let cover = '';
            const img = a.querySelector('img');
            if (img) {
              if (!title) title = img.getAttribute('alt') || img.getAttribute('title') || '';
              cover = img.getAttribute('src') || img.getAttribute('data-src') || img.getAttribute('data-lazy-src') || '';
            }
            if (!cover) {
              const host = a.closest('div,li,article');
              const near = host ? host.querySelector('img') : null;
              if (near) cover = near.getAttribute('src') || near.getAttribute('data-src') || '';
            }
            if (!title) return;
            out.push({id: id, title: title, cover: cover, url: 'https://mycomic.com/comics/' + id});
          });
          return JSON.stringify(out.slice(0, 60));
        })()
        """
        wv.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self = self, !self.finished else { return }
            guard let json = result as? String,
                  let data = json.data(using: .utf8) else {
                self.retryOrFail()
                return
            }
            struct Raw: Decodable { let id: String; let title: String; let cover: String; let url: String }
            guard let raws = try? JSONDecoder().decode([Raw].self, from: data), !raws.isEmpty else {
                // 没提出来：可能是 Cloudflare 验证页还没跳走，等 3 秒再提一次；
                // 两次都空才算失败（搜不到结果也走这条路，最多等 ~4 秒）。
                self.retryOrFail()
                return
            }
            let items = raws.map { r in
                MangaItem(id: "mycomic:\(r.id)", title: r.title,
                          coverURL: r.cover.isEmpty ? nil : r.cover,
                          author: nil, latestChapter: nil, synopsis: nil,
                          detailURL: r.url, source: 0)
            }
            self.finish(with: items)
        }
    }

    private func retryOrFail() {
        extractAttempts += 1
        if extractAttempts >= 2 {
            // 第二个搜索地址还没试过就试它（首页没有 fallback）。
            if let fb = fallbackURLString, let url = URL(string: fb) {
                fallbackURLString = nil
                extractAttempts = 0
                webView?.load(URLRequest(url: url))
                return
            }
            finish(with: nil)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self = self, !self.finished else { return }
            self.extract()
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // 页面加载完，等 1 秒让 JS 渲染，再提数据。Cloudflare 验证时会再跳一次，
        // didFinish 会再触发，提空了会自动等 3 秒重试，不会误判失败。
        extractAttempts = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self = self, !self.finished else { return }
            self.extract()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(with: nil)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(with: nil)
    }
}
