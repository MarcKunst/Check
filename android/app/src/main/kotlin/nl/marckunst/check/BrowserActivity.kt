package nl.marckunst.check

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.WindowInsets
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONTokener

/**
 * Toont een receptpagina zoals een gewone browser dat doet. Staan de ingrediënten in de pagina,
 * dan gaan die terug naar de app en sluit dit scherm.
 */
class BrowserActivity : Activity() {
    private val main = Handler(Looper.getMainLooper())
    private lateinit var web: WebView

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val link = intent.getStringExtra(LINK) ?: return finish()
        web = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            webViewClient = object : WebViewClient() {
                // Geen andere apps openen vanuit de pagina.
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) =
                    request.url.scheme !in setOf("https", "http")
            }
        }
        val pad = (16 * resources.displayMetrics.density).toInt()
        val hint = TextView(this).apply {
            setText(R.string.browser_hint)
            textSize = 15f
            setPadding(pad, pad, pad, pad)
        }
        setContentView(
            LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                addView(hint, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
                addView(web, LinearLayout.LayoutParams(MATCH_PARENT, 0, 1f))
                setOnApplyWindowInsetsListener { view, insets ->
                    val bars = insets.getInsets(
                        WindowInsets.Type.systemBars() or WindowInsets.Type.ime(),
                    )
                    view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
                    WindowInsets.CONSUMED
                }
            },
        )
        web.loadUrl(link)
        main.postDelayed(::look, 1000)
    }

    /** Kijkt elke seconde, want veel pagina's zetten het recept er pas later in. */
    private fun look() {
        web.evaluateJavascript(SCRIPT) { json ->
            if (isFinishing || isDestroyed) return@evaluateJavascript
            val html = JSONTokener(json ?: "null").nextValue() as? String
            if (html.isNullOrEmpty() || html.length > 300_000) {
                main.postDelayed(::look, 1000)
            } else {
                setResult(RESULT_OK, Intent().putExtra(FOUND, html))
                finish()
            }
        }
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        if (::web.isInitialized) web.destroy()
        super.onDestroy()
    }

    companion object {
        const val LINK = "link"
        const val FOUND = "found"
        private const val SCRIPT = """
            (function () {
              var all = Array.from(document.querySelectorAll('script[type="application/ld+json"]'))
                .filter(function (e) { return /"(recipeIngredient|ingredients)"/.test(e.textContent); })
                .concat(Array.from(document.querySelectorAll(
                  '[itemprop="recipeIngredient"],[itemprop="ingredients"]')));
              if (!all.length) return '';
              var title = document.createElement('title');
              title.textContent = document.title;
              return title.outerHTML + all.map(function (e) { return e.outerHTML; }).join('');
            })()
        """
    }
}
