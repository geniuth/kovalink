package io.kova.kovalink

import android.os.Handler
import android.os.Looper
import android.view.View
import android.webkit.WebView
import androidx.webkit.ProfileStore
import androidx.webkit.WebStorageCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi
import java.lang.ref.WeakReference

/// kovalink_webtab_fix4 (최소안 12:12 · DESIGN_FIX4 · 비서실장님 12:20): each
/// comma's kovaweb (settings > kovapilot) in its own WebView profile, so a
/// late answer of one comma's page can only land in that comma's profile.
/// Dart side: lib/src/features/settings/kovaweb_tab.dart (KovawebAndroid).
/// No webview_flutter_android patch: the WebView comes from its documented
/// native API WebViewFlutterAndroidExternalApi.getWebView with this engine's
/// plugin binding; androidx.webkit is the same 1.15.0 the plugin builds with
/// (android/app/build.gradle.kts).
///
/// bind: MULTI_PROFILE; no live view of the profile in this process; for a
/// fresh name, the device must not have it yet (it is created right here);
/// WebViewCompat.setProfile, then getProfile(...).name compared - before the
/// view has done anything else (getProfile first would make setProfile
/// throw). The name check proves the binding only, not separate TLS
/// allowances or connections. Anything else is an error or 'unsupported',
/// and Dart opens nothing.
/// clearSsl: WebView.clearSslPreferences on the new view (an aid).
/// retire: stopLoading, then destroy once the view has left the view
/// hierarchy. Best effort, never a proof of isolation or of a drain.
/// status: 'busy' while a view this adapter bound to the profile in this
/// process (any engine) is not destroyed by it - alive or of unknown end.
/// clear: only without such a view and with DELETE_BROWSING_DATA: the
/// profile's cookies (removeAllCookies callback), then its web data
/// (WebStorageCompat.deleteBrowsingData callback).
/// delete: ProfileStore.deleteProfile; 'in_use' when a view lives or this
/// process loaded it (Dart tries again on a later run). Its true is
/// 'accepted', not a finished deletion on the disk.
/// No MULTI_PROFILE now (fix5, 비서실장님 c955f94 검토 (1)): names, clear
/// and delete answer 'unsupported' - never 'absent' or an empty list. Not
/// supported now is no proof that a profile made while it was supported
/// (another WebView version, an earlier run) is not on the disk.
class KovawebProfilePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var binding: FlutterPlugin.FlutterPluginBinding? = null
    private var channel: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        this.binding = binding
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        this.binding = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "bind" -> bind(call, result)
                "clearSsl" -> clearSsl(call, result)
                "retire" -> retire(call, result)
                "status" -> status(call, result)
                "names" -> names(result)
                "clear" -> clear(call, result)
                "delete" -> delete(call, result)
                else -> result.notImplemented()
            }
        } catch (error: RuntimeException) {
            // IllegalStateException (view already used, profile in use),
            // UnsupportedOperationException, IllegalArgumentException
            result.error("failed", error.javaClass.simpleName, null)
        }
    }

    private fun webView(call: MethodCall): WebView? {
        val id = (call.argument<Any>("id") as? Number)?.toLong() ?: return null
        val binding = binding ?: return null
        return WebViewFlutterAndroidExternalApi.getWebView(binding, id)
    }

    private fun profile(call: MethodCall): String? =
        call.argument<String>("profile")?.takeIf { PROFILE.matches(it) }

    private fun bind(call: MethodCall, result: MethodChannel.Result) {
        val name = profile(call)
        val fresh = call.argument<Boolean>("fresh") == true
        if (name == null) {
            result.error("bad_profile", null, null)
        } else if (WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
            val view = webView(call)
            if (view == null) {
                result.error("no_webview", null, null)
            } else if (live(name, except = view) > 0) {
                result.error("busy", null, null)
            } else if (fresh &&
                (bound.containsKey(name) ||
                    ProfileStore.getInstance().allProfileNames.contains(name))
            ) {
                result.error("exists", null, null)
            } else {
                WebViewCompat.setProfile(view, name)
                // counted from here on, even if the check below fails
                bound.getOrPut(name) { mutableListOf() }.add(Bound(WeakReference(view)))
                if (WebViewCompat.getProfile(view).name == name) {
                    result.success("bound")
                } else {
                    result.error("mismatch", null, null)
                }
            }
        } else {
            result.success("unsupported")
        }
    }

    private fun clearSsl(call: MethodCall, result: MethodChannel.Result) {
        val view = webView(call)
        if (view == null) {
            result.error("no_webview", null, null)
        } else {
            view.clearSslPreferences()
            result.success("cleared")
        }
    }

    private fun retire(call: MethodCall, result: MethodChannel.Result) {
        val view = webView(call)
        if (view == null) {
            result.success("gone")
            return
        }
        val records = bound.values.flatten().filter { it.view.get() === view }
        if (stopped.none { it.get() === view }) {
            stopped.add(WeakReference(view))
            view.stopLoading()
        }
        var answered = false
        fun answer(outcome: String) {
            if (!answered) {
                answered = true
                result.success(outcome)
            }
        }
        // destroy() is for a view that has left the view hierarchy; the
        // platform view's dispose takes it out (Flutter
        // PlatformViewsController.dispose), which may come after this call
        fun destroyIfOff(): Boolean {
            if (view.parent != null || view.isAttachedToWindow) return false
            if (destroyed.none { it.get() === view }) {
                destroyed.add(WeakReference(view))
                view.destroy()
            }
            records.forEach { it.destroyed = true }
            return true
        }
        if (destroyIfOff()) {
            answer("destroyed")
            return
        }
        view.addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
            override fun onViewAttachedToWindow(v: View) {}

            override fun onViewDetachedFromWindow(v: View) {
                v.removeOnAttachStateChangeListener(this)
                main.post { if (destroyIfOff()) answer("destroyed") }
            }
        })
        main.postDelayed(
            { answer(if (destroyIfOff()) "destroyed" else "deferred") },
            RETIRE_WAIT_MS,
        )
    }

    private fun status(call: MethodCall, result: MethodChannel.Result) {
        val name = profile(call)
        if (name == null) {
            result.error("bad_profile", null, null)
        } else {
            result.success(if (live(name) > 0) "busy" else "free")
        }
    }

    private fun names(result: MethodChannel.Result) {
        if (WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
            result.success(ProfileStore.getInstance().allProfileNames.filter { PROFILE.matches(it) })
        } else {
            // cannot list them now: unknown, not "none"
            result.success(UNSUPPORTED)
        }
    }

    private fun clear(call: MethodCall, result: MethodChannel.Result) {
        val name = profile(call)
        if (name == null) {
            result.error("bad_profile", null, null)
        } else if (!WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
            // unknown: a profile made while it was supported may be there
            result.success(UNSUPPORTED)
        } else if (live(name) > 0) {
            result.success("busy")
        } else if (WebViewFeature.isFeatureSupported(WebViewFeature.DELETE_BROWSING_DATA)) {
            val profile = ProfileStore.getInstance().getProfile(name)
            if (profile == null) {
                result.success("absent")
                return
            }
            val cookies = profile.cookieManager
            cookies.removeAllCookies {
                try {
                    cookies.flush()
                    WebStorageCompat.deleteBrowsingData(profile.webStorage) {
                        result.success("cleared")
                    }
                } catch (error: RuntimeException) {
                    result.error("failed", error.javaClass.simpleName, null)
                }
            }
        } else {
            // only deleteProfile in a later run (DESIGN_FIX4 3절)
            result.success(UNSUPPORTED)
        }
    }

    private fun delete(call: MethodCall, result: MethodChannel.Result) {
        val name = profile(call)
        if (name == null) {
            result.error("bad_profile", null, null)
        } else if (!WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
            // unknown, nothing deleted: stays 삭제 대기 on the Dart side
            result.success(UNSUPPORTED)
        } else if (live(name) > 0) {
            result.error("in_use", null, null)
        } else {
            try {
                val accepted = ProfileStore.getInstance().deleteProfile(name)
                result.success(if (accepted) "deleted" else "absent")
            } catch (error: IllegalStateException) {
                // a living WebView uses it, or this process has loaded it
                result.error("in_use", null, null)
            }
        }
    }

    private class Bound(val view: WeakReference<WebView>) {
        var destroyed = false
    }

    companion object {
        const val CHANNEL = "io.kova.kovalink/kovaweb_profile"
        private const val UNSUPPORTED = "unsupported"
        private val PROFILE = Regex("^kovaweb-[0-9a-f]{32}$")

        // answers before the Dart side's 5 s close timeout
        private const val RETIRE_WAIT_MS = 4000L
        private val main = Handler(Looper.getMainLooper())

        // Process-wide (the platform thread only), so a re-created engine
        // sees what an earlier one bound: a view counts until this adapter
        // destroyed it - one that went without that (another engine, or
        // garbage collected) stays of unknown end.
        private val bound = HashMap<String, MutableList<Bound>>()
        private val stopped = mutableListOf<WeakReference<WebView>>()
        private val destroyed = mutableListOf<WeakReference<WebView>>()

        private fun live(name: String, except: WebView? = null): Int =
            bound[name]?.count { !it.destroyed && (except == null || it.view.get() !== except) } ?: 0
    }
}
