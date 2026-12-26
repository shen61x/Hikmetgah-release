import SwiftUI
import AppKit
import WebKit

enum HikTheme {
    static let ink = Color(red:0.047,green:0.071,blue:0.115)
    static let rail = Color(red:0.075,green:0.108,blue:0.167)
    static let panel = Color(red:0.105,green:0.150,blue:0.224)
    static let soft = Color(red:0.145,green:0.198,blue:0.285)
    static let text = Color(red:0.952,green:0.955,blue:0.981)
    static let muted = Color(red:0.672,green:0.690,blue:0.755)
    static let edge = Color.white.opacity(0.10)
    static let mint = Color(red:0.15,green:0.87,blue:0.98)
    static let cyan = mint
    static func accent(_: ChatArea) -> Color { mint }
    static func symbol(_ area: ChatArea) -> String { area == .coding ? "chevron.left.forwardslash.chevron.right" : "bubble.left.and.bubble.right" }
}
struct ConsolePill: View {
    let title: String
    let icon: String
    let color: Color
    var body: some View {
        Label(title,systemImage:icon)
            .font(.system(size:11,weight:.medium))
            .foregroundStyle(color)
            .padding(.horizontal,9).padding(.vertical,6)
            .background(color.opacity(0.09),in:Capsule())
            .fixedSize()
    }
}
struct ConsoleButtonStyle: ButtonStyle {
    let accent: Color
    var solid = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size:12,weight:.semibold))
            .foregroundStyle(solid ? HikTheme.ink : accent)
            .padding(.horizontal,12).padding(.vertical,8)
             .background {
                RoundedRectangle(cornerRadius:12)
                    .fill(solid ? LinearGradient(colors:[accent,accent.opacity(0.78)],startPoint:.topLeading,endPoint:.bottomTrailing) : LinearGradient(colors:[HikTheme.soft,HikTheme.panel],startPoint:.topLeading,endPoint:.bottomTrailing))
                    .shadow(color:.black.opacity(0.48),radius:4,x:2,y:3)
                    .shadow(color:HikTheme.soft.opacity(0.7),radius:2,x:-2,y:-2)
            }
            .overlay { RoundedRectangle(cornerRadius:11).strokeBorder(solid ? .clear : HikTheme.edge).allowsHitTesting(false) }
            .opacity(!isEnabled ? 0.42 : (configuration.isPressed ? 0.78 : 1))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(reduceMotion ? nil : .spring(response:0.22,dampingFraction:0.78),value:configuration.isPressed)
    }
}
struct WorkspaceWelcome<Composer:View>: View {
    private struct Shortcut {
        let title: String
        let symbol: String
        let detail: String
        let prompt: String?
    }
    let area: ChatArea
    let openModels: () -> Void
    let seed: (String) -> Void
    let composer: Composer
    private var tint: Color { HikTheme.accent(area) }
    private var isCoding: Bool { area == .coding }
    private var shortcuts: [Shortcut] {
        if isCoding {
            return [
                Shortcut(title:T("Code erklären"),symbol:"text.magnifyingglass",detail:"",prompt:T("Erkläre mir diesen Code Schritt für Schritt:\n\n")),
                Shortcut(title:T("Fehler verstehen"),symbol:"terminal",detail:"",prompt:T("Erkläre mir diese Fehlermeldung und schlage den nächsten Schritt vor:\n\n")),
                Shortcut(title:T("Tests entwerfen"),symbol:"checkmark.seal",detail:"",prompt:T("Schlage sinnvolle Tests für diesen Code vor:\n\n"))
            ]
        }
        return [
            Shortcut(title:T("Etwas erklären"),symbol:"lightbulb",detail:"",prompt:T("Erkläre mir dieses Thema einfach und mit einem Beispiel:\n\n")),
            Shortcut(title:T("Text übersetzen"),symbol:"character.bubble",detail:"",prompt:T("Hilf mir, diesen Text zu übersetzen:\n\n")),
            Shortcut(title:T("Ideen sortieren"),symbol:"list.bullet.indent",detail:"",prompt:T("Hilf mir, aus diesen Notizen einen klaren Plan zu machen:\n\n"))
        ]
    }
    private var cards: [Shortcut] {
        isCoding ? [
            .init(title:T("Skript entwerfen"),symbol:"curlybraces",detail:T("Schreibe ein Skript für deine Aufgabe."),prompt:T("Hilf mir, ein kleines Skript für diese Aufgabe zu schreiben:\n\n")),
            .init(title:T("Fehler analysieren"),symbol:"ladybug",detail:T("Verstehe Fehlermeldungen und mögliche Ursachen."),prompt:T("Erkläre mir diese Fehlermeldung und schlage den nächsten Schritt vor:\n\n")),
            .init(title:T("Coding-Modelle"),symbol:"square.stack.3d.up",detail:T("Durchsuche lokale KI-Modelle mit Coding-Fokus."),prompt:nil)
        ] : [
            .init(title:T("Text zusammenfassen"),symbol:"text.alignleft",detail:T("Bring Dokumente und Notizen auf den Punkt."),prompt:T("Fasse diesen Text in wenigen Sätzen zusammen:\n\n")),
            .init(title:T("Ideen entwickeln"),symbol:"sparkles",detail:T("Mach aus ersten Ideen einen konkreten Plan."),prompt:T("Hilf mir, aus diesen Notizen einen klaren Plan zu machen:\n\n")),
            .init(title:T("Modelle entdecken"),symbol:"square.stack.3d.up",detail:T("Finde ein lokales Modell, das zu deinem Mac passt."),prompt:nil)
        ]
    }
    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing:0) {
                    Spacer(minLength:22)
                    hero
                    Spacer(minLength:24)
                    VStack(alignment:.leading,spacing:9) {
                        ScrollView(.horizontal) {
                            HStack(spacing:7) {
                                ForEach(shortcuts, id:\.title) { item in
                                    Button { activate(item) } label: {
                                        HStack(spacing:7) {
                                            Text(item.title)
                                            Image(systemName:item.symbol).foregroundStyle(tint)
                                        }.font(.system(size:11,weight:.medium))
                                         .padding(.horizontal,11).padding(.vertical,7)
                                         .background(HikTheme.ink.opacity(0.43),in:Capsule())
                                         .overlay { Capsule().strokeBorder(HikTheme.edge).allowsHitTesting(false) }
                                    }.buttonStyle(.plain)
                                    .help(T("Text als Entwurf einsetzen, nicht senden"))
                                }
                            }.padding(.vertical,1)
                        }.scrollIndicators(.hidden)
                        composer
                        LazyVGrid(columns:Array(repeating:GridItem(.flexible(minimum:120),spacing:8,alignment:.top),
                                                      count:geo.size.width >= 480 ? 3 : 1),spacing:8) {
                            cardItems
                        }
                    }.frame(maxWidth:720)
                }.padding(.horizontal,27).padding(.bottom,19)
                    .frame(maxWidth:.infinity)
                    .frame(minHeight:geo.size.height)
            }.scrollIndicators(.hidden)
        }
    }
    private var hero: some View {
        VStack(spacing:15) {
            WorkspaceOrb(tint:tint,symbol:isCoding ? "chevron.left.forwardslash.chevron.right" : "sparkles",
                         phaseOffset:isCoding ? 0.30 : 0)
            Text(isCoding ? T("Bereit zum Coden?") : T("Bereit für etwas Neues?"))
                .font(.system(size:32,weight:.medium)).tracking(-1.0)
                .foregroundStyle(HikTheme.text).multilineTextAlignment(.center)
                .fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity)
    }
    @ViewBuilder private var cardItems: some View {
        ForEach(cards,id:\.title) { item in
            Button { activate(item) } label: {
                VStack(alignment:.leading,spacing:7) {
                    HStack {
                        Image(systemName:item.symbol).font(.system(size:12,weight:.medium)).foregroundStyle(tint)
                            .frame(width:25,height:25).background(tint.opacity(0.12),in:Circle())
                        Spacer(minLength:6)
                        Image(systemName:"arrow.up.right").font(.system(size:9,weight:.semibold)).foregroundStyle(HikTheme.muted)
                    }
                    Text(item.title).font(.system(size:12,weight:.semibold)).foregroundStyle(HikTheme.text).lineLimit(1)
                    Text(item.detail).font(.system(size:11)).foregroundStyle(HikTheme.muted).lineLimit(2,reservesSpace:true)
                }.padding(11).frame(minWidth:125,maxWidth:.infinity,alignment:.leading)
                 .restrainedGlass(tint,radius:16)
                 .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
    private func activate(_ item: Shortcut) {
        if let prompt = item.prompt { seed(prompt) }
        else { openModels() }
    }
}

private struct WorkspaceOrb: View {
    let tint: Color
    let symbol: String
    let phaseOffset: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        TimelineView(.animation(minimumInterval:1.0/24,paused:reduceMotion || scenePhase != .active)) { timeline in
            let phase = reduceMotion ? 0.04 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:8.6)/8.6 + phaseOffset
            visual(phase)
        }
        .frame(width:80,height:73)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
    private func visual(_ phase: Double) -> some View {
        let angle = phase * 2 * Double.pi
        let lift = CGFloat(sin(angle))
        let drift = CGFloat(cos(angle))
        return ZStack {
            Circle().fill(RadialGradient(colors:[tint.opacity(0.66),tint.opacity(0.22),HikTheme.ink],
                                         center:.init(x:0.36+0.12*drift,y:0.34+0.12*lift),startRadius:0,endRadius:62))
            Circle().fill(AngularGradient(colors:[.clear,tint.opacity(0.30),.clear,.white.opacity(0.14),.clear],
                                           center:.center,angle:.degrees(phase*360)))
                .blendMode(.screen).padding(2)
            Circle().strokeBorder(AngularGradient(colors:[.white.opacity(0.64),.white.opacity(0.10),
                                                           tint.opacity(0.59),.white.opacity(0.08),.white.opacity(0.64)],
                                                   center:.center,angle:.degrees(phase*360)),lineWidth:1)
            Image(systemName:symbol).font(.system(size:21,weight:.medium))
                .foregroundStyle(.white.opacity(0.95)).shadow(color:tint.opacity(0.45),radius:3)
        }.frame(width:64,height:64)
          .shadow(color:tint.opacity(0.24+0.06*Double(lift)),radius:19,y:5)
          .offset(y:reduceMotion ? 0 : lift*3.6)
          .scaleEffect(reduceMotion ? 1 : 1+0.025*drift)
    }
}

// One shared frosted surface, with desktop blur behind the full window.
private struct WindowVibrancy: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.appearance = NSAppearance(named:.darkAqua)
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = false
        return view
    }
    func updateNSView(_ view: NSVisualEffectView,context: Context) {}
}
struct GlassWindowAppearance: NSViewRepresentable {
    let opaque: Bool
    final class BridgeView: NSView {
        var wantsOpaqueWindow = false
        private var titlebarMonitor: Any?
        private var unzoomedFrame: NSRect?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let titlebarMonitor { NSEvent.removeMonitor(titlebarMonitor); self.titlebarMonitor = nil }
            applyAppearance()
            guard window != nil else { return }
            // Scope the monitor to double-clicks in this window's empty titlebar only.
            titlebarMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      event.clickCount == 2, !window.styleMask.contains(.fullScreen),
                      window.styleMask.contains(.resizable) else { return event }
                let point = event.locationInWindow
                let top = window.frame.height
                let lower = min(window.contentLayoutRect.maxY, top - 28)
                // Traffic-light and sidebar controls occupy the left 150 points.
                guard point.x >= 160, point.y >= lower, point.y <= top else { return event }
                self.toggleWindowSize(window)
                return nil
            }
        }
        deinit {
            if let titlebarMonitor { NSEvent.removeMonitor(titlebarMonitor) }
        }
        private func toggleWindowSize(_ window: NSWindow) {
            guard let bounds = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
            let frame = window.frame
            let fillsScreen = abs(frame.minX - bounds.minX) < 3 && abs(frame.minY - bounds.minY) < 3
                && abs(frame.width - bounds.width) < 3 && abs(frame.height - bounds.height) < 3
            if fillsScreen {
                let width = min(1000, bounds.width)
                let height = min(700, bounds.height)
                let fallback = NSRect(x:bounds.midX-width/2,y:bounds.midY-height/2,width:width,height:height)
                let restore = unzoomedFrame ?? fallback
                unzoomedFrame = nil
                window.setFrame(restore, display:true, animate:true)
            } else {
                unzoomedFrame = frame
                window.setFrame(bounds, display:true, animate:true)
            }
        }
        func applyAppearance() {
            guard let window else { return }
            window.isOpaque = wantsOpaqueWindow
            window.backgroundColor = NSColor(red:0.047,green:0.071,blue:0.115,alpha:1)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.titlebarSeparatorStyle = .none
        }
    }
    func makeNSView(context: Context) -> BridgeView {
        let view = BridgeView()
        view.wantsOpaqueWindow = opaque
        return view
    }
    func updateNSView(_ view: BridgeView,context: Context) {
        view.wantsOpaqueWindow = opaque
        view.applyAppearance()
    }
}
struct NeuralBackdrop: View {
    let tint: Color
    let reading: Bool
    var desktopGlass = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private static let artwork: NSImage? = Bundle.main.url(forResource:"QuietSignals",withExtension:"jpg").flatMap { NSImage(contentsOf:$0) }
    var body: some View {
        GeometryReader { geo in
            ZStack {
                if reduceTransparency {
                    HikTheme.ink
                } else {
                    HikTheme.ink
                    RadialGradient(colors:[tint.opacity(reading ? 0.035 : 0.075),tint.opacity(0.05),.clear],
                                   center:.init(x:0.14,y:0.89),startRadius:0,endRadius:geo.size.width*0.43)
                    RadialGradient(colors:[tint.opacity(0.065),.clear],
                                   center:.init(x:0.67,y:0.05),startRadius:4,endRadius:geo.size.width*0.48)
                    LinearGradient(colors:[.white.opacity(0.065),.clear,HikTheme.ink.opacity(0.12)],
                                   startPoint:.topLeading,endPoint:.bottomTrailing)
                }
            }.clipped()
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct WorkspaceGlass: ViewModifier {
    let radius: CGFloat
    let clearSurface: Bool
    let underlayOpacity: Double?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var shape: RoundedRectangle { .init(cornerRadius:radius,style:.continuous) }
    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(HikTheme.panel,in:shape)
                .overlay { shape.strokeBorder(HikTheme.edge).allowsHitTesting(false) }
        } else {
            content.background {
                shape.fill(LinearGradient(colors:clearSurface ? [HikTheme.ink,HikTheme.rail] : [HikTheme.soft,HikTheme.panel],
                                          startPoint:.topLeading,endPoint:.bottomTrailing))
                    .shadow(color:.black.opacity(0.55),radius:clearSurface ? 3 : 7,x:3,y:4)
                    .shadow(color:HikTheme.soft.opacity(0.66),radius:3,x:-2,y:-2)
            }
            .overlay { shape.strokeBorder(HikTheme.edge).allowsHitTesting(false) }
        }
    }
}
extension View {
    func restrainedGlass(_ tint: Color,radius: CGFloat = 14,clearSurface: Bool = false,underlayOpacity: Double? = nil) -> some View {
        modifier(WorkspaceGlass(radius:radius,clearSurface:clearSurface,underlayOpacity:underlayOpacity))
    }
    @ViewBuilder func systemGlassButton(_ tint: Color,prominent: Bool = false) -> some View {
        self.buttonStyle(ConsoleButtonStyle(accent:tint,solid:prominent))
    }
}

struct MetricsStrip: View {
    let metrics: InferenceMetrics
    let tint: Color
    var body: some View {
        VStack(alignment:.leading,spacing:3) {
        HStack(spacing:8) {
            Text(T("Ausgabe")).fontWeight(.semibold)
            if let rate = metrics.tokensPerSecond {
                Text(rate.formatted(.number.precision(.fractionLength(1))) + " " + T("Token/s"))
            }
            if let tokens = metrics.outputTokens { Text(T("Gesamt: %@",tokens.formatted())) }
            if let ms = metrics.generationMilliseconds {
                Text(T("%@ s",(ms / 1000).formatted(.number.precision(.fractionLength(1)))))
            }
            if let first = metrics.firstVisibleMilliseconds {
                Text(T("Erster Text: %@ s",(first / 1000).formatted(.number.precision(.fractionLength(1)))))
            }
        }
        HStack(spacing:8) {
            if let p = metrics.promptTokens {
                if let capacity = metrics.contextCapacity {
                    let used = min(capacity,p + (metrics.outputTokens ?? 0))
                    Text(T("Kontext: %@ / %@",used.formatted(),capacity.formatted()))
                } else { Text(T("Eingabe: %@",p.formatted())) }
            }
            if let r = metrics.reasoningTokens, let a = metrics.answerTokens {
                Text(T("Denken: %@",r.formatted()))
                Text(T("Antwort: %@",a.formatted()))
            } else if let estimate = metrics.estimatedAnswerTokens {
                Text(T("Antwort ≈ %@",estimate.formatted()))
                if let remainder = metrics.estimatedRemainder {
                    Text(T(metrics.sawReasoning == true ? "Denken/Steuerung ≈ %@" : "Übrige Tokens ≈ %@",remainder.formatted()))
                }
            }
        }
        }
        .font(.system(size:10,weight:.medium,design:.monospaced))
        .foregroundStyle(tint.opacity(0.86))
        .help(T("Ausgabe-Messwerte des llama.cpp-Servers; die Rate ist der Durchschnitt der Erzeugung. ≈ bezeichnet nachträglich tokenisierte Schätzwerte."))
        .accessibilityElement(children:.combine)
    }
}


// Read-only message layout; code is never executed by the chat view.
func copyReplyText(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text,forType:.string)
}
struct ReplyBody: View {
    let text: String
    @StateObject private var controller = PreviewController()
    private final class PreviewController: ObservableObject { @Published var preview: PreviewContent? }
    private struct PreviewContent: Identifiable {
        let id = UUID()
        let source: String
    }
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            ForEach(Array(ReplyBlock.parse(text).enumerated()),id:\.offset) { _,block in
                switch block {
                case .prose(let value):
                    ForEach(Array(value.components(separatedBy:"\n").enumerated()),id:\.offset) { _,line in
                        prose(line)
                    }
                case .code(let language,let code):
                    VStack(alignment:.leading,spacing:8) {
                        HStack(spacing:10) {
                            Text(language.isEmpty ? "CODE" : language.uppercased())
                                .font(.caption2.weight(.semibold)).foregroundStyle(HikTheme.muted)
                            Spacer()
                            if ["html","svg","xml"].contains(language) &&
                               (code.localizedCaseInsensitiveContains("<html") || code.localizedCaseInsensitiveContains("<svg") || code.localizedCaseInsensitiveContains("<!doctype html")) {
                                Button { controller.preview = PreviewContent(source:code) } label: {
                                    Label(T("Vorschau"),systemImage:"eye")
                                }.buttonStyle(.borderless)
                            }
                            Button { copyReplyText(code) } label: {
                                Label(T("Code kopieren"),systemImage:"doc.on.doc")
                            }.buttonStyle(.borderless)
                        }
                        ScrollView(.horizontal) {
                            Text(CodeColors.highlight(code)).font(.system(size:12.5,design:.monospaced))
                                .textSelection(.enabled).fixedSize(horizontal:true,vertical:false)
                                .frame(maxWidth:.infinity,alignment:.leading)
                        }.scrollIndicators(.automatic)
                    }.padding(12)
                        .background(HikTheme.panel,in:RoundedRectangle(cornerRadius:12))
                        .overlay { RoundedRectangle(cornerRadius:12).strokeBorder(HikTheme.edge).allowsHitTesting(false) }
                }
            }
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .sheet(item:$controller.preview) { item in
            VStack(spacing:0) {
                HStack {
                    Label(T("Offline-Vorschau · JavaScript und Netzwerk deaktiviert"),systemImage:"lock.shield")
                        .font(.caption).foregroundStyle(HikTheme.cyan)
                    Spacer()
                    Button(T("Schließen")) { controller.preview = nil }.keyboardShortcut(.cancelAction)
                }.padding(12)
                OfflineHTMLPreview(source:item.source)
            }.frame(minWidth:600,minHeight:420)
                .background(HikTheme.ink)
        }
    }
    @ViewBuilder private func prose(_ line:String) -> some View {
        let heading = line.prefix(while:{ $0 == "#" }).count
        let isHeading = (1...6).contains(heading) && line.dropFirst(heading).hasPrefix(" ")
        let raw = isHeading ? String(line.dropFirst(heading+1)) : (line.hasPrefix("- ") ? "• " + line.dropFirst(2) : line)
        let rendered = (try? AttributedString(markdown:raw,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))) ?? AttributedString(raw)
        if line.isEmpty {
            Color.clear.frame(height:3).accessibilityHidden(true)
        } else {
            Text(rendered).textSelection(.enabled).foregroundStyle(HikTheme.text)
                .font(.system(size:isHeading ? (heading == 1 ? 22 : 17) : 15,weight:isHeading ? .semibold : .regular))
                .lineSpacing(4).fixedSize(horizontal:false,vertical:true)
        }
    }
}
private enum CodeColors {
    static let regex = try? NSRegularExpression(pattern:#"//[^\n]*|/\*[\s\S]*?\*/|<!--[\s\S]*?-->|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\b(?:let|var|func|struct|class|enum|import|return|if|else|for|while|def|from|const|function|async|await|try|catch|public|private|static|true|false|null|nil|self|print|echo)\b|\b[0-9]+(?:\.[0-9]+)?\b"#)
    static func highlight(_ code:String) -> AttributedString {
        guard code.utf8.count <= 100_000,let regex else { return AttributedString(code) }
        let matches = regex.matches(in:code,range:NSRange(code.startIndex...,in:code))
        var result = AttributedString()
        var before = code.startIndex
        for match in matches {
            guard let range = Range(match.range,in:code) else { continue }
            result += AttributedString(String(code[before..<range.lowerBound]))
            let token = String(code[range])
            var span = AttributedString(token)
            if token.hasPrefix("//") || token.hasPrefix("/*") || token.hasPrefix("<!--") { span.foregroundColor = HikTheme.muted }
            else if token.hasPrefix("\"") || token.hasPrefix("'") { span.foregroundColor = Color(red:0.66,green:0.88,blue:0.55) }
            else if token.first?.isNumber == true { span.foregroundColor = Color(red:1,green:0.72,blue:0.4) }
            else { span.foregroundColor = HikTheme.cyan }
            result += span
            before = range.upperBound
        }
        result += AttributedString(String(code[before...]))
        return result
    }
}
private struct OfflineHTMLPreview:NSViewRepresentable {
    let source:String
    final class Guard: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void) {
            let allowed = navigationAction.navigationType == .other && navigationAction.request.url?.absoluteString == "about:blank"
            decisionHandler(allowed ? .allow : .cancel)
        }
    }
    func makeCoordinator() -> Guard { Guard() }
    func makeNSView(context:Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let view = WKWebView(frame:.zero,configuration:config)
        view.navigationDelegate = context.coordinator
        // Do not load untrusted markup until the network/file blocking rule is installed.
        let rules = #"[{"trigger":{"url-filter":"^https?:"},"action":{"type":"block"}},{"trigger":{"url-filter":"^file:"},"action":{"type":"block"}},{"trigger":{"url-filter":"^ftp:"},"action":{"type":"block"}},{"trigger":{"url-filter":"^wss?:"},"action":{"type":"block"}}]"#
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier:"hikmetgah-offline-preview-v1",encodedContentRuleList:rules) { [weak view] rule,_ in
            DispatchQueue.main.async {
                guard let view else { return }
                guard let rule else {
                    view.loadHTMLString("<p>Offline preview unavailable</p>",baseURL:nil)
                    return
                }
                config.userContentController.add(rule)
                let csp = "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'none'; style-src 'unsafe-inline'; img-src data:; connect-src 'none'; frame-src 'none'; object-src 'none'; form-action 'none'; base-uri 'none'\">"
                let limited = String(source.prefix(500_000))
                view.loadHTMLString(csp + limited,baseURL:nil)
            }
        }
        return view
    }
    func updateNSView(_ view:WKWebView,context:Context) {}
}
private struct HardwareSample:Sendable {
    let memory:Double?
    let total:Double
    let gpu:Int?
    let thermal:String
    static func read() -> Self {
        func readCommand(_ path:String,_ args:[String]) -> String? {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath:path); process.arguments = args
            process.standardOutput = pipe; process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return String(data:data,encoding:.utf8)
        }
        func number(_ text:String,_ pattern:String) -> Double? {
            guard let regex = try? NSRegularExpression(pattern:pattern),
                  let match = regex.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),
                  let range = Range(match.range(at:1),in:text) else { return nil }
            return Double(text[range])
        }
        let total = Double(ProcessInfo.processInfo.physicalMemory)/1073741824
        var memory:Double?
        if let vm = readCommand("/usr/bin/vm_stat",[]),
           let page = number(vm,"page size of ([0-9]+)"),
           let active = number(vm,"Pages active:\\s+([0-9]+)"),
           let wired = number(vm,"Pages wired down:\\s+([0-9]+)"),
           let compressed = number(vm,"Pages occupied by compressor:\\s+([0-9]+)") {
            memory = min(total,(active+wired+compressed)*page/1073741824)
        }
        var gpu:Int?
        if let io = readCommand("/usr/sbin/ioreg",["-r","-d","1","-c","IOAccelerator"]),
           let n = number(io,"\"Device Utilization %\"=([0-9]+)"), (0...100).contains(n) { gpu = Int(n) }
        let thermal:String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = "Normal"
        case .fair: thermal = "Erhöht"
        case .serious: thermal = "Hoch (Drosselung möglich)"
        case .critical: thermal = "Kritisch"
        @unknown default: thermal = "Nicht verfügbar"
        }
        return Self(memory:memory,total:total,gpu:gpu,thermal:thermal)
    }
}
struct HardwareMonitor: View {
    @ObservedObject var model:ChatModel
    private final class MonitorState: ObservableObject { @Published var sample: HardwareSample? }
    @StateObject private var state = MonitorState()
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Label(T("Hardware-Monitor"),systemImage:"gauge.with.dots.needle.67percent").font(.headline)
            if let sample = state.sample {
                Text(T("Arbeitsspeicher (ca.)")).font(.caption).foregroundStyle(HikTheme.muted)
                if let memory = sample.memory {
                    ProgressView(value:memory,total:sample.total).tint(HikTheme.cyan)
                    Text("\(memory.formatted(.number.precision(.fractionLength(1)))) / \(sample.total.formatted(.number.precision(.fractionLength(1)))) GiB").font(.caption.monospacedDigit())
                } else { Text(T("Nicht verfügbar")) }
                Text(T("GPU-Auslastung")).font(.caption).foregroundStyle(HikTheme.muted)
                if let gpu = sample.gpu {
                    ProgressView(value:Double(gpu),total:100).tint(HikTheme.cyan)
                    Text("\(gpu) %").font(.caption.monospacedDigit())
                } else { Text(T("Nicht verfügbar")) }
                Divider()
                LabeledContent(T("Thermischer Zustand"),value:T(sample.thermal))
                Text(T("Temperatur in °C nicht zuverlässig verfügbar")).font(.caption2).foregroundStyle(HikTheme.muted)
            } else { ProgressView().controlSize(.small) }
            Divider()
            Label("RAM-Automatik",systemImage:"memorychip").font(.headline)
            Picker("Leerlauf",selection:$model.idleMinutes) {
                Text(T("Aus")).tag(0)
                ForEach([5,15,30,60],id:\.self) { m in Text(String(m)+" min").tag(m) }
            }
            Toggle("Bei kritischem Speicherdruck nach 30 s Leerlauf entladen",isOn:$model.pressureEnabled)
            Text("Nur eigene Sprachmodelle. Bei der nächsten Anfrage wird das Modell neu geladen.").font(.caption).foregroundStyle(.secondary)
            if model.criticalPressure { Text("Speicherdruck kritisch").foregroundStyle(.orange) }
            if !model.lastRelease.isEmpty { Text(model.lastRelease).font(.caption).foregroundStyle(HikTheme.mint) }
        }.padding(16).frame(width:305)
            .task {
                while !Task.isCancelled {
                    let result = await Task.detached(priority:.utility) { HardwareSample.read() }.value
                    if Task.isCancelled { break }
                    state.sample = result
                    try? await Task.sleep(for:.seconds(3))
                }
            }
    }
}
