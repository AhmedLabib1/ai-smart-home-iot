package com.example.ai_smart_home

import android.content.res.AssetManager
import android.os.Build
import android.os.Debug
import android.util.Log
import ai.onnxruntime.OnnxJavaType
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import ai.onnxruntime.TensorInfo
import java.nio.FloatBuffer
import java.security.MessageDigest
import kotlin.math.ceil
import kotlin.random.Random

/** Synthetic model smoke test only. No camera, identities, or door commands. */
internal object FaceBenchmark {
    private const val WARMUP = 5
    private const val SAMPLES = 20
    private const val THREADS = 4
    private const val TAG = "AtriumFaceLab"
    private data class Model(val name: String, val file: String, val sha256: String, val side: Int)
    private val models = listOf(
        Model("YuNet", "face_detection_yunet_2023mar.onnx", "8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4", 640),
        Model("SFace", "face_recognition_sface_2021dec.onnx", "0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79", 112)
    )

    fun run(assets: AssetManager): Map<String, Any> {
        val env = OrtEnvironment.getEnvironment()
        val providers = OrtEnvironment.getAvailableProviders().map { it.name }
        val xnnAvailable = providers.any { it.equals("XNNPACK", ignoreCase = true) }
        val rows = mutableListOf<Map<String, Any>>()
        val pssBefore = Debug.getPss() / 1024.0
        for (model in models) {
            val bytes = try {
                assets.open("atrium_face_models/${model.file}").use { it.readBytes() }.also {
                    val actual = MessageDigest.getInstance("SHA-256").digest(it)
                        .joinToString("") { b -> "%02x".format(b.toInt() and 0xff) }
                    check(actual == model.sha256) { "Model checksum mismatch: ${model.file}" }
                }
            } catch (e: Exception) {
                rows.add(errorRow(model, "CPU", "${e.message}. Run prepare_mobile_face_models.py before building."))
                continue
            }
            for (xnn in listOf(false, true)) {
                val label = if (xnn) "XNNPACK + CPU" else "CPU"
                val row = if (xnn && !xnnAvailable) {
                    errorRow(model, label, "XNNPACK is not listed by this Android runtime")
                } else try {
                    measure(env, model, bytes, xnn, label)
                } catch (e: Exception) {
                    errorRow(model, label, e.message ?: "Inference failed")
                }
                rows.add(row)
                Log.i(TAG, row.toString())
            }
        }
        return mapOf(
            "device" to "${Build.MANUFACTURER} ${Build.MODEL}",
            "abi" to Build.SUPPORTED_ABIS.joinToString(", "),
            "runtime" to env.version,
            "providers" to providers.joinToString(", "),
            "threads" to THREADS,
            "samples" to SAMPLES,
            "pssBeforeMb" to pssBefore,
            "pssAfterMb" to Debug.getPss() / 1024.0,
            "rows" to rows
        )
    }

    private fun errorRow(model: Model, provider: String, message: String): Map<String, Any> =
        mapOf("model" to model.name, "provider" to provider, "error" to message)

    private fun elapsed(start: Long): Double = (System.nanoTime() - start) / 1_000_000.0

    private fun measure(
        env: OrtEnvironment, model: Model, bytes: ByteArray, xnn: Boolean, provider: String
    ): Map<String, Any> {
        OrtSession.SessionOptions().use { options ->
            options.setIntraOpNumThreads(if (xnn) 1 else THREADS)
            options.setInterOpNumThreads(1)
            options.addConfigEntry("session.intra_op.allow_spinning", "0")
            if (xnn) options.addXnnpack(mapOf("intra_op_num_threads" to THREADS.toString()))
            val start = System.nanoTime()
            env.createSession(bytes, options).use { session ->
                val loadMs = elapsed(start)
                val input = session.inputInfo.entries.single()
                val info = input.value.info as? TensorInfo ?: error("Expected a tensor input")
                check(info.type == OnnxJavaType.FLOAT) { "Expected FP32 input" }
                val expected = longArrayOf(1, 3, model.side.toLong(), model.side.toLong())
                val actual = info.shape
                check(actual.size == expected.size && actual.indices.all { actual[it] <= 0 || actual[it] == expected[it] }) {
                    "Unexpected input shape: ${actual.contentToString()} (expected ${expected.contentToString()})"
                }
                // Identical seeded synthetic input for both CPU configurations. This is
                // a runtime test, not an implementation of image preprocessing or face matching.
                val random = Random(42)
                val inputData = FloatArray(3 * model.side * model.side) { random.nextFloat() * 255f }
                OnnxTensor.createTensor(env, FloatBuffer.wrap(inputData), expected).use { tensor ->
                    val feed = mapOf(input.key to tensor)
                    var outputSummary = ""
                    repeat(WARMUP) { i ->
                        session.run(feed).use { output ->
                            if (i == 0) {
                                val descriptions = mutableListOf<String>()
                                for ((name, value) in output) {
                                    val out = value as? OnnxTensor ?: error("Unexpected output type")
                                    val outInfo = out.info as TensorInfo
                                    check(outInfo.type == OnnxJavaType.FLOAT) { "Expected FP32 output" }
                                    val data = out.floatBuffer ?: error("Unreadable tensor output")
                                    check(data.hasRemaining()) { "Empty output" }
                                    while (data.hasRemaining()) check(data.get().isFinite()) { "Non-finite output" }
                                    descriptions.add("$name ${outInfo.shape.contentToString()}")
                                }
                                check(descriptions.isNotEmpty()) { "No model output" }
                                outputSummary = descriptions.joinToString("; ")
                            }
                        }
                    }
                    val times = DoubleArray(SAMPLES) {
                        val tick = System.nanoTime()
                        session.run(feed).use { /* Native outputs closed every run. */ }
                        elapsed(tick)
                    }.sorted()
                    return mapOf(
                        "model" to model.name, "provider" to provider,
                        "input" to expected.contentToString(), "outputs" to outputSummary,
                        "loadMs" to loadMs, "medianMs" to (times[9] + times[10]) / 2.0,
                        "p95Ms" to times[ceil(0.95 * SAMPLES).toInt() - 1],
                        "meanMs" to times.average(), "pssMb" to Debug.getPss() / 1024.0
                    )
                }
            }
        }
    }
}
