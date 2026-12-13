package com.example.ai_smart_home

import android.app.Activity
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.camera.view.PreviewView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import kotlin.math.roundToInt

/** Presentation only: the guide is not a detector or an additional match gate. */
internal class FaceCameraUi(
    activity: Activity,
    enrollment: Boolean,
    onCancel: () -> Unit,
) {
    private val context: Context = activity
    private val density = context.resources.displayMetrics.density
    private val backgroundColor = Color.rgb(28, 26, 23)
    private val surface = Color.rgb(38, 35, 31)
    private val outline = Color.rgb(59, 53, 46)
    private val brass = Color.rgb(225, 183, 125)
    private val ink = Color.rgb(245, 240, 231)
    private val muted = Color.rgb(190, 180, 166)
    private val darkInk = Color.rgb(43, 33, 23)
    private val match = ViewGroup.LayoutParams.MATCH_PARENT
    private val wrap = ViewGroup.LayoutParams.WRAP_CONTENT
    private fun dp(value: Int): Int = (value * density).roundToInt()

    val root = FrameLayout(context).apply { setBackgroundColor(backgroundColor) }
    val preview = PreviewView(context).apply {
        // Fill the rounded card without letterboxing. The analyzer still receives
        // the original ImageAnalysis frames and does not depend on this crop.
        scaleType = PreviewView.ScaleType.FILL_CENTER
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
    }
    private val statusChip = label("Preparing camera", 12f, ink, true)
    private val status = label("Preparing camera and models...", 14f, ink, true)

    init {
        WindowCompat.setDecorFitsSystemWindows(activity.window, false)
        activity.window.statusBarColor = Color.TRANSPARENT
        activity.window.navigationBarColor = backgroundColor
        root.post {
            if (root.isAttachedToWindow) {
                WindowCompat.getInsetsController(activity.window, root).apply {
                    isAppearanceLightStatusBars = false
                    isAppearanceLightNavigationBars = false
                }
                ViewCompat.requestApplyInsets(root)
            }
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val safe = insets.getInsets(
                WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout(),
            )
            view.setPadding(safe.left, safe.top, safe.right, safe.bottom)
            insets
        }
        val scroll = ScrollView(context).apply {
            isFillViewport = true
            isVerticalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_IF_CONTENT_SCROLLS
        }
        root.addView(scroll, FrameLayout.LayoutParams(match, match))
        val content = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(20), dp(8), dp(20), dp(16))
        }
        scroll.addView(content, FrameLayout.LayoutParams(match, wrap))

        val header = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val back = action("\u2039", surface, ink, outline, onCancel).apply {
            textSize = 28f
            contentDescription = "Back. Cancel face camera."
            setPadding(0, 0, 0, 0)
        }
        header.addView(back, LinearLayout.LayoutParams(dp(48), dp(48)))
        header.addView(label("Face recognition", 17f, ink, true).apply {
            setPadding(dp(12), 0, dp(8), 0)
        }, LinearLayout.LayoutParams(0, wrap, 1f))
        header.addView(label("SMART DOOR", 10f, brass, true), LinearLayout.LayoutParams(wrap, wrap))
        content.addView(header, LinearLayout.LayoutParams(match, wrap))

        val icon = ScanIcon(context, brass).apply {
            background = rounded(Color.rgb(67, 55, 37), 16, outline)
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        content.addView(icon, LinearLayout.LayoutParams(dp(48), dp(48)).apply { topMargin = dp(16) })
        add(content, label(if (enrollment) "Enroll a person" else "Authorize unlock", 25f, ink, true).apply {
            gravity = Gravity.CENTER
        }, 10)
        add(content, label("Look straight at the camera", 15f, muted).apply {
            gravity = Gravity.CENTER
        }, 4)

        val cameraCard = object : FrameLayout(context) {
            override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
                val width = View.MeasureSpec.getSize(widthMeasureSpec)
                val desired = (width * 1.12f).roundToInt().coerceIn(dp(240), dp(420))
                super.onMeasure(widthMeasureSpec, View.MeasureSpec.makeMeasureSpec(desired, View.MeasureSpec.EXACTLY))
            }
        }.apply {
            background = rounded(Color.BLACK, 22)
            clipToOutline = true
            foreground = rounded(Color.TRANSPARENT, 22, brass)
        }
        cameraCard.addView(preview, FrameLayout.LayoutParams(match, match))
        cameraCard.addView(FaceGuide(context, brass), FrameLayout.LayoutParams(match, match))
        statusChip.apply {
            setPadding(dp(12), dp(8), dp(12), dp(8))
            background = rounded(Color.argb(225, 28, 26, 23), 20)
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        cameraCard.addView(statusChip, FrameLayout.LayoutParams(wrap, wrap, Gravity.TOP or Gravity.START).apply {
            setMargins(dp(12), dp(12), dp(12), 0)
        })
        status.apply {
            gravity = Gravity.CENTER
            setPadding(dp(12), dp(10), dp(12), dp(10))
            background = rounded(Color.argb(230, 28, 26, 23), 16)
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        cameraCard.addView(status, FrameLayout.LayoutParams(match, wrap, Gravity.BOTTOM).apply {
            setMargins(dp(12), 0, dp(12), dp(12))
        })
        add(content, cameraCard, 18)

        val info = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = rounded(surface, 16, outline)
            setPadding(dp(14), dp(12), dp(14), dp(12))
        }
        info.addView(label("i", 18f, brass, true).apply {
            gravity = Gravity.CENTER
            background = rounded(Color.TRANSPARENT, 50, brass)
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }, LinearLayout.LayoutParams(dp(28), dp(28)))
        val warning = "One face only. Images processed on this phone. No anti-spoof protection."
        info.addView(label(if (enrollment) warning else "$warning Demo door only.", 13f, muted).apply {
            setPadding(dp(12), 0, 0, 0)
        }, LinearLayout.LayoutParams(0, wrap, 1f))
        add(content, info, 14)

        // The actual capture remains automatic, as in the original workflow.
        // This is an informational strip, deliberately not a second capture button.
        val automatic = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            background = rounded(brass, 16)
            setPadding(dp(14), dp(12), dp(14), dp(12))
            minimumHeight = dp(52)
        }
        automatic.addView(ScanIcon(context, darkInk).apply {
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }, LinearLayout.LayoutParams(dp(26), dp(26)))
        automatic.addView(label(if (enrollment) "Automatic capture" else "Automatic verification", 16f, darkInk, true).apply {
            setPadding(dp(8), 0, 0, 0)
        }, LinearLayout.LayoutParams(wrap, wrap))
        add(content, automatic, 14)
        add(content, action("Cancel", surface, ink, outline, onCancel), 10)
    }

    fun showStatus(message: String) {
        if (status.text.toString() == message) return
        status.text = message
        statusChip.text = when {
            message.startsWith("Preparing") -> "Preparing camera"
            message.startsWith("Camera settling") -> "Camera settling"
            message.startsWith("Hold still") -> "Checking face"
            else -> "Adjust position"
        }
    }

    private fun label(value: String, size: Float, color: Int, bold: Boolean = false) = TextView(context).apply {
        text = value
        textSize = size
        setTextColor(color)
        typeface = Typeface.create(if (bold) "sans-serif-medium" else "sans-serif", Typeface.NORMAL)
        includeFontPadding = false
        setLineSpacing(dp(2).toFloat(), 1f)
    }

    private fun rounded(fill: Int, radius: Int, stroke: Int? = null) = GradientDrawable().apply {
        setColor(fill)
        cornerRadius = dp(radius).toFloat()
        if (stroke != null) setStroke(dp(1), stroke)
    }

    private fun action(value: String, fill: Int, color: Int, border: Int, onClick: () -> Unit) = Button(context).apply {
        text = value
        textSize = 16f
        setAllCaps(false)
        typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        setTextColor(color)
        gravity = Gravity.CENTER
        minimumHeight = dp(48)
        minHeight = dp(48)
        minimumWidth = dp(48)
        minWidth = dp(48)
        setPadding(dp(12), dp(12), dp(12), dp(12))
        stateListAnimator = null
        backgroundTintList = null
        background = RippleDrawable(ColorStateList.valueOf(0x22FFFFFF), rounded(fill, 16, border), null)
        setOnClickListener { onClick() }
    }

    private fun add(parent: LinearLayout, child: View, top: Int) {
        parent.addView(child, LinearLayout.LayoutParams(match, wrap).apply { topMargin = dp(top) })
    }
}

/** Visual alignment guide only; never used to determine a match. */
private class FaceGuide(context: Context, color: Int) : View(context) {
    private val dp = resources.displayMetrics.density
    private val shade = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = 0x44000000 }
    private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        this.color = color
        style = Paint.Style.STROKE
        strokeWidth = 2.5f * dp
        strokeCap = Paint.Cap.ROUND
        pathEffect = DashPathEffect(floatArrayOf(10f * dp, 7f * dp), 0f)
    }
    private val mask = Path()
    private val oval = RectF()

    init { importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        oval.set(w * .22f, h * .14f, w * .78f, h * .82f)
        mask.reset()
        mask.fillType = Path.FillType.EVEN_ODD
        mask.addRect(0f, 0f, w.toFloat(), h.toFloat(), Path.Direction.CW)
        mask.addOval(oval, Path.Direction.CW)
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        canvas.drawPath(mask, shade)
        canvas.drawOval(oval, ring)
    }
}

private class ScanIcon(context: Context, color: Int) : View(context) {
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        this.color = color
        style = Paint.Style.STROKE
        strokeWidth = 1.8f
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val size = minOf(width, height) * .67f
        if (size <= 0f) return
        canvas.save()
        canvas.translate((width - size) / 2f, (height - size) / 2f)
        canvas.scale(size / 24f, size / 24f)
        val corners = Path().apply {
            moveTo(8f, 2f); lineTo(2f, 2f); lineTo(2f, 8f)
            moveTo(16f, 2f); lineTo(22f, 2f); lineTo(22f, 8f)
            moveTo(2f, 16f); lineTo(2f, 22f); lineTo(8f, 22f)
            moveTo(16f, 22f); lineTo(22f, 22f); lineTo(22f, 16f)
        }
        canvas.drawPath(corners, line)
        canvas.drawCircle(12f, 9f, 3f, line)
        canvas.drawArc(RectF(6f, 14f, 18f, 22f), 190f, 160f, false, line)
        canvas.restore()
    }
}
