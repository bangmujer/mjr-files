import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import WebKit

// Screenshot remote: UIImage di iOS/Catalyst,
// NSImage di macOS native. Konsumen view Mac memakai
// Image(nsImage:), iOS Image(uiImage:) seperti semula.
#if os(macOS)
typealias MJRImage = NSImage
#else
typealias MJRImage = UIImage
#endif

// MARK: - Browser gabungan MJR Files (v0.3.72)
//
// Dua mode:
// - Lokal: WKWebView per tab di HP, websiteDataStore
//   persisten bawaan (cookie/login situs bertahan), tab +
//   bookmark + riwayat persisten UserDefaults.
// - Remote VPS: klien JSON ke backend/browser_server.py
//   (Chromium di VPS). Endpoint persisten, token hanya di
//   Keychain (helper Keychain yang sama dengan API key AI),
//   tidak pernah ditampilkan ulang penuh atau di-log.
//
// HAR lokal ditangkap hook JavaScript fetch/XMLHttpRequest
// (WKUserScript document-start) + entri navigasi dari
// delegate. Batas jujur: hook JS WebView TIDAK bisa
// menangkap semua subresource (img/css/script yang dimuat
// parser), header Cookie asli, atau status HTTP navigasi
// dokumen — WebKit tidak mengeksposnya. Entri navigasi
// karena itu berstatus 0. Script Python/PHP hasil generate
// memuat nilai header/cookie ASLI (termasuk Authorization/
// Cookie) supaya bisa dijalankan; teks hasil tool AI selalu
// diredaksi, nilai penuh hanya ada di file script tersimpan.

enum BrowserMode: String, CaseIterable, Identifiable {
    case lokal
    case remote
    var id: String { rawValue }
    var label: String {
        self == .lokal ? "Lokal" : "Remote VPS"
    }
}

struct BrowserTabInfo: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var url: String = ""
    var title: String = ""
    var displayTitle: String {
        if !title.isEmpty { return title }
        if !url.isEmpty { return url }
        return "Tab baru"
    }
}

struct BrowserSavedLink: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var url: String = ""
    var title: String = ""
    var date: Double = Date().timeIntervalSince1970
}

struct HARNameValue: Codable, Equatable {
    var name: String
    var value: String
}

struct HAREntry: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var startedAt: Double = Date().timeIntervalSince1970
    var method: String = "GET"
    var url: String = ""
    var status: Int = 0
    var statusText: String = ""
    var requestHeaders: [HARNameValue] = []
    var requestBody: String = ""
    var responseHeaders: [HARNameValue] = []
    var responseBody: String = ""
    var mimeType: String = ""
    var timeMs: Double = 0
    // fetch | xhr | navigation | remote
    var kind: String = "fetch"
    var truncated: Bool = false

    var isSuccessful: Bool { status >= 200 && status < 400 }
    var isXHRFetch: Bool { kind == "fetch" || kind == "xhr" }
    var summary: String {
        let host = URL(string: url)?.host ?? url
        let path = URL(string: url)?.path ?? ""
        return "\(method) \(status == 0 ? "-" : String(status)) "
            + "\(host)\(path.isEmpty ? "/" : path) · \(kind)"
    }
    func headerValue(_ name: String,
                     in headers: [HARNameValue]) -> String? {
        headers.first {
            $0.name.lowercased() == name.lowercased()
        }?.value
    }
    var requestContentType: String {
        headerValue("Content-Type", in: requestHeaders) ?? ""
    }
}

// Redaksi rahasia untuk teks yang kembali ke model / tampil
// di log tool. Nilai penuh hanya boleh ada di file script
// Python/PHP yang user simpan sendiri.
func browserRedactSecrets(_ text: String) -> String {
    var out = text
    // Template per pola: jumlah grup beda, $3 hanya
    // untuk pola terakhir yang memang punya 3 grup.
    let patterns: [(String, String)] = [
        ("(?i)(authorization\\s*[:=]\\s*)"
            + "([^\\s\"\',}]+(\\s+[^\\s\"\',}]+)?)",
         "$1[direduksi]"),
        ("(?i)(cookie\\s*[:=]\\s*)([^\\n\"\'}]+)",
         "$1[direduksi]"),
        ("(?i)(set-cookie\\s*[:=]\\s*)([^\\n\"\'}]+)",
         "$1[direduksi]"),
        ("(?i)(\"?(?:api[_-]?key|access[_-]?token|token"
            + "|password)\"?\\s*[:=]\\s*\")([^\"]+)(\")",
         "$1[direduksi]$3"),
    ]
    for (pattern, template) in patterns {
        guard let re = try? NSRegularExpression(pattern: pattern)
        else { continue }
        out = re.stringByReplacingMatches(
            in: out,
            range: NSRange(out.startIndex..., in: out),
            withTemplate: template)
    }
    return out
}

func browserResolveAddress(_ raw: String) throws -> URL {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else {
        throw RemoteError.message("Alamat kosong.")
    }
    if text.contains("://") {
        return try aiBrowserURL(text)
    }
    // Mirip domain (ada titik, tanpa spasi) -> https langsung.
    if !text.contains(" "), text.contains(".") {
        return try aiBrowserURL(text)
    }
    var components = URLComponents()
    components.scheme = "https"
    components.host = "duckduckgo.com"
    components.path = "/"
    components.queryItems = [URLQueryItem(name: "q", value: text)]
    guard let url = components.url else {
        throw RemoteError.message("Alamat tidak valid: \(raw)")
    }
    return url
}

private func browserJSString(_ value: String) -> String {
    if let data = try? JSONSerialization.data(
        withJSONObject: [value]),
       let s = String(data: data, encoding: .utf8) {
        return String(s.dropFirst().dropLast())
    }
    return "\"\""
}

// MARK: - Store

@MainActor
final class BrowserStore: NSObject, ObservableObject,
    WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = BrowserStore()

    @Published var mode: BrowserMode = .lokal {
        didSet { persistSettings() }
    }
    @Published var tabs: [BrowserTabInfo] = []
    @Published var activeTabId: String = ""
    @Published var bookmarks: [BrowserSavedLink] = []
    @Published var history: [BrowserSavedLink] = []
    @Published var isLoadingActive = false

    // HAR
    @Published var harRecording = false
    @Published var harEntries: [HAREntry] = []

    // AI sedang mengendalikan browser (banner + Hentikan /
    // Ambil Alih di BrowserSheetView).
    @Published var aiActing = false
    @Published var aiStatus: String = ""
    @Published var aiSteps: [String] = []
    private(set) var aiStopRequested = false

    // Remote VPS
    @Published var remoteEndpoint: String = ""
    @Published var remoteToken: String = ""
    @Published var remoteStatus: String = ""
    @Published var remoteConnected: Bool? = nil
    @Published var remoteTabs: [BrowserTabInfo] = []
    @Published var remoteActiveTabId: String = ""
    @Published var remoteScreenshot: MJRImage? = nil
    @Published var remoteViewportSize: CGSize =
        CGSize(width: 1280, height: 800)

    private var webViews: [String: WKWebView] = [:]
    private var navContinuations:
        [String: CheckedContinuation<Void, Error>] = [:]
    private var navTimeouts: [String: Task<Void, Never>] = [:]
    private var pendingNav: [String: HAREntry] = [:]
    private var loadedOnce: Set<String> = []

    private let defaults = UserDefaults.standard

    override init() {
        super.init()
        if let raw = defaults.string(forKey: "browser_mode_v1"),
           let saved = BrowserMode(rawValue: raw) {
            mode = saved
        }
        if let data = defaults.data(forKey: "browser_tabs_v1"),
           let decoded = try? JSONDecoder().decode(
               [BrowserTabInfo].self, from: data) {
            tabs = decoded
        }
        activeTabId = defaults.string(
            forKey: "browser_active_tab_v1") ?? ""
        if !tabs.contains(where: { $0.id == activeTabId }) {
            activeTabId = tabs.first?.id ?? ""
        }
        if let data = defaults.data(
            forKey: "browser_bookmarks_v1"),
           let decoded = try? JSONDecoder().decode(
               [BrowserSavedLink].self, from: data) {
            bookmarks = decoded
        }
        if let data = defaults.data(forKey: "browser_history_v1"),
           let decoded = try? JSONDecoder().decode(
               [BrowserSavedLink].self, from: data) {
            history = decoded
        }
        remoteEndpoint = defaults.string(
            forKey: "browser_remote_endpoint_v1") ?? ""
        if let data = Keychain.read("browser_remote_token_v1") {
            remoteToken = String(data: data, encoding: .utf8) ?? ""
        }
    }

    // MARK: Persistensi

    private func persistSettings() {
        defaults.set(mode.rawValue, forKey: "browser_mode_v1")
    }

    func persistTabs() {
        if let data = try? JSONEncoder().encode(tabs) {
            defaults.set(data, forKey: "browser_tabs_v1")
        }
        defaults.set(activeTabId,
                     forKey: "browser_active_tab_v1")
    }

    private func persistLinks() {
        if let data = try? JSONEncoder().encode(bookmarks) {
            defaults.set(data, forKey: "browser_bookmarks_v1")
        }
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: "browser_history_v1")
        }
    }

    func saveRemoteSettings() {
        remoteEndpoint = remoteEndpoint.trimmingCharacters(
            in: .whitespacesAndNewlines)
        defaults.set(remoteEndpoint,
                     forKey: "browser_remote_endpoint_v1")
        Keychain.write("browser_remote_token_v1",
                       Data(remoteToken.utf8))
    }

    var remoteConfigured: Bool {
        !remoteEndpoint.trimmingCharacters(
            in: .whitespaces).isEmpty
    }

    // MARK: Tab lokal

    var activeTab: BrowserTabInfo? {
        tabs.first { $0.id == activeTabId }
    }

    func tabId(for webView: WKWebView) -> String? {
        webViews.first { $0.value === webView }?.key
    }

    func webView(for tabId: String) -> WKWebView {
        if let existing = webViews[tabId] { return existing }
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        // Persisten (bukan nonPersistent): cookie/login situs
        // bertahan antar buka app, seperti browser biasa.
        config.websiteDataStore = .default()
        let controller = WKUserContentController()
        controller.add(self, name: "mjrHAR")
        controller.addUserScript(WKUserScript(
            source: Self.harHookSource(
                recording: harRecording),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false))
        config.userContentController = controller
        let created = WKWebView(
            frame: CGRect(x: 0, y: 0, width: 390, height: 700),
            configuration: config)
        created.navigationDelegate = self
        created.allowsBackForwardNavigationGestures = true
        webViews[tabId] = created
        if let tab = tabs.first(where: { $0.id == tabId }),
           !tab.url.isEmpty, !loadedOnce.contains(tabId),
           let url = URL(string: tab.url) {
            loadedOnce.insert(tabId)
            created.load(URLRequest(url: url))
        }
        return created
    }

    @discardableResult
    func openTab(urlString: String = "",
                 activate: Bool = true) -> BrowserTabInfo {
        var tab = BrowserTabInfo()
        if !urlString.isEmpty,
           let url = try? browserResolveAddress(urlString) {
            tab.url = url.absoluteString
        }
        tabs.append(tab)
        if activate { activeTabId = tab.id }
        persistTabs()
        if !tab.url.isEmpty {
            _ = webView(for: tab.id)
        }
        return tab
    }

    func closeTab(_ id: String) {
        webViews[id]?.stopLoading()
        webViews.removeValue(forKey: id)
        loadedOnce.remove(id)
        tabs.removeAll { $0.id == id }
        if activeTabId == id {
            activeTabId = tabs.last?.id ?? ""
        }
        persistTabs()
    }

    func closeAllTabs() {
        for view in webViews.values { view.stopLoading() }
        webViews.removeAll()
        loadedOnce.removeAll()
        tabs.removeAll()
        activeTabId = ""
        persistTabs()
    }

    func switchTab(_ id: String) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        activeTabId = id
        persistTabs()
        _ = webView(for: id)
    }

    func navigateActive(to input: String) throws {
        let url = try browserResolveAddress(input)
        if activeTab == nil {
            openTab(urlString: url.absoluteString)
            return
        }
        let id = activeTabId
        loadedOnce.insert(id)
        webView(for: id).load(URLRequest(url: url))
    }

    func goBack() { activeWebView()?.goBack() }
    func goForward() { activeWebView()?.goForward() }
    func reload() { activeWebView()?.reload() }
    func stopLoading() { activeWebView()?.stopLoading() }

    func activeWebView() -> WKWebView? {
        guard !activeTabId.isEmpty else { return nil }
        return webView(for: activeTabId)
    }

    var canGoBack: Bool { activeWebView()?.canGoBack ?? false }
    var canGoForward: Bool {
        activeWebView()?.canGoForward ?? false
    }

    func isBookmarked(_ url: String) -> Bool {
        bookmarks.contains { $0.url == url }
    }

    func toggleBookmarkActive() {
        guard let tab = activeTab, !tab.url.isEmpty else { return }
        if isBookmarked(tab.url) {
            bookmarks.removeAll { $0.url == tab.url }
        } else {
            bookmarks.insert(BrowserSavedLink(
                url: tab.url, title: tab.title), at: 0)
        }
        persistLinks()
    }

    private func recordHistory(url: String, title: String) {
        guard url.hasPrefix("http") else { return }
        history.removeAll { $0.url == url }
        history.insert(BrowserSavedLink(
            url: url, title: title), at: 0)
        if history.count > 200 {
            history = Array(history.prefix(200))
        }
        persistLinks()
    }

    private func syncTab(from webView: WKWebView) {
        guard let id = tabId(for: webView),
              let index = tabs.firstIndex(where: { $0.id == id })
        else { return }
        if let url = webView.url?.absoluteString, !url.isEmpty {
            tabs[index].url = url
        }
        if let title = webView.title, !title.isEmpty {
            tabs[index].title = title
        }
        if id == activeTabId {
            isLoadingActive = webView.isLoading
        }
        persistTabs()
    }

    // MARK: Delegate navigasi + entri HAR dokumen

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping
                     (WKNavigationActionPolicy) -> Void) {
        if harRecording, navigationAction.targetFrame?.isMainFrame ?? true,
           let id = tabId(for: webView) {
            let request = navigationAction.request
            var entry = HAREntry()
            entry.method = request.httpMethod ?? "GET"
            entry.url = request.url?.absoluteString ?? ""
            entry.kind = "navigation"
            entry.statusText =
                "navigasi (status tidak tersedia dari WebKit)"
            entry.requestHeaders = (request.allHTTPHeaderFields
                ?? [:]).map {
                    HARNameValue(name: $0.key, value: $0.value)
                }.sorted { $0.name < $1.name }
            if let body = request.httpBody {
                entry.requestBody = String(
                    data: body.prefix(256 * 1024),
                    encoding: .utf8) ?? ""
                entry.truncated = body.count > 256 * 1024
            }
            pendingNav[id] = entry
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView,
                 didCommit navigation: WKNavigation!) {
        applyHARRecordingFlag(to: webView)
        syncTab(from: webView)
    }

    func webView(_ webView: WKWebView,
                 didFinish navigation: WKNavigation!) {
        applyHARRecordingFlag(to: webView)
        syncTab(from: webView)
        if let id = tabId(for: webView) {
            if harRecording, var entry = pendingNav[id],
               !entry.url.isEmpty {
                entry.timeMs = max(0, (Date().timeIntervalSince1970
                    - entry.startedAt) * 1000)
                harEntries.append(entry)
            }
            pendingNav.removeValue(forKey: id)
            finishNavigation(tabId: id, error: nil)
        }
        if let url = webView.url?.absoluteString {
            recordHistory(url: url, title: webView.title ?? "")
        }
    }

    func webView(_ webView: WKWebView,
                 didFail navigation: WKNavigation!,
                 withError error: Error) {
        syncTab(from: webView)
        if let id = tabId(for: webView) {
            pendingNav.removeValue(forKey: id)
            finishNavigation(tabId: id, error: error)
        }
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        syncTab(from: webView)
        if let id = tabId(for: webView) {
            pendingNav.removeValue(forKey: id)
            finishNavigation(tabId: id, error: error)
        }
    }

    private func finishNavigation(tabId: String, error: Error?) {
        navTimeouts[tabId]?.cancel()
        navTimeouts.removeValue(forKey: tabId)
        let cont = navContinuations.removeValue(forKey: tabId)
        if let error {
            cont?.resume(throwing: error)
        } else {
            cont?.resume()
        }
    }

    private func waitNavigation(tabId: String,
                                _ start: () -> Void) async throws {
        try await withCheckedThrowingContinuation { cont in
            self.navContinuations[tabId] = cont
            self.navTimeouts[tabId] = Task { [weak self] in
                try? await Task.sleep(
                    nanoseconds: 30_000_000_000)
                if Task.isCancelled { return }
                await MainActor.run {
                    guard let self else { return }
                    self.webViews[tabId]?.stopLoading()
                    self.finishNavigation(
                        tabId: tabId,
                        error: RemoteError.message(
                            "Timeout 30 detik menunggu halaman."))
                }
            }
            start()
        }
    }

    private func settle(tabId: String) async {
        for _ in 0..<8 {
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: 400_000_000)
            let ready = try? await evaluate(
                tabId: tabId, js: "document.readyState")
            if ready == "complete" { break }
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
    }

    func evaluate(tabId: String, js: String) async throws -> String {
        let result = try await webView(for: tabId)
            .evaluateJavaScript(js)
        return (result as? String) ?? ""
    }

    // MARK: HAR hook (fetch + XMLHttpRequest)

    static func harHookSource(recording: Bool) -> String {
        // Raw multiline: backslash regex JS tidak perlu
        // digandakan. Semua baris isi terindentasi sejauh
        // delimiter penutup.
        return #"""
            (function(){
              if(window.__mjrHARHooked)return;
              window.__mjrHARHooked=true;
              window.__mjrHARRecording=\#(recording ? "true" : "false");
              var CAP=256*1024;
              function post(e){
                if(!window.__mjrHARRecording)return;
                try{window.webkit.messageHandlers.mjrHAR
                  .postMessage(e);}catch(_){}
              }
              function capText(t){
                if(typeof t!=='string')return{text:'',trunc:false};
                if(t.length>CAP)
                  return{text:t.slice(0,CAP),trunc:true};
                return{text:t,trunc:false};
              }
              function isBinary(ct){
                if(!ct)return false;
                ct=ct.toLowerCase();
                return ct.indexOf('image/')===0
                  ||ct.indexOf('video/')===0
                  ||ct.indexOf('audio/')===0
                  ||ct.indexOf('application/octet-stream')===0
                  ||ct.indexOf('application/pdf')===0
                  ||ct.indexOf('application/zip')===0
                  ||ct.indexOf('font/')===0;
              }
              function headersArray(h){
                var out=[];
                try{
                  if(!h)return out;
                  if(typeof Headers!=='undefined'
                     &&h instanceof Headers){
                    h.forEach(function(v,k){
                      out.push({name:k,value:v});});
                  }else if(Array.isArray(h)){
                    h.forEach(function(p){
                      if(p&&p.length>=2)
                        out.push({name:String(p[0]),
                          value:String(p[1])});});
                  }else if(typeof h==='object'){
                    Object.keys(h).forEach(function(k){
                      out.push({name:k,value:String(h[k])});});
                  }
                }catch(_){}
                return out;
              }
              function bodyText(b){
                try{
                  if(b==null)return{text:'',trunc:false};
                  if(typeof b==='string')return capText(b);
                  if(typeof URLSearchParams!=='undefined'
                     &&b instanceof URLSearchParams)
                    return capText(b.toString());
                  if(typeof FormData!=='undefined'
                     &&b instanceof FormData){
                    var parts=[];
                    b.forEach(function(v,k){
                      parts.push(k+'='+(typeof v==='string'
                        ?v:'[file dilewati]'));});
                    return capText(parts.join('&'));
                  }
                  return{text:'[body biner/non-teks dilewati]',
                    trunc:false};
                }catch(_){return{text:'',trunc:false};}
              }
              var origFetch=window.fetch;
              if(origFetch){
                window.fetch=function(input,init){
                  var started=Date.now();
                  var url='',method='GET',reqHeaders=[],
                      reqBody={text:'',trunc:false};
                  try{
                    if(typeof input==='string'){url=input;}
                    else if(input){
                      url=input.url||'';
                      method=input.method||'GET';
                      reqHeaders=headersArray(input.headers);
                    }
                    if(init){
                      if(init.method)method=init.method;
                      if(init.headers)
                        reqHeaders=headersArray(init.headers);
                      if(init.body!=null)
                        reqBody=bodyText(init.body);
                    }
                    if(!reqBody.text&&input
                       &&typeof input.clone==='function'
                       &&method!=='GET'&&method!=='HEAD'){
                      input.clone().text().then(function(t){
                        reqBody=capText(t);}).catch(function(){});
                    }
                    url=new URL(url,location.href).href;
                  }catch(_){}
                  return origFetch.apply(this,arguments)
                    .then(function(resp){
                      try{
                        var ct=resp.headers.get('content-type')
                          ||'';
                        var entry={kind:'fetch',method:method,
                          url:resp.url||url,status:resp.status,
                          statusText:resp.statusText||'',
                          requestHeaders:reqHeaders,
                          requestBody:reqBody.text,
                          responseHeaders:headersArray(
                            resp.headers),
                          responseBody:'',mimeType:ct,
                          startedAt:started/1000,
                          timeMs:Date.now()-started,
                          truncated:reqBody.trunc};
                        if(isBinary(ct)){
                          entry.responseBody=
                            '[body biner dilewati: '+ct+']';
                          post(entry);
                        }else{
                          resp.clone().text().then(function(t){
                            var c=capText(t);
                            entry.responseBody=c.text;
                            entry.truncated=entry.truncated
                              ||c.trunc;
                            entry.timeMs=Date.now()-started;
                            post(entry);
                          }).catch(function(){post(entry);});
                        }
                      }catch(_){}
                      return resp;
                    },function(err){
                      post({kind:'fetch',method:method,url:url,
                        status:0,statusText:String(err),
                        requestHeaders:reqHeaders,
                        requestBody:reqBody.text,
                        responseHeaders:[],responseBody:'',
                        mimeType:'',startedAt:started/1000,
                        timeMs:Date.now()-started,
                        truncated:reqBody.trunc});
                      throw err;
                    });
                };
              }
              var XHR=window.XMLHttpRequest;
              if(XHR){
                var origOpen=XHR.prototype.open;
                var origSet=XHR.prototype.setRequestHeader;
                var origSend=XHR.prototype.send;
                XHR.prototype.open=function(m,u){
                  this.__mjr={method:m||'GET',
                    url:new URL(u,location.href).href,
                    headers:[],started:0};
                  return origOpen.apply(this,arguments);
                };
                XHR.prototype.setRequestHeader=function(k,v){
                  if(this.__mjr)
                    this.__mjr.headers.push(
                      {name:String(k),value:String(v)});
                  return origSet.apply(this,arguments);
                };
                XHR.prototype.send=function(body){
                  var self=this;
                  if(self.__mjr){
                    self.__mjr.started=Date.now();
                    var rb=bodyText(body);
                    self.addEventListener('loadend',function(){
                      try{
                        var respHeaders=[];
                        var raw=self.getAllResponseHeaders()
                          ||'';
                        raw.trim().split(/[\r\n]+/)
                          .forEach(function(line){
                            var i=line.indexOf(':');
                            if(i>0)respHeaders.push({
                              name:line.slice(0,i).trim(),
                              value:line.slice(i+1).trim()});
                          });
                        var ct='';
                        try{ct=self.getResponseHeader(
                          'content-type')||'';}catch(_){}
                        var respBody='',trunc=rb.trunc;
                        if(isBinary(ct)){
                          respBody='[body biner dilewati: '
                            +ct+']';
                        }else if(!self.responseType
                            ||self.responseType==='text'){
                          var c=capText(self.responseText||'');
                          respBody=c.text;trunc=trunc||c.trunc;
                        }else{
                          respBody='[respons non-teks dilewati]';
                        }
                        post({kind:'xhr',
                          method:self.__mjr.method,
                          url:self.responseURL
                            ||self.__mjr.url,
                          status:self.status||0,
                          statusText:self.statusText||'',
                          requestHeaders:self.__mjr.headers,
                          requestBody:rb.text,
                          responseHeaders:respHeaders,
                          responseBody:respBody,mimeType:ct,
                          startedAt:self.__mjr.started/1000,
                          timeMs:Date.now()
                            -self.__mjr.started,
                          truncated:trunc});
                      }catch(_){}
                    });
                  }
                  return origSend.apply(this,arguments);
                };
              }
            })();
            """#
    }

    private func applyHARRecordingFlag(to webView: WKWebView) {
        webView.evaluateJavaScript(
            "window.__mjrHARRecording="
                + (harRecording ? "true" : "false") + ";")
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage) {
        guard harRecording, message.name == "mjrHAR",
              let body = message.body as? [String: Any]
        else { return }
        var entry = HAREntry()
        entry.kind = (body["kind"] as? String) ?? "fetch"
        entry.method = (body["method"] as? String) ?? "GET"
        entry.url = (body["url"] as? String) ?? ""
        entry.status = (body["status"] as? NSNumber)?.intValue ?? 0
        entry.statusText = (body["statusText"] as? String) ?? ""
        entry.requestBody = (body["requestBody"] as? String) ?? ""
        entry.responseBody = (body["responseBody"] as? String) ?? ""
        entry.mimeType = (body["mimeType"] as? String) ?? ""
        entry.startedAt = (body["startedAt"] as? NSNumber)?
            .doubleValue ?? Date().timeIntervalSince1970
        entry.timeMs = (body["timeMs"] as? NSNumber)?
            .doubleValue ?? 0
        entry.truncated = (body["truncated"] as? Bool) ?? false
        entry.requestHeaders = Self.parseNameValues(
            body["requestHeaders"])
        entry.responseHeaders = Self.parseNameValues(
            body["responseHeaders"])
        guard !entry.url.isEmpty else { return }
        harEntries.append(entry)
        if harEntries.count > 1000 {
            harEntries = Array(harEntries.suffix(1000))
        }
    }

    static func parseNameValues(_ raw: Any?) -> [HARNameValue] {
        if let list = raw as? [[String: Any]] {
            return list.compactMap { item in
                guard let name = item["name"] as? String
                else { return nil }
                return HARNameValue(
                    name: name,
                    value: (item["value"] as? String) ?? "")
            }
        }
        if let dict = raw as? [String: Any] {
            return dict.map {
                HARNameValue(name: $0.key,
                             value: "\($0.value)")
            }.sorted { $0.name < $1.name }
        }
        return []
    }

    func startHAR(clear: Bool = true) {
        if clear { harEntries.removeAll() }
        harRecording = true
        for view in webViews.values {
            applyHARRecordingFlag(to: view)
        }
    }

    @discardableResult
    func stopHAR() -> Int {
        harRecording = false
        for view in webViews.values {
            applyHARRecordingFlag(to: view)
        }
        return harEntries.count
    }

    // MARK: Aksi lokal untuk AI + UI

    func localOpen(urlString: String,
                   tabId: String? = nil) async throws -> String {
        let url = try browserResolveAddress(urlString)
        let id: String
        if let tabId, tabs.contains(where: { $0.id == tabId }) {
            id = tabId
            switchTab(id)
        } else if let active = activeTab,
                  active.url.isEmpty {
            id = active.id
        } else if activeTab == nil {
            id = openTab().id
        } else {
            id = openTab().id
        }
        loadedOnce.insert(id)
        try await waitNavigation(tabId: id) {
            self.webView(for: id).load(URLRequest(url: url))
        }
        await settle(tabId: id)
        return try await localExtract(tabId: id)
    }

    func localExtract(tabId: String? = nil) async throws -> String {
        let id = tabId ?? activeTabId
        guard tabs.contains(where: { $0.id == id }) else {
            throw RemoteError.message(
                "Belum ada tab browser. Pakai browser_open dulu.")
        }
        let js = #"""
            (function(){
              const clean=s=>(s||'').replace(/[ \t]+/g,' ')
                .replace(/\n{3,}/g,'\n\n').trim();
              const text=clean(document.body
                ?document.body.innerText:'');
              const seen=new Set(),links=[];
              document.querySelectorAll('a[href]').forEach(a=>{
                const href=a.href;
                const label=clean(a.innerText
                  ||a.getAttribute('aria-label')||'');
                if(!href||!/^https?:/.test(href)
                   ||seen.has(href))return;
                seen.add(href);
                if(links.length<40)
                  links.push({text:label.slice(0,120),
                    href:href});
              });
              const controls=[];
              document.querySelectorAll(
                'button,input,textarea,select,[role=button]')
                .forEach(el=>{
                  if(controls.length>=30)return;
                  const label=clean(el.innerText||el.value
                    ||el.placeholder
                    ||el.getAttribute('aria-label')
                    ||el.name||el.type||el.tagName);
                  if(label)controls.push(label.slice(0,100));
                });
              return JSON.stringify({title:document.title||'',
                url:location.href,text:text.slice(0,30000),
                total:text.length,links:links,
                controls:controls});
            })()
            """#
        let raw = try await evaluate(tabId: id, js: js)
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(
                  with: data) as? [String: Any] else {
            throw RemoteError.message(
                "Gagal membaca isi halaman dari WebView.")
        }
        syncTab(from: webView(for: id))
        let title = (obj["title"] as? String) ?? ""
        let url = (obj["url"] as? String) ?? ""
        var text = (obj["text"] as? String) ?? ""
        let total = (obj["total"] as? NSNumber)?.intValue
            ?? text.count
        if text.isEmpty {
            text = "(halaman tidak menampilkan teks; mungkin "
                + "butuh login/captcha yang diselesaikan user)"
        }
        var out = "Tab: \(id)\n"
        if !title.isEmpty { out += "Judul: \(title)\n" }
        out += "URL: \(url)\n\n"
        out += text.count > 10000
            ? String(text.prefix(10000))
                + "\n\n[…dipotong, total \(total) karakter]"
            : text
        if let links = obj["links"] as? [[String: Any]],
           !links.isEmpty {
            out += "\n\nLink penting:"
            for link in links {
                let label = (link["text"] as? String) ?? ""
                let href = (link["href"] as? String) ?? ""
                out += "\n- \(label.isEmpty ? href : label) — \(href)"
            }
        }
        if let controls = obj["controls"] as? [String],
           !controls.isEmpty {
            out += "\n\nKontrol: "
                + controls.joined(separator: " | ")
        }
        return out
    }

    func localClick(selector: String, text: String,
                    tabId: String? = nil) async throws -> String {
        let id = tabId ?? activeTabId
        guard tabs.contains(where: { $0.id == id }) else {
            throw RemoteError.message("Belum ada tab browser.")
        }
        guard !selector.isEmpty || !text.isEmpty else {
            throw RemoteError.message(
                "click butuh text (label tombol/link) "
                + "atau selector CSS.")
        }
        // Fase 1: temukan + sorot elemen (outline) supaya
        // user melihat persis yang akan diklik AI.
        let findJS = #"""
            (function(){
              const sel=\#(browserJSString(selector));
              const wanted=\#(browserJSString(text))
                .toLowerCase();
              let el=null;
              if(sel){try{el=document.querySelector(sel);}
                catch(e){return JSON.stringify({ok:false,
                  msg:'Selector tidak valid: '+sel});}}
              if(!el&&wanted){
                const all=[...document.querySelectorAll(
                  'a,button,[role=button],'
                  +'input[type=submit],input[type=button]')];
                const visible=all.filter(e=>{
                  const r=e.getBoundingClientRect();
                  return r.width>0&&r.height>0;});
                const label=e=>(e.innerText||e.value
                  ||e.getAttribute('aria-label')||'')
                  .trim().toLowerCase();
                el=visible.find(e=>label(e)===wanted)
                  ||visible.find(e=>label(e).includes(wanted));
              }
              if(!el)return JSON.stringify({ok:false,
                msg:'Elemen klik tidak ditemukan.'});
              el.scrollIntoView({block:'center'});
              el.style.outline='3px solid #ff3b30';
              el.style.outlineOffset='2px';
              window.__mjrClickTarget=el;
              const desc=(el.innerText||el.value||el.href
                ||el.tagName||'').trim().slice(0,120);
              return JSON.stringify({ok:true,msg:desc});
            })()
            """#
        let raw = try await evaluate(tabId: id, js: findJS)
        let obj = (try? JSONSerialization.jsonObject(
            with: Data(raw.utf8))) as? [String: Any] ?? [:]
        guard (obj["ok"] as? Bool) == true else {
            throw RemoteError.message(
                (obj["msg"] as? String)
                    ?? "Elemen klik tidak ditemukan.")
        }
        let desc = (obj["msg"] as? String) ?? ""
        setAIStatus("AI akan klik: \(desc)")
        try? await Task.sleep(nanoseconds: 700_000_000)
        if aiStopRequested {
            _ = try? await evaluate(tabId: id, js:
                "if(window.__mjrClickTarget)"
                + "window.__mjrClickTarget.style.outline='';"
                + "'ok'")
            throw RemoteError.message(
                "Dihentikan user sebelum klik (Ambil Alih).")
        }
        _ = try await evaluate(tabId: id, js:
            "window.__mjrClickTarget.click(); 'ok'")
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        await settle(tabId: id)
        return "Klik: \(desc)\n\n"
            + (try await localExtract(tabId: id))
    }

    func localType(selector: String, value: String,
                   tabId: String? = nil) async throws -> String {
        let id = tabId ?? activeTabId
        guard tabs.contains(where: { $0.id == id }) else {
            throw RemoteError.message("Belum ada tab browser.")
        }
        guard !selector.isEmpty else {
            throw RemoteError.message(
                "type butuh selector CSS field-nya.")
        }
        try Self.refuseSensitiveFieldHint(selector)
        let js = #"""
            (function(){
              const sel=\#(browserJSString(selector));
              const value=\#(browserJSString(value));
              let el=null;
              try{el=document.querySelector(sel);}catch(e){
                return JSON.stringify({ok:false,
                  msg:'Selector tidak valid: '+sel});}
              if(!el)return JSON.stringify({ok:false,
                msg:'Field tidak ditemukan: '+sel});
              const type=(el.type||'').toLowerCase();
              const auto=(el.autocomplete||'').toLowerCase();
              const hint=((el.name||'')+' '+(el.id||'')+' '
                +(el.placeholder||'')).toLowerCase();
              if(type==='password'||auto.includes('password')
                ||auto.includes('cc-')
                ||auto.includes('one-time-code')
                ||hint.includes('password')
                ||hint.includes('otp')
                ||hint.includes('card'))
                return JSON.stringify({ok:false,
                  msg:'Field password/kartu/OTP ditolak: '
                    +'kredensial tidak dimasukkan AI.'});
              el.scrollIntoView({block:'center'});
              el.style.outline='3px solid #ff9500';
              el.style.outlineOffset='2px';
              el.focus();
              if(el.isContentEditable){
                el.innerText=value;
              }else{
                const proto=el.tagName==='TEXTAREA'
                  ?HTMLTextAreaElement.prototype
                  :HTMLInputElement.prototype;
                const setter=Object.getOwnPropertyDescriptor(
                  proto,'value');
                if(setter&&setter.set)
                  setter.set.call(el,value);
                else el.value=value;
              }
              el.dispatchEvent(
                new Event('input',{bubbles:true}));
              el.dispatchEvent(
                new Event('change',{bubbles:true}));
              return JSON.stringify({ok:true,
                msg:'Terisi: '+(el.name||el.placeholder||sel)});
            })()
            """#
        let raw = try await evaluate(tabId: id, js: js)
        let obj = (try? JSONSerialization.jsonObject(
            with: Data(raw.utf8))) as? [String: Any] ?? [:]
        guard (obj["ok"] as? Bool) == true else {
            throw RemoteError.message(
                (obj["msg"] as? String)
                    ?? "Field tidak ditemukan.")
        }
        try? await Task.sleep(nanoseconds: 600_000_000)
        return "\((obj["msg"] as? String) ?? "Terisi")\n\n"
            + (try await localExtract(tabId: id))
    }

    static func refuseSensitiveFieldHint(_ hint: String) throws {
        let lower = hint.lowercased()
        for word in ["password", "passwd", "otp",
                     "one-time", "cc-number", "card-number",
                     "credit-card", "cvv", "cvc"] {
            if lower.contains(word) {
                throw RemoteError.message(
                    "Field password/kartu/OTP ditolak: "
                    + "kredensial tidak dimasukkan AI.")
            }
        }
    }

    func localScroll(direction: String, amount: Int,
                     tabId: String? = nil) async throws -> String {
        let id = tabId ?? activeTabId
        guard tabs.contains(where: { $0.id == id }) else {
            throw RemoteError.message("Belum ada tab browser.")
        }
        let clamped = min(max(amount, 100), 5000)
        let delta = direction.lowercased() == "up"
            ? -clamped : clamped
        _ = try await evaluate(
            tabId: id, js: "window.scrollBy(0,\(delta)); 'ok'")
        try? await Task.sleep(nanoseconds: 500_000_000)
        return try await localExtract(tabId: id)
    }

    func localScreenshotPNG(tabId: String? = nil)
        async throws -> Data {
        let id = tabId ?? activeTabId
        guard tabs.contains(where: { $0.id == id }) else {
            throw RemoteError.message("Belum ada tab browser.")
        }
        let image = try await webView(for: id)
            .takeSnapshot(configuration: nil)
        #if os(macOS)
        // NSImage tidak punya pngData(): lewat TIFF rep.
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let data = rep.representation(
                  using: .png, properties: [:]) else {
            throw RemoteError.message(
                "Screenshot gagal dibuat (PNG kosong).")
        }
        #else
        guard let data = image.pngData() else {
            throw RemoteError.message(
                "Screenshot gagal dibuat (PNG kosong).")
        }
        #endif
        return data
    }

    // MARK: Status AI / Ambil Alih

    func beginAIAction(_ status: String) {
        aiActing = true
        aiStopRequested = false
        setAIStatus(status)
    }

    func setAIStatus(_ status: String) {
        aiStatus = status
        if !status.isEmpty, aiSteps.last != status {
            aiSteps.append(status)
            if aiSteps.count > 50 {
                aiSteps = Array(aiSteps.suffix(50))
            }
        }
    }

    func endAIAction() {
        aiActing = false
        aiStatus = ""
    }

    // Hentikan / Ambil Alih: tandai berhenti (executor
    // memeriksa di antara langkah + sebelum klik) dan
    // hentikan loading halaman lokal saat ini juga.
    func requestAIStop() {
        aiStopRequested = true
        aiStatus = "Dihentikan user — kamu ambil alih."
        activeWebView()?.stopLoading()
    }

    func checkAIStop() throws {
        if aiStopRequested {
            throw RemoteError.message(
                "Dihentikan user (Ambil Alih).")
        }
    }

    // MARK: Filter entri HAR

    func filteredHAREntries(filter: String,
                            selectedIds: Set<String>? = nil)
        -> [HAREntry] {
        var entries = harEntries
        if let selectedIds, !selectedIds.isEmpty {
            entries = entries.filter {
                selectedIds.contains($0.id)
            }
        }
        switch filter.lowercased() {
        case "xhr", "fetch", "xhr-fetch", "xhr_fetch":
            return entries.filter { $0.isXHRFetch }
        case "successful", "sukses", "ok":
            return entries.filter { $0.isSuccessful }
        case "picked", "selected", "pilihan":
            return entries
        default:
            return entries
        }
    }

    // MARK: Ekspor HAR 1.2

    func harJSONData(entries: [HAREntry]) throws -> Data {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime,
                             .withFractionalSeconds]
        let harEntriesJSON: [[String: Any]] = entries.map { e in
            let query = URLComponents(string: e.url)?
                .queryItems?.map {
                    ["name": $0.name, "value": $0.value ?? ""]
                } ?? []
            var request: [String: Any] = [
                "method": e.method,
                "url": e.url,
                "httpVersion": "HTTP/1.1",
                "cookies": [] as [[String: Any]],
                "headers": e.requestHeaders.map {
                    ["name": $0.name, "value": $0.value]
                },
                "queryString": query,
                "headersSize": -1,
                "bodySize": Data(e.requestBody.utf8).count,
            ]
            if !e.requestBody.isEmpty {
                request["postData"] = [
                    "mimeType": e.requestContentType,
                    "text": e.requestBody,
                ]
            }
            return [
                "startedDateTime": iso.string(
                    from: Date(
                        timeIntervalSince1970: e.startedAt)),
                "time": e.timeMs,
                "request": request,
                "response": [
                    "status": e.status,
                    "statusText": e.statusText,
                    "httpVersion": "HTTP/1.1",
                    "cookies": [] as [[String: Any]],
                    "headers": e.responseHeaders.map {
                        ["name": $0.name, "value": $0.value]
                    },
                    "content": [
                        "size": Data(e.responseBody.utf8).count,
                        "mimeType": e.mimeType,
                        "text": e.responseBody,
                    ],
                    "redirectURL": "",
                    "headersSize": -1,
                    "bodySize": Data(e.responseBody.utf8).count,
                ] as [String: Any],
                "cache": [:] as [String: Any],
                "timings": [
                    "send": 0,
                    "wait": e.timeMs,
                    "receive": 0,
                ],
                "_mjrKind": e.kind,
                "_mjrTruncated": e.truncated,
            ]
        }
        let root: [String: Any] = [
            "log": [
                "version": "1.2",
                "creator": ["name": "MJR Files",
                            "version": "0.3.72"],
                "pages": [] as [[String: Any]],
                "entries": harEntriesJSON,
                "comment": "Hook JS fetch/XHR + navigasi "
                    + "WebKit. Subresource parser, header "
                    + "Cookie asli, dan status navigasi "
                    + "dokumen tidak tertangkap WebKit.",
            ] as [String: Any],
        ]
        return try JSONSerialization.data(
            withJSONObject: root,
            options: [.prettyPrinted, .sortedKeys])
    }

    // Simpan ke Documents/MJR Files/AI/ (helper yang sama
    // dengan save_file AI). Mengembalikan URL file.
    func saveDataToAI(name: String, data: Data) throws -> URL {
        let target = aiUniqueFileURL(
            try aiSaveFileURL(name: name, folder: ""))
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
        return target
    }

    func exportHAR(name: String = "",
                   entries: [HAREntry]? = nil) throws -> URL {
        let list = entries ?? harEntries
        guard !list.isEmpty else {
            throw RemoteError.message(
                "Belum ada entri HAR. Nyalakan rekam HAR, "
                + "buka halaman, lalu ekspor.")
        }
        let fileName = name.isEmpty
            ? "browser-\(Self.fileStamp()).har"
            : (name.lowercased().hasSuffix(".har")
                ? name : name + ".har")
        return try saveDataToAI(
            name: fileName,
            data: try harJSONData(entries: list))
    }

    static func fileStamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }

    static func relativeAIPath(_ url: URL) -> String {
        let docs = aiDocumentsURL().path
        return url.path.hasPrefix(docs + "/")
            ? String(url.path.dropFirst(docs.count + 1))
            : url.lastPathComponent
    }

    // MARK: Generator Python dari HAR

    static func pythonLiteral(_ value: String) -> String {
        // Literal string JSON valid sebagai literal Python
        // untuk teks biasa (escape \" \\ \n \uXXXX).
        if let data = try? JSONSerialization.data(
            withJSONObject: [value]),
           let s = String(data: data, encoding: .utf8) {
            return String(s.dropFirst().dropLast())
        }
        return "\"\""
    }

    static func pythonDictLiteral(
        _ pairs: [(String, String)], indent: String) -> String {
        if pairs.isEmpty { return "{}" }
        let lines = pairs.map {
            indent + "    " + pythonLiteral($0.0) + ": "
                + pythonLiteral($0.1) + ","
        }
        return "{\n" + lines.joined(separator: "\n")
            + "\n" + indent + "}"
    }

    func generatePython(entries: [HAREntry],
                        name: String) -> String {
        var cookies: [(String, String)] = []
        var cookieSeen = Set<String>()
        for entry in entries {
            if let cookie = entry.headerValue(
                "Cookie", in: entry.requestHeaders) {
                for part in cookie.split(separator: ";") {
                    let pair = part.trimmingCharacters(
                        in: .whitespaces)
                    guard let eq = pair.firstIndex(of: "=")
                    else { continue }
                    let key = String(pair[..<eq])
                    let value = String(pair[pair.index(
                        after: eq)...])
                    if cookieSeen.insert(key).inserted {
                        cookies.append((key, value))
                    } else if let i = cookies.firstIndex(
                        where: { $0.0 == key }) {
                        cookies[i].1 = value
                    }
                }
            }
        }
        var out = "# " + name + "\n"
        out += "# Dibuat MJR Files dari rekaman HAR browser.\n"
        out += "# PERINGATAN: file ini memuat header/cookie "
            + "ASLI\n# (termasuk Authorization/Cookie bila ada "
            + "di rekaman).\n# Jangan dibagikan tanpa "
            + "membersihkannya dulu.\n"
        out += "import json\nimport requests\n\n\n"
        out += "def main():\n"
        out += "    session = requests.Session()\n"
        if !cookies.isEmpty {
            out += "    session.cookies.update("
                + Self.pythonDictLiteral(
                    cookies, indent: "    ") + ")\n"
        }
        let dropHeaders: Set<String> = [
            "host", "content-length", "cookie",
            "accept-encoding", "connection",
        ]
        for (index, entry) in entries.enumerated() {
            let n = index + 1
            let components = URLComponents(string: entry.url)
            var base = components
            let params: [(String, String)] =
                (components?.queryItems ?? []).map {
                    ($0.name, $0.value ?? "")
                }
            base?.queryItems = nil
            let url = base?.string ?? entry.url
            let headers: [(String, String)] =
                entry.requestHeaders
                    .filter {
                        !dropHeaders.contains(
                            $0.name.lowercased())
                    }
                    .map { ($0.name, $0.value) }
            out += "\n    # \(n). \(entry.method) "
                + "\(entry.url) (status rekaman: "
                + "\(entry.status == 0 ? "-" : String(entry.status)))\n"
            out += "    headers_\(n) = "
                + Self.pythonDictLiteral(
                    headers, indent: "    ") + "\n"
            var call = "    resp_\(n) = session.request(\n"
            call += "        "
                + Self.pythonLiteral(entry.method) + ",\n"
            call += "        " + Self.pythonLiteral(url) + ",\n"
            call += "        headers=headers_\(n),\n"
            if !params.isEmpty {
                call += "        params="
                    + Self.pythonDictLiteral(
                        params, indent: "        ") + ",\n"
            }
            let body = entry.requestBody
            let contentType = entry.requestContentType
                .lowercased()
            if !body.isEmpty {
                if contentType.contains("json"),
                   let data = body.data(using: .utf8),
                   (try? JSONSerialization.jsonObject(
                       with: data)) != nil {
                    call += "        json=json.loads("
                        + Self.pythonLiteral(body) + "),\n"
                } else if contentType.contains(
                    "application/x-www-form-urlencoded") {
                    var form: [(String, String)] = []
                    var formComponents = URLComponents()
                    formComponents.query = body
                    form = (formComponents.queryItems ?? [])
                        .map { ($0.name, $0.value ?? "") }
                    if form.isEmpty {
                        call += "        data="
                            + Self.pythonLiteral(body) + ",\n"
                    } else {
                        call += "        data="
                            + Self.pythonDictLiteral(
                                form, indent: "        ")
                            + ",\n"
                    }
                } else {
                    call += "        data="
                        + Self.pythonLiteral(body)
                        + ".encode(\"utf-8\"),\n"
                }
            }
            call += "        timeout=30,\n    )\n"
            out += call
            out += "    print(\"[\(n)]\", resp_\(n).status_code,"
                + " resp_\(n).url)\n"
            let ext = entry.mimeType.contains("json")
                ? "json"
                : entry.mimeType.contains("html")
                    ? "html" : "txt"
            out += "    with open(\"response_\(n).\(ext)\","
                + " \"wb\") as f:\n"
            out += "        f.write(resp_\(n).content)\n"
        }
        out += "\n\nif __name__ == \"__main__\":\n    main()\n"
        return out
    }


    // MARK: Generator PHP (cURL) dari HAR

    static func phpLiteral(_ value: String) -> String {
        "'" + value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            + "'"
    }

    static func phpArrayLiteral(
        _ pairs: [(String, String)], indent: String) -> String {
        if pairs.isEmpty { return "[]" }
        let lines = pairs.map {
            indent + "    " + phpLiteral($0.0) + " => "
                + phpLiteral($0.1) + ","
        }
        return "[\n" + lines.joined(separator: "\n")
            + "\n" + indent + "]"
    }

    func generatePHP(entries: [HAREntry],
                     name: String) -> String {
        var cookies: [(String, String)] = []
        var cookieSeen = Set<String>()
        for entry in entries {
            if let cookie = entry.headerValue(
                "Cookie", in: entry.requestHeaders) {
                for part in cookie.split(separator: ";") {
                    let pair = part.trimmingCharacters(
                        in: .whitespaces)
                    guard let eq = pair.firstIndex(of: "=")
                    else { continue }
                    let key = String(pair[..<eq])
                    let value = String(pair[pair.index(
                        after: eq)...])
                    if cookieSeen.insert(key).inserted {
                        cookies.append((key, value))
                    } else if let i = cookies.firstIndex(
                        where: { $0.0 == key }) {
                        cookies[i].1 = value
                    }
                }
            }
        }
        let safeName = name
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        var out = "<?php\n// " + safeName + "\n"
        out += "// Dibuat MJR Files dari rekaman HAR browser.\n"
        out += "// PERINGATAN: file ini memuat header/cookie "
            + "ASLI\n// (termasuk Authorization/Cookie bila ada "
            + "di rekaman).\n// Jangan dibagikan tanpa "
            + "membersihkannya dulu.\n"
        out += "// Butuh PHP CLI dengan ekstensi cURL: "
            + "php script.php\n\n"
        out += "$cookieJar = __DIR__ . '/cookies.txt';\n"
        let cookieString = cookies
            .map { $0.0 + "=" + $0.1 }
            .joined(separator: "; ")
        out += "$cookieString = "
            + Self.phpLiteral(cookieString) + ";\n"
        let dropHeaders: Set<String> = [
            "host", "content-length", "cookie",
            "accept-encoding", "connection",
        ]
        for (index, entry) in entries.enumerated() {
            let n = index + 1
            let components = URLComponents(string: entry.url)
            var base = components
            let params: [(String, String)] =
                (components?.queryItems ?? []).map {
                    ($0.name, $0.value ?? "")
                }
            base?.queryItems = nil
            let url = base?.string ?? entry.url
            let headers: [(String, String)] =
                entry.requestHeaders
                    .filter {
                        !dropHeaders.contains(
                            $0.name.lowercased())
                    }
                    .map { ($0.name, $0.value) }
            out += "\n// \(n). \(entry.method) \(entry.url) "
                + "(status rekaman: "
                + "\(entry.status == 0 ? "-" : String(entry.status)))\n"
            if params.isEmpty {
                out += "$url\(n) = "
                    + Self.phpLiteral(url) + ";\n"
            } else {
                out += "$url\(n) = "
                    + Self.phpLiteral(url)
                    + " . '?' . http_build_query("
                    + Self.phpArrayLiteral(
                        params, indent: "") + ");\n"
            }
            out += "$headers\(n) = [\n"
            for header in headers {
                out += "    "
                    + Self.phpLiteral(
                        header.0 + ": " + header.1) + ",\n"
            }
            out += "];\n"
            let body = entry.requestBody
            let contentType = entry.requestContentType
                .lowercased()
            var hasBody = false
            if !body.isEmpty {
                hasBody = true
                if contentType.contains("json"),
                   let data = body.data(using: .utf8),
                   (try? JSONSerialization.jsonObject(
                       with: data)) != nil {
                    out += "$body\(n) = json_encode("
                        + "json_decode("
                        + Self.phpLiteral(body)
                        + ", true));\n"
                } else if contentType.contains(
                    "application/x-www-form-urlencoded") {
                    var formComponents = URLComponents()
                    formComponents.query = body
                    let form: [(String, String)] =
                        (formComponents.queryItems ?? [])
                            .map { ($0.name, $0.value ?? "") }
                    if form.isEmpty {
                        out += "$body\(n) = "
                            + Self.phpLiteral(body) + ";\n"
                    } else {
                        out += "$body\(n) = "
                            + "http_build_query("
                            + Self.phpArrayLiteral(
                                form, indent: "") + ");\n"
                    }
                } else {
                    out += "$body\(n) = "
                        + Self.phpLiteral(body) + ";\n"
                }
            }
            out += "$ch = curl_init();\n"
            out += "curl_setopt_array($ch, [\n"
            out += "    CURLOPT_URL => $url\(n),\n"
            out += "    CURLOPT_CUSTOMREQUEST => "
                + Self.phpLiteral(entry.method) + ",\n"
            out += "    CURLOPT_RETURNTRANSFER => true,\n"
            out += "    CURLOPT_FOLLOWLOCATION => true,\n"
            out += "    CURLOPT_MAXREDIRS => 5,\n"
            out += "    CURLOPT_TIMEOUT => 30,\n"
            out += "    CURLOPT_ENCODING => '',\n"
            out += "    CURLOPT_HTTPHEADER => "
                + "$headers\(n),\n"
            out += "    CURLOPT_COOKIE => $cookieString,\n"
            out += "    CURLOPT_COOKIEJAR => $cookieJar,\n"
            out += "    CURLOPT_COOKIEFILE => $cookieJar,\n"
            if entry.method.uppercased() == "HEAD" {
                out += "    CURLOPT_NOBODY => true,\n"
            }
            if hasBody {
                out += "    CURLOPT_POSTFIELDS => "
                    + "$body\(n),\n"
            }
            out += "]);\n"
            out += "$response\(n) = curl_exec($ch);\n"
            out += "$status\(n) = curl_getinfo($ch, "
                + "CURLINFO_RESPONSE_CODE);\n"
            out += "if ($response\(n) === false) {\n"
            out += "    fwrite(STDERR, '[\(n)] curl error: ' "
                + ". curl_error($ch) . PHP_EOL);\n"
            out += "    $response\(n) = '';\n}\n"
            out += "curl_close($ch);\n"
            out += "echo '[\(n)] ' . $status\(n) . ' ' "
                + ". $url\(n) . PHP_EOL;\n"
            let ext = entry.mimeType.contains("json")
                ? "json"
                : entry.mimeType.contains("html")
                    ? "html" : "txt"
            out += "file_put_contents(__DIR__ . "
                + "'/response_\(n).\(ext)', $response\(n));\n"
        }
        return out
    }

    // Simpan ke menu Script + file .py/.php di
    // Documents/MJR Files/AI untuk dibagikan. Python:
    // kind python grup Python. PHP: tidak ada kind php di
    // menu Script (hanya shell/python/timpa), jadi code
    // menu Script adalah shell heredoc `php <<'PHPEOF'`
    // grup PHP supaya Run di server menjalankan PHP CLI,
    // sedangkan file .php mentah siap `php file.php`.
    // Mengembalikan (nama script, id, path file).
    func saveScript(name rawName: String,
                    entries: [HAREntry],
                    language rawLanguage: String)
        throws -> (scriptName: String, scriptId: String,
                   filePath: String) {
        guard !entries.isEmpty else {
            throw RemoteError.message(
                "Belum ada entri HAR untuk dijadikan script. "
                + "Rekam HAR dulu.")
        }
        let language = rawLanguage.lowercased()
        guard language == "python" || language == "php"
        else {
            throw RemoteError.message(
                "Bahasa script tidak dikenal: "
                + "\(rawLanguage). Pakai python atau php.")
        }
        let isPHP = language == "php"
        var name = rawName.trimmingCharacters(
            in: .whitespacesAndNewlines)
        for suffix in [".py", ".php"]
        where name.lowercased().hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
        }
        let finalName = name.isEmpty
            ? "Browser HAR \(Self.fileStamp())" : name
        let code = isPHP
            ? generatePHP(entries: entries, name: finalName)
            : generatePython(entries: entries,
                             name: finalName)
        let scriptCode: String
        if isPHP {
            var delimiter = "PHPEOF"
            while code.split(separator: "\n").contains(
                Substring(delimiter)) {
                delimiter += "X"
            }
            scriptCode = "php <<'\(delimiter)'\n" + code
                + (code.hasSuffix("\n") ? "" : "\n")
                + delimiter + "\n"
        } else {
            scriptCode = code
        }
        let saved = try aiSaveScriptToLibrary(
            name: finalName, code: scriptCode,
            group: isPHP ? "PHP" : "Python",
            kind: isPHP ? "shell" : "python",
            updateExisting: false)
        let fileName = finalName + (isPHP ? ".php" : ".py")
        let url = try saveDataToAI(
            name: fileName, data: Data(code.utf8))
        return (saved.name, saved.id, Self.relativeAIPath(url))
    }

    func savePythonScript(name rawName: String,
                          entries: [HAREntry])
        throws -> (scriptName: String, scriptId: String,
                   filePath: String) {
        try saveScript(name: rawName, entries: entries,
                       language: "python")
    }

    func savePHPScript(name rawName: String,
                       entries: [HAREntry])
        throws -> (scriptName: String, scriptId: String,
                   filePath: String) {
        try saveScript(name: rawName, entries: entries,
                       language: "php")
    }

    // MARK: Klien Remote VPS (backend/browser_server.py)

    private func remoteBaseURL() throws -> URL {
        let raw = remoteEndpoint.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            throw RemoteError.message(
                "Remote VPS belum dikonfigurasi. Isi endpoint "
                + "browser_server.py di tab Remote VPS.")
        }
        let withScheme = raw.contains("://")
            ? raw : "http://" + raw
        guard let url = URL(string: withScheme),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            throw RemoteError.message(
                "Endpoint Remote VPS tidak valid: \(raw)")
        }
        return url
    }

    func remoteRequest(path: String, method: String = "GET",
                       body: [String: Any]? = nil)
        async throws -> (data: Data, json: [String: Any]) {
        let base = try remoteBaseURL()
        var url = base
        for part in path.split(separator: "/") {
            url = url.appendingPathComponent(String(part))
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        if !remoteToken.isEmpty {
            request.setValue("Bearer " + remoteToken,
                             forHTTPHeaderField: "Authorization")
            request.setValue(remoteToken,
                             forHTTPHeaderField: "X-MJR-Token")
        }
        if let body {
            request.setValue("application/json",
                             forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(
                withJSONObject: body)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared
                .data(for: request)
        } catch {
            remoteConnected = false
            throw RemoteError.message(
                "Remote VPS tidak terjangkau di "
                + "\(base.absoluteString): "
                + error.localizedDescription
                + " Pastikan browser_server.py jalan di VPS "
                + "dan endpoint/port benar.")
        }
        let code = (response as? HTTPURLResponse)?
            .statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(
            with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(code) else {
            remoteConnected = false
            let detail = (json["error"] as? String)
                ?? (json["message"] as? String)
                ?? String(data: data.prefix(300),
                          encoding: .utf8) ?? ""
            throw RemoteError.message(
                "Remote VPS HTTP \(code) di \(path)"
                + (detail.isEmpty ? "" : ": " + detail))
        }
        remoteConnected = true
        return (data, json)
    }

    static func remoteText(from json: [String: Any],
                           fallback: String) -> String {
        for key in ["text", "content", "extract", "result",
                    "message"] {
            if let value = json[key] as? String,
               !value.isEmpty {
                var out = ""
                if let title = json["title"] as? String,
                   !title.isEmpty {
                    out += "Judul: \(title)\n"
                }
                if let url = json["url"] as? String,
                   !url.isEmpty {
                    out += "URL: \(url)\n\n"
                }
                out += value.count > 10000
                    ? String(value.prefix(10000))
                        + "\n\n[…dipotong]"
                    : value
                if let links = json["links"]
                    as? [[String: Any]], !links.isEmpty {
                    out += "\n\nLink penting:"
                    for link in links.prefix(40) {
                        let label = (link["text"] as? String)
                            ?? ""
                        let href = (link["href"] as? String)
                            ?? ""
                        out += "\n- "
                            + (label.isEmpty ? href : label)
                            + " — " + href
                    }
                }
                return out
            }
        }
        if let data = try? JSONSerialization.data(
            withJSONObject: json,
            options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: data, encoding: .utf8),
           text != "{}" {
            return String(text.prefix(8000))
        }
        return fallback
    }

    func remoteHealth() async throws -> String {
        let (_, json) = try await remoteRequest(path: "/health")
        let running = (json["chromium_running"] as? Bool)
            ?? false
        let version = (json["version"] as? String) ?? "?"
        let tabCount = (json["tabs"] as? NSNumber)?.intValue
            ?? 0
        remoteStatus = "Remote VPS v\(version) · Chromium "
            + (running ? "jalan" : "belum jalan")
            + " · \(tabCount) tab"
            + ((json["har_recording"] as? Bool) == true
                ? " · HAR merekam" : "")
        return remoteStatus
    }

    // Langkah tugas AI dari server (GET /task) untuk
    // daftar langkah di mode Remote.
    func remoteFetchTask() async throws {
        let (_, json) = try await remoteRequest(path: "/task")
        if let steps = json["steps"] as? [[String: Any]] {
            let lines = steps.map { step -> String in
                let action = (step["action"] as? String) ?? ""
                let detail = (step["detail"] as? String) ?? ""
                return detail.isEmpty
                    ? action : action + ": " + detail
            }
            if !lines.isEmpty { aiSteps = lines }
        }
    }

    // Hentikan tugas AI di server (POST /stop) + lokal.
    func remoteStop() async throws -> String {
        requestAIStop()
        let (_, json) = try await remoteRequest(
            path: "/stop", method: "POST", body: [:])
        return Self.remoteText(
            from: json,
            fallback: "Tugas AI remote dihentikan user.")
    }

    @discardableResult
    func remoteRefreshTabs() async throws -> [BrowserTabInfo] {
        let (_, json) = try await remoteRequest(path: "/tabs")
        var list: [[String: Any]] = []
        if let tabs = json["tabs"] as? [[String: Any]] {
            list = tabs
        }
        remoteTabs = list.map { item in
            BrowserTabInfo(
                id: (item["id"] as? String)
                    ?? (item["tab_id"] as? String)
                    ?? UUID().uuidString,
                url: (item["url"] as? String) ?? "",
                title: (item["title"] as? String) ?? "")
        }
        if let active = json["active_tab_id"] as? String
            ?? json["activeTabId"] as? String {
            remoteActiveTabId = active
        } else if !remoteTabs.contains(
            where: { $0.id == remoteActiveTabId }) {
            remoteActiveTabId = remoteTabs.first?.id ?? ""
        }
        return remoteTabs
    }

    func remoteOpen(urlString: String) async throws -> String {
        let url = try browserResolveAddress(urlString)
        let (_, json) = try await remoteRequest(
            path: "/open", method: "POST",
            body: ["url": url.absoluteString,
                   "new_tab": true])
        if let tab = json["tab"] as? [String: Any],
           let id = tab["id"] as? String {
            remoteActiveTabId = id
        } else if let id = json["tab_id"] as? String
            ?? json["id"] as? String {
            remoteActiveTabId = id
        }
        _ = try? await remoteRefreshTabs()
        _ = try? await remoteFetchScreenshot()
        if let tab = json["tab"] as? [String: Any] {
            let title = (tab["title"] as? String) ?? ""
            let tabURL = (tab["url"] as? String)
                ?? url.absoluteString
            return "Remote membuka tab baru\n"
                + (title.isEmpty ? "" : "Judul: \(title)\n")
                + "URL: \(tabURL)"
        }
        return Self.remoteText(
            from: json,
            fallback: "Remote membuka \(url.absoluteString)")
    }

    func remoteClose(tabId: String) async throws -> String {
        let (_, json) = try await remoteRequest(
            path: "/close", method: "POST",
            body: ["tab_id": tabId])
        _ = try? await remoteRefreshTabs()
        return Self.remoteText(from: json,
                               fallback: "Tab remote ditutup.")
    }

    func remoteClick(selector: String, text: String,
                     x: Double?, y: Double?,
                     tabId: String) async throws -> String {
        var body: [String: Any] = ["tab_id": tabId]
        if !selector.isEmpty { body["selector"] = selector }
        if !text.isEmpty { body["text"] = text }
        if let x { body["x"] = x }
        if let y { body["y"] = y }
        let (_, json) = try await remoteRequest(
            path: "/click", method: "POST", body: body)
        _ = try? await remoteFetchScreenshot()
        return Self.remoteText(from: json,
                               fallback: "Klik remote terkirim.")
    }

    func remoteType(selector: String, value: String,
                    tabId: String) async throws -> String {
        try Self.refuseSensitiveFieldHint(selector)
        let (_, json) = try await remoteRequest(
            path: "/type", method: "POST",
            body: ["tab_id": tabId, "selector": selector,
                   "value": value, "text": value])
        _ = try? await remoteFetchScreenshot()
        return Self.remoteText(from: json,
                               fallback: "Teks remote terkirim.")
    }

    func remoteScroll(direction: String, amount: Int,
                      tabId: String) async throws -> String {
        let (_, json) = try await remoteRequest(
            path: "/scroll", method: "POST",
            body: ["tab_id": tabId, "direction": direction,
                   "amount": amount])
        _ = try? await remoteFetchScreenshot()
        return Self.remoteText(from: json,
                               fallback: "Scroll remote terkirim.")
    }

    func remoteExtract(tabId: String) async throws -> String {
        let (_, json) = try await remoteRequest(
            path: "/extract", method: "POST",
            body: ["tab_id": tabId])
        return Self.remoteText(
            from: json,
            fallback: "(remote tidak mengembalikan teks)")
    }

    @discardableResult
    func remoteFetchScreenshot() async throws -> Data {
        let (data, json) = try await remoteRequest(
            path: "/screenshot", method: "POST",
            body: ["tab_id": remoteActiveTabId])
        var png: Data? = nil
        for key in ["image_base64", "png_base64",
                    "screenshot_base64", "data"] {
            if let b64 = json[key] as? String {
                let cleaned = b64
                    .replacingOccurrences(
                        of: "data:image/png;base64,",
                        with: "")
                png = Data(base64Encoded: cleaned)
                if png != nil { break }
            }
        }
        if png == nil, data.count > 8,
           data.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]) {
            png = data
        }
        guard let png, let image = MJRImage(data: png) else {
            throw RemoteError.message(
                "Screenshot remote tidak berisi PNG yang valid.")
        }
        remoteScreenshot = image
        if let width = (json["width"] as? NSNumber)?.doubleValue,
           let height = (json["height"] as? NSNumber)?
               .doubleValue, width > 0, height > 0 {
            remoteViewportSize = CGSize(width: width,
                                        height: height)
        } else {
            remoteViewportSize = image.size
        }
        return png
    }

    func remoteHARStart() async throws -> String {
        harEntries.removeAll()
        let (_, json) = try await remoteRequest(
            path: "/har/start", method: "POST", body: [:])
        harRecording = true
        return Self.remoteText(
            from: json, fallback: "Rekam HAR remote dimulai.")
    }

    func remoteHARStop() async throws -> String {
        let (_, json) = try await remoteRequest(
            path: "/har/stop", method: "POST", body: [:])
        harRecording = false
        // /har/stop hanya mengembalikan jumlah; entri
        // lengkap diambil dari GET /har.
        _ = try? await remoteHARFetch()
        return "Rekam HAR remote berhenti. "
            + "\(harEntries.count) entri di app."
    }

    @discardableResult
    func remoteHARFetch() async throws -> Int {
        let (_, json) = try await remoteRequest(path: "/har")
        let parsed = Self.parseRemoteHAREntries(json)
        if !parsed.isEmpty { harEntries = parsed }
        return harEntries.count
    }

    // Terima bentuk HAR 1.2 ({log:{entries}}) maupun daftar
    // datar ({entries:[{method,url,status,...}]}).
    static func parseRemoteHAREntries(
        _ json: [String: Any]) -> [HAREntry] {
        var rawList: [[String: Any]] = []
        let root = (json["har"] as? [String: Any]) ?? json
        if let log = root["log"] as? [String: Any],
           let entries = log["entries"] as? [[String: Any]] {
            rawList = entries
        } else if let entries = root["entries"]
                    as? [[String: Any]] {
            rawList = entries
        }
        return rawList.compactMap { item in
            var entry = HAREntry()
            entry.kind = "remote"
            if let request = item["request"] as? [String: Any] {
                entry.method = (request["method"] as? String)
                    ?? "GET"
                entry.url = (request["url"] as? String) ?? ""
                entry.requestHeaders = parseNameValues(
                    request["headers"])
                if let post = request["postData"]
                    as? [String: Any] {
                    entry.requestBody =
                        (post["text"] as? String) ?? ""
                }
            } else {
                entry.method = (item["method"] as? String)
                    ?? "GET"
                entry.url = (item["url"] as? String) ?? ""
                entry.requestHeaders = parseNameValues(
                    item["requestHeaders"]
                        ?? item["request_headers"])
                entry.requestBody =
                    (item["requestBody"] as? String)
                    ?? (item["request_body"] as? String) ?? ""
            }
            if let response = item["response"]
                as? [String: Any] {
                entry.status = (response["status"] as? NSNumber)?
                    .intValue ?? 0
                entry.statusText =
                    (response["statusText"] as? String) ?? ""
                entry.responseHeaders = parseNameValues(
                    response["headers"])
                if let content = response["content"]
                    as? [String: Any] {
                    entry.responseBody =
                        (content["text"] as? String) ?? ""
                    entry.mimeType =
                        (content["mimeType"] as? String) ?? ""
                }
            } else {
                entry.status = (item["status"] as? NSNumber)?
                    .intValue ?? 0
                entry.statusText =
                    (item["statusText"] as? String) ?? ""
                entry.responseHeaders = parseNameValues(
                    item["responseHeaders"]
                        ?? item["response_headers"])
                entry.responseBody =
                    (item["responseBody"] as? String)
                    ?? (item["response_body"] as? String) ?? ""
                entry.mimeType =
                    (item["mimeType"] as? String) ?? ""
            }
            entry.timeMs = (item["time"] as? NSNumber)?
                .doubleValue
                ?? (item["timeMs"] as? NSNumber)?.doubleValue
                ?? 0
            if let started = item["startedDateTime"] as? String,
               let date = ISO8601DateFormatter()
                   .date(from: started) {
                entry.startedAt = date.timeIntervalSince1970
            }
            return entry.url.isEmpty ? nil : entry
        }
    }
}

// MARK: - Executor tool AI browser_*
//
// Satu pintu untuk semua tool browser baru + pemetaan
// legacy browser_action. Mode dari BrowserStore
// (Lokal/Remote VPS), argumen "mode" opsional menimpa
// per panggilan. Hasil selalu diredaksi rahasianya;
// nilai Authorization/Cookie penuh hanya masuk file
// script Python/PHP tersimpan, tidak pernah ke hasil tool.

func browserToolNames() -> [String] {
    ["browser_open", "browser_list_tabs", "browser_close_tab",
     "browser_click", "browser_type", "browser_scroll",
     "browser_extract", "browser_screenshot",
     "browser_har_start", "browser_har_stop",
     "browser_har_export", "browser_make_python_script",
     "browser_make_php_script",
     "browser_action"]
}

func browserToolDetail(tool: String,
                       args: [String: Any]) -> String {
    var parts = [tool]
    for key in ["action", "url", "text", "selector",
                "direction", "mode", "name", "filter",
                "language",
                "tab_id"] {
        if let value = args[key] as? String, !value.isEmpty {
            // value/type tidak ditampilkan (bisa sensitif).
            parts.append("\(key)=\(value)")
        }
    }
    if let amount = args["amount"] as? NSNumber {
        parts.append("amount=\(amount.intValue)")
    }
    if tool == "browser_make_python_script"
        || tool == "browser_make_php_script" {
        parts.append("script memuat header/cookie asli "
                     + "rekaman — jangan dibagikan")
    }
    return parts.joined(separator: " ")
}

@MainActor
func browserToolPerform(tool: String,
                        args: [String: Any]) async throws
    -> String {
    let store = BrowserStore.shared
    func str(_ key: String) -> String {
        (args[key] as? String) ?? ""
    }
    func intArg(_ key: String, _ fallback: Int) -> Int {
        (args[key] as? NSNumber)?.intValue ?? fallback
    }
    // Pemetaan legacy browser_action -> tool baru.
    var effectiveTool = tool
    if tool == "browser_action" {
        switch str("action").lowercased() {
        case "open": effectiveTool = "browser_open"
        case "click": effectiveTool = "browser_click"
        case "type": effectiveTool = "browser_type"
        case "scroll": effectiveTool = "browser_scroll"
        case "extract": effectiveTool = "browser_extract"
        case "back":
            store.beginAIAction("AI: kembali (back)")
            defer { store.endAIAction() }
            if store.mode == .remote {
                throw RemoteError.message(
                    "back tidak tersedia di mode Remote VPS; "
                    + "pakai browser_open ke URL sebelumnya.")
            }
            guard store.canGoBack else {
                return "Tidak ada halaman sebelumnya.\n\n"
                    + (try await store.localExtract())
            }
            store.goBack()
            try? await Task.sleep(
                nanoseconds: 1_000_000_000)
            return try await store.localExtract()
        default:
            throw RemoteError.message(
                "action browser tidak dikenal: "
                + str("action")
                + ". Pakai open/click/type/scroll/back/extract.")
        }
    }
    let modeArg = str("mode").lowercased()
    let mode: BrowserMode =
        (modeArg == "remote" || modeArg == "remote_vps"
            || modeArg == "vps")
        ? .remote
        : (modeArg == "lokal" || modeArg == "local")
            ? .lokal : store.mode
    let tabId = str("tab_id")
    store.beginAIAction(
        "AI: \(browserToolDetail(tool: effectiveTool, args: args))")
    defer { store.endAIAction() }
    try store.checkAIStop()
    let result: String
    switch effectiveTool {
    case "browser_open":
        let url = str("url").isEmpty ? str("text") : str("url")
        guard !url.isEmpty else {
            throw RemoteError.message(
                "browser_open butuh url.")
        }
        store.setAIStatus("AI membuka \(url) (\(mode.label))")
        result = mode == .remote
            ? try await store.remoteOpen(urlString: url)
            : try await store.localOpen(
                urlString: url,
                tabId: tabId.isEmpty ? nil : tabId)
    case "browser_list_tabs":
        if mode == .remote {
            let tabs = try await store.remoteRefreshTabs()
            result = tabs.isEmpty
                ? "Tidak ada tab remote."
                : tabs.map {
                    "- \($0.id) · \($0.displayTitle) · \($0.url)"
                        + ($0.id == store.remoteActiveTabId
                            ? " (aktif)" : "")
                }.joined(separator: "\n")
        } else {
            result = store.tabs.isEmpty
                ? "Tidak ada tab lokal."
                : store.tabs.map {
                    "- \($0.id) · \($0.displayTitle) · \($0.url)"
                        + ($0.id == store.activeTabId
                            ? " (aktif)" : "")
                }.joined(separator: "\n")
        }
    case "browser_close_tab":
        if mode == .remote {
            let id = tabId.isEmpty
                ? store.remoteActiveTabId : tabId
            guard !id.isEmpty else {
                throw RemoteError.message(
                    "Tidak ada tab remote untuk ditutup.")
            }
            result = try await store.remoteClose(tabId: id)
        } else {
            let id = tabId.isEmpty ? store.activeTabId : tabId
            guard !id.isEmpty else {
                throw RemoteError.message(
                    "Tidak ada tab lokal untuk ditutup.")
            }
            store.closeTab(id)
            result = "Tab lokal ditutup. Sisa "
                + "\(store.tabs.count) tab."
        }
    case "browser_click":
        store.setAIStatus("AI klik "
            + (str("text").isEmpty
                ? str("selector") : str("text")))
        if mode == .remote {
            result = try await store.remoteClick(
                selector: str("selector"), text: str("text"),
                x: (args["x"] as? NSNumber)?.doubleValue,
                y: (args["y"] as? NSNumber)?.doubleValue,
                tabId: tabId.isEmpty
                    ? store.remoteActiveTabId : tabId)
        } else {
            result = try await store.localClick(
                selector: str("selector"), text: str("text"),
                tabId: tabId.isEmpty ? nil : tabId)
        }
    case "browser_type":
        let value = str("value").isEmpty
            ? str("text") : str("value")
        store.setAIStatus("AI mengisi field "
            + str("selector"))
        if mode == .remote {
            result = try await store.remoteType(
                selector: str("selector"), value: value,
                tabId: tabId.isEmpty
                    ? store.remoteActiveTabId : tabId)
        } else {
            result = try await store.localType(
                selector: str("selector"), value: value,
                tabId: tabId.isEmpty ? nil : tabId)
        }
    case "browser_scroll":
        let direction = str("direction").isEmpty
            ? "down" : str("direction")
        let amount = intArg("amount", 800)
        result = mode == .remote
            ? try await store.remoteScroll(
                direction: direction, amount: amount,
                tabId: tabId.isEmpty
                    ? store.remoteActiveTabId : tabId)
            : try await store.localScroll(
                direction: direction, amount: amount,
                tabId: tabId.isEmpty ? nil : tabId)
    case "browser_extract":
        result = mode == .remote
            ? try await store.remoteExtract(
                tabId: tabId.isEmpty
                    ? store.remoteActiveTabId : tabId)
            : try await store.localExtract(
                tabId: tabId.isEmpty ? nil : tabId)
    case "browser_screenshot":
        let png = mode == .remote
            ? try await store.remoteFetchScreenshot()
            : try await store.localScreenshotPNG(
                tabId: tabId.isEmpty ? nil : tabId)
        let name = str("name").isEmpty
            ? "browser-\(BrowserStore.fileStamp()).png"
            : (str("name").lowercased().hasSuffix(".png")
                ? str("name") : str("name") + ".png")
        let url = try store.saveDataToAI(name: name, data: png)
        result = "Screenshot tersimpan: "
            + BrowserStore.relativeAIPath(url)
            + " · \(aiFileSizeText(png.count))"
            + " (Files > On My iPhone > "
            + BrowserStore.relativeAIPath(url) + ")"
    case "browser_har_start":
        if mode == .remote {
            result = try await store.remoteHARStart()
        } else {
            store.startHAR()
            result = "Rekam HAR lokal dimulai (fetch/XHR + "
                + "navigasi). Batas: subresource parser, "
                + "header Cookie asli, dan status navigasi "
                + "dokumen tidak tertangkap WebKit."
        }
    case "browser_har_stop":
        if mode == .remote {
            result = try await store.remoteHARStop()
        } else {
            let count = store.stopHAR()
            result = "Rekam HAR lokal berhenti. "
                + "\(count) entri terekam."
        }
    case "browser_har_export":
        if mode == .remote {
            _ = try? await store.remoteHARFetch()
        }
        let entries = store.filteredHAREntries(
            filter: str("filter"))
        let url = try store.exportHAR(
            name: str("name"), entries: entries)
        result = "HAR tersimpan: "
            + BrowserStore.relativeAIPath(url)
            + " · \(entries.count) entri"
    case "browser_make_python_script",
         "browser_make_php_script":
        if mode == .remote {
            _ = try? await store.remoteHARFetch()
        }
        let entries = store.filteredHAREntries(
            filter: str("filter"))
        let language = effectiveTool
            == "browser_make_php_script" ? "php"
            : (str("language").isEmpty
               ? "python" : str("language").lowercased())
        let saved = try store.saveScript(
            name: str("name"), entries: entries,
            language: language)
        let isPHP = language == "php"
        result = "Script \(isPHP ? "PHP" : "Python") "
            + "tersimpan di menu Script: "
            + "\(saved.scriptName) · grup "
            + "\(isPHP ? "PHP" : "Python") · id "
            + "\(saved.scriptId). File "
            + "\(isPHP ? ".php" : ".py"): \(saved.filePath)"
            + " · \(entries.count) request. Tidak dijalankan. "
            + "PERINGATAN: script memuat header/cookie asli "
            + "rekaman (Authorization/Cookie bila ada) — "
            + "jangan dibagikan."
    default:
        throw RemoteError.message(
            "Tool browser tidak dikenal: \(tool)")
    }
    try store.checkAIStop()
    return browserRedactSecrets(result)
}
