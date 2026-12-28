import SwiftUI
import WebKit

/// The railway's own website, open on the train to buy. It closes by itself once the
/// website says the ticket is paid, and hands over who travels, where and with which code.
struct BuyTicketSheet: View {
    @Environment(\.dismiss) private var dismiss

    let train: Train
    let from: Stop
    let to: Stop
    /// Empty when the ticket is for another train, or could not be read.
    let onBought: ([EmailContentPassenger]) -> Void

    @State private var browser: TicketBrowser?
    @State private var isClosed = false

    var body: some View {
        NavigationStack {
            ZStack {
                if let browser { WebPageView(webView: browser.webView).ignoresSafeArea(edges: .bottom) }
                // the page is white until there is something on it
                if browser?.isLoaded != true {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(appBackgroundColor)
                }
            }
            .navigationTitle(train.provider == "italo" ? "Italo" : "Trenitalia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if browser?.popup == nil {
                        Button { close() } label: { Image(systemName: "xmark") }
                    } else {
                        Button { browser?.closePopup() } label: { Image(systemName: "chevron.left") }
                    }
                }
            }
        }
        // a swipe on the page must not throw away a payment
        .interactiveDismissDisabled()
        .task {
            let browser = TicketBrowser(number: train.number, departure: from.dep_time_id)
            self.browser = browser
            let url = await TicketPurchase.url(provider: train.provider, from: from.name, to: to.name, departure: from.dep_time_id)
            browser.webView.load(URLRequest(url: url))
        }
        .onChange(of: browser?.isDone) { if browser?.isDone == true { close() } }
    }

    /// Also by hand while the codes are still being fetched: the ticket is paid all the same.
    private func close() {
        guard !isClosed else { return }
        isClosed = true
        if let passengers = browser?.bought { onBought(passengers) }
        dismiss()
    }
}

private struct WebPageView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ webView: WKWebView, context: Context) {}
}

/// The web view, listening for the page that says the ticket is paid.
@Observable
final class TicketBrowser: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    private(set) var isLoaded = false
    /// A window the page opened, such as the bank's: it lies over the page.
    private(set) var popup: WKWebView?
    /// The travellers of this train, once the ticket is paid.
    private(set) var bought: [EmailContentPassenger]?
    /// Their codes are there too, or are not coming.
    private(set) var isDone = false

    @ObservationIgnored let webView: WKWebView
    private let number: String
    private let departure: Date

    init(number: String, departure: Date) {
        self.number = number
        self.departure = departure
        // the usual store of the app, so a login on the website is kept
        let configuration = WKWebViewConfiguration()
        // without a browser's name the websites show their page for old ones
        configuration.applicationNameForUserAgent = "Version/26.0 Mobile/15E148 Safari/604.1"
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.watchScript, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        configuration.userContentController.add(WeakHandler(self), name: "purchase")
    }

    // MARK: - The paid ticket

    /// Trenitalia's last page asks for the purchase, and only its answer says it went
    /// well; Italo's keeps it in the session. The headers are for asking for the codes.
    private static let watchScript = """
    (() => {
      const send = text => window.webkit.messageHandlers.purchase.postMessage(text);

      if (/(^|\\.)lefrecce\\.it$/.test(location.hostname)) {
        const fetch = window.fetch;
        window.fetch = async function (input, init) {
          const response = await fetch.apply(this, arguments);
          try {
            const url = typeof input === 'string' ? input : (input.url || String(input));
            if (response.ok && /\\/payment\\/[^/]+\\/thankyou(\\?|$)/.test(url)) {
              window.railHeaders = Object.fromEntries(new Headers((init && init.headers) || input.headers || {}));
              response.clone().text().then(send);
            }
          } catch {}
          return response;
        };
      }

      if (/(^|\\.)italotreno\\.com$/.test(location.hostname)) {
        const timer = setInterval(() => {
          const purchase = sessionStorage.getItem('commitResponse');
          if (!purchase || !/\\/booking\\/conferma\\/?$/.test(location.pathname)) return;
          clearInterval(timer);
          send(purchase);
        }, 500);
      }
    })();
    """

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard bought == nil, message.frameInfo.isMainFrame,
              let text = message.body as? String,
              let purchase = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return }
        let host = message.frameInfo.securityOrigin.host

        Task {
            if host.hasSuffix("lefrecce.it") {
                await readTrenitalia(purchase)
            } else if host.hasSuffix("italotreno.com") {
                await readItalo(purchase)
            }
        }
    }

    private func readTrenitalia(_ purchase: [String: Any]) async {
        guard TicketPurchase.isTrenitaliaPaid(purchase) else { return }
        let travellers = TicketPurchase.trenitaliaTravellers(in: purchase, number: number, departure: departure)
        var passengers = travellers.map(\.passenger)
        bought = passengers

        for id in TicketPurchase.trenitaliaJourneyIDs(in: purchase) where passengers.contains(where: \.qrcode.isEmpty) {
            let answer = await call(Self.trenitaliaCodeScript, ["id": id]) as? [String: Any] ?? [:]
            let codes = answer["codes"] as? [String: String] ?? [:]
            let pdf = (answer["pdf"] as? String).flatMap { Data(base64Encoded: $0) }
            for index in passengers.indices where passengers[index].qrcode.isEmpty {
                let passenger = passengers[index]
                passengers[index].qrcode = codes[travellers[index].id].flatMap { Data(base64Encoded: $0) }
                    ?? pdf.flatMap { TicketPurchase.code(for: passenger, isOnlyOne: passengers.count == 1, number: number, inPDF: $0) }
                    ?? Data()
            }
            bought = passengers
        }
        isDone = true
    }

    private func readItalo(_ purchase: [String: Any]) async {
        let found = TicketPurchase.italoTravellers(in: purchase, number: number, departure: departure)
        var passengers = found.map(\.traveller.passenger)
        bought = passengers

        let locator = (purchase["ticket"] as? [String: Any])?["recordLocator"] as? String ?? ""
        for index in passengers.indices {
            // one pass at a time, so each traveller gets their own code
            let answer = await call(Self.italoPassScript, ["pnr": locator, "details": found[index].pass])
            guard let link = answer as? String, let url = URL(string: link), url.scheme == "https",
                  let (pass, _) = try? await URLSession.shared.data(from: url),
                  let code = WalletPassCode.image(from: pass) else { continue }
            passengers[index].qrcode = code
            bought = passengers
        }
        isDone = true
    }

    /// The codes by traveller, or the ticket's PDF where the website gives none. A ticket
    /// just paid can take a moment to be there.
    private static let trenitaliaCodeScript = """
    const headers = {...window.railHeaders};
    const get = async path => {
      headers['x-csrf-token'] = localStorage.getItem('xsrf') || '';
      const response = await fetch('/Channels.Website.BFF.WEB/website/' + path + '?resourceId=' + encodeURIComponent(id),
                                   {headers, credentials: 'include', signal: AbortSignal.timeout(6000)});
      if (!response.ok) throw response.status;
      return response;
    };
    for (let attempt = 0; attempt < 4; attempt++) {
      if (attempt) await new Promise(done => setTimeout(done, 1500));
      try {
        const codes = {};
        for (const code of await (await get('barcode/solution/aztec')).json()) if (code.aztec) codes[code.resourceId] = code.aztec;
        if (Object.keys(codes).length) return {codes};
      } catch {}
      try {
        const bytes = new Uint8Array(await (await get('post/purchase/pdf')).arrayBuffer());
        if (bytes[0] === 0x25 && bytes[1] === 0x50) {
          let text = '';
          for (let i = 0; i < bytes.length; i += 8192) text += String.fromCharCode(...bytes.subarray(i, i + 8192));
          return {pdf: btoa(text)};
        }
      } catch {}
    }
    return {};
    """

    /// The address of the Wallet pass, the only place where Italo's website has the code.
    private static let italoPassScript = """
    const token = (document.cookie.match(/(?:^|; )BIGSessionToken=([^;]*)/) || [])[1] || '';
    for (let attempt = 0; attempt < 3; attempt++) {
      if (attempt) await new Promise(done => setTimeout(done, 1500));
      try {
        const response = await fetch('https://api-biglietti.italotreno.com/api/v1/tickets/apple-pnr-pass', {
          method: 'POST',
          headers: {'Content-Type': 'application/json', Authorization: 'Bearer ' + decodeURIComponent(token).replaceAll('"', '')},
          body: JSON.stringify({pnr, pnrPassRequestDetails: [details]}),
          signal: AbortSignal.timeout(6000)
        });
        const answer = await response.json();
        const uri = answer.uri || (answer.data && answer.data.uri);
        if (uri) return uri;
      } catch {}
    }
    return null;
    """

    private func call(_ script: String, _ arguments: [String: Any]) async -> Any? {
        try? await webView.callAsyncJavaScript(script, arguments: arguments, contentWorld: .page)
    }

    // MARK: - Navigation

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { isLoaded = true }
    // the page of an error is better than waiting forever
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { isLoaded = true }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { isLoaded = true }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        // a bank's own app, a phone number, an email
        guard let url = action.request.url, let scheme = url.scheme?.lowercased(),
              !["http", "https", "about", "blob", "data"].contains(scheme) else { return .allow }
        await UIApplication.shared.open(url)
        return .cancel
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        closePopup()
        let popup = WKWebView(frame: self.webView.bounds, configuration: configuration)
        popup.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        popup.navigationDelegate = self
        popup.uiDelegate = self
        self.webView.addSubview(popup)
        self.popup = popup
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView === popup { closePopup() }
    }

    func closePopup() {
        popup?.removeFromSuperview()
        popup = nil
    }
}

/// The page's scripts hold on to who listens to them; this keeps the browser out of it.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    private weak var target: TicketBrowser?

    init(_ target: TicketBrowser) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
