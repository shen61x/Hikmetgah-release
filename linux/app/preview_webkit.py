"""User-selected offline HTML/SVG preview using the distribution's WebKitGTK."""
import json
import sys
import tempfile

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("WebKit2", "4.1")
from gi.repository import Gtk, WebKit2 as W, GLib

LIMIT = 800000
CSP = ("default-src 'none'; script-src 'none'; style-src 'unsafe-inline'; "
       "img-src data:; font-src data:; frame-src 'none'; "
       "connect-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'; "
       "media-src 'none'; worker-src 'none'; manifest-src 'none'")
# The policy is parsed before the generated content. Later meta policies cannot relax it.
def document(source):
    return ('<!doctype html><html><head><meta charset="utf-8">'
            '<meta http-equiv="Content-Security-Policy" content="' + CSP + '"></head><body>'
            + source + '</body></html>')

def main():
    source = sys.stdin.buffer.read(LIMIT + 1)
    if not source or len(source) > LIMIT:
        return 2
    source = source.decode("utf-8", errors="strict")
    if not Gtk.init_check()[0]:
        return 3
    with tempfile.TemporaryDirectory(prefix="hikmetgah-preview-filter-") as cache:
        context = W.WebContext.new_ephemeral()
        # Never turn off the platform's WebKit process sandbox.
        context.set_sandbox_enabled(True)
        manager = W.UserContentManager()
        view = W.WebView(web_context=context, user_content_manager=manager)
        settings = view.get_settings()
        for prop in ("enable-javascript", "enable-javascript-markup",
                     "javascript-can-open-windows-automatically", "javascript-can-access-clipboard",
                     "enable-html5-local-storage", "enable-hyperlink-auditing", "enable-dns-prefetching",
                     "enable-page-cache", "enable-webgl", "enable-media", "enable-media-stream",
                     "enable-mediasource", "enable-encrypted-media", "allow-file-access-from-file-urls",
                     "allow-universal-access-from-file-urls"):
            if settings.find_property(prop):
                settings.set_property(prop, False)
        view.connect("permission-request", lambda _v, req: (req.deny(), True)[1])
        view.connect("context-menu", lambda *_: True)
        view.connect("create", lambda *_: None)
        context.connect("download-started", lambda _ctx, dl: dl.cancel())
        def policy(_view, decision, kind):
            if kind in (W.PolicyDecisionType.NAVIGATION_ACTION, W.PolicyDecisionType.NEW_WINDOW_ACTION):
                action = decision.get_navigation_action()
                url = action.get_request().get_uri()
                if kind != W.PolicyDecisionType.NEW_WINDOW_ACTION and url in ("about:blank", "about:srcdoc"):
                    decision.use()
                else:
                    decision.ignore()
                return True
            return False
        view.connect("decide-policy", policy)
        window = Gtk.Window(title="Hikmetgâh · HTML / SVG")
        window.set_default_size(900, 620)
        window.add(view)
        window.connect("destroy", Gtk.main_quit)
        result = [4]
        store = W.UserContentFilterStore.new(cache)
        # An independent browser content filter rejects every nonlocal resource scheme.
        rules = [{"trigger": {"url-filter": "^[a-zA-Z][a-zA-Z0-9+.-]*:"},
                  "action": {"type": "block"}},
                 {"trigger": {"url-filter": "^about:"},
                  "action": {"type": "ignore-previous-rules"}},
                 {"trigger": {"url-filter": "^data:"},
                  "action": {"type": "ignore-previous-rules"}}]
        def filter_ready(obj, res, *_):
            try:
                manager.add_filter(obj.save_finish(res))
            except Exception:
                Gtk.main_quit()
                return
            result[0] = 0
            window.show_all()
            view.load_html(document(source), None)
        store.save("offline-preview", GLib.Bytes.new(json.dumps(rules).encode()), None, filter_ready, None)
        Gtk.main()
        return result[0]

if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print("Offline preview unavailable:", type(exc).__name__, file=sys.stderr)
        sys.exit(5)
