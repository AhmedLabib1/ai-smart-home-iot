package com.example.ai_smart_home

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingSpeech: MethodChannel.Result? = null
    private val speechRequestCode = 8317
    private var faceBenchmarkRunning = false
    private var pendingFace: MethodChannel.Result? = null
    private val faceRequestCode = 8318

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "atrium/face_lab")
            .setMethodCallHandler { call, result ->
                if (call.method != "benchmark") {
                    result.notImplemented()
                } else if (faceBenchmarkRunning || pendingFace != null) {
                    result.error("busy", "Face benchmark is already running", null)
                } else {
                    faceBenchmarkRunning = true
                    val appAssets = applicationContext.assets
                    Thread({
                        try {
                            val report = FaceBenchmark.run(appAssets)
                            runOnUiThread {
                                faceBenchmarkRunning = false
                                if (!isDestroyed) result.success(report)
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                faceBenchmarkRunning = false
                                if (!isDestroyed) result.error("benchmark", e.message ?: "Benchmark failed", null)
                            }
                        } catch (e: LinkageError) {
                            runOnUiThread {
                                faceBenchmarkRunning = false
                                if (!isDestroyed) result.error("runtime", "ONNX Runtime could not load: ${e.message}", null)
                            }
                        }
                    }, "atrium-face-benchmark").start()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "atrium/mobile_face")
            .setMethodCallHandler { call, result ->
                val scope = call.argument<String>("scope").orEmpty()
                if (scope.isBlank() || scope.length > 512) {
                    result.error("scope", "Sign in to the approved home account", null)
                } else if (faceBenchmarkRunning || pendingFace != null || pendingSpeech != null) {
                    result.error("busy", "Another camera, voice or benchmark session is active", null)
                } else try {
                    val vault = FaceVault(applicationContext, scope)
                    when (call.method) {
                        "list" -> result.success(vault.list().map { mapOf("id" to it.id, "name" to it.name) })
                        "remove" -> { vault.remove(call.argument<String>("id").orEmpty()); result.success(null) }
                        "clear" -> { vault.clear(); result.success(null) }
                        "enroll", "verify" -> {
                            val name = call.argument<String>("name").orEmpty().trim()
                            if (call.method == "enroll" && (name.length !in 1..40 || call.argument<Boolean>("consent") != true)) {
                                result.error("consent", "Name and informed consent are required", null)
                            } else {
                                val capture = Intent(this, FaceCameraActivity::class.java)
                                    .putExtra("scope", scope).putExtra("mode", call.method).putExtra("name", name)
                                pendingFace = result
                                try { startActivityForResult(capture, faceRequestCode) }
                                catch (e: Exception) { pendingFace = null; result.error("camera", "Could not open camera", null) }
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("face", e.message ?: "Local face data unavailable", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "atrium/speech")
            .setMethodCallHandler { call, result ->
                if (call.method != "recognize") {
                    result.notImplemented()
                } else if (pendingSpeech != null || pendingFace != null) {
                    result.error("busy", "Speech recognition already active", null)
                } else {
                    val locale = call.argument<String>("locale")
                    if (locale != "ar-EG" && locale != "en-US") {
                        result.error("locale", "Unsupported language", null)
                    } else {
                        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                            putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                            putExtra(RecognizerIntent.EXTRA_PROMPT, "Speak one Atrium command")
                        }
                        pendingSpeech = result
                        try {
                            // The system/provider owns microphone permission and recording UI.
                            startActivityForResult(intent, speechRequestCode)
                        } catch (_: ActivityNotFoundException) {
                            pendingSpeech = null
                            result.error("unavailable", "No Android speech provider", null)
                        } catch (_: SecurityException) {
                            pendingSpeech = null
                            result.error("unavailable", "Speech provider unavailable", null)
                        }
                    }
                }
            }
    }

    @Deprecated("Android activity result callback used by the system recognizer")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == faceRequestCode) {
            val pending = pendingFace ?: return
            pendingFace = null
            if (resultCode != Activity.RESULT_OK || data == null) pending.success(null)
            else pending.success(mapOf(
                "status" to data.getStringExtra("status"),
                "message" to data.getStringExtra("message"),
                "name" to data.getStringExtra("name"),
                "id" to data.getStringExtra("id"),
                "similarity" to data.getDoubleExtra("similarity", 0.0)
            ))
            return
        }
        if (requestCode != speechRequestCode) return
        val pending = pendingSpeech ?: return
        pendingSpeech = null
        val text = if (resultCode == Activity.RESULT_OK) {
            data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
        } else null
        pending.success(text)
    }

    override fun onDestroy() {
        pendingFace?.success(null)
        pendingFace = null
        pendingSpeech?.success(null)
        pendingSpeech = null
        super.onDestroy()
    }
}
