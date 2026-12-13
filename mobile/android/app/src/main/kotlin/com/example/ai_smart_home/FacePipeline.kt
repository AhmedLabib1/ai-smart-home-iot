package com.example.ai_smart_home

import android.content.res.AssetManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.nio.FloatBuffer
import java.security.MessageDigest
import kotlin.math.*

/** Native FP32 pipeline. No image or template is sent to Flutter or a server. */
internal class FacePipeline(assets: AssetManager) : AutoCloseable {
    private val env = OrtEnvironment.getEnvironment()
    private val sessions = mutableListOf<OrtSession>()
    private val providers = OrtEnvironment.getAvailableProviders().map { it.name }
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    private val detector: OrtSession
    private val recognizer: OrtSession
    init {
        try {
            detector = load(assets,"face_detection_yunet_2023mar.onnx","8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4",true)
            recognizer = load(assets,"face_recognition_sface_2021dec.onnx","0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79",false)
        } catch(e: Throwable) { close(); throw e }
    }
    private fun load(assets: AssetManager,file: String,hash: String,preferXnn: Boolean): OrtSession {
        val bytes = assets.open("atrium_face_models/$file").use { it.readBytes() }
        val checksum = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it.toInt() and 255) }
        check(checksum == hash) { "Model checksum mismatch: $file" }
        fun create(xnn: Boolean): OrtSession = OrtSession.SessionOptions().use { options ->
            options.setIntraOpNumThreads(if(xnn) 1 else 4)
            options.setInterOpNumThreads(1)
            options.addConfigEntry("session.intra_op.allow_spinning","0")
            if(xnn) options.addXnnpack(mapOf("intra_op_num_threads" to "4"))
            env.createSession(bytes,options)
        }
        val session = if(preferXnn && providers.any { it.equals("XNNPACK",true) }) {
            try { create(true) } catch(_: Exception) { create(false) }
        } else create(false)
        sessions.add(session)
        return session
    }
    private fun run(session: OrtSession,bmp: Bitmap,rgb: Boolean): Map<String,FloatArray> {
        val side = bmp.width
        require(side == bmp.height)
        val pixels = IntArray(side*side)
        bmp.getPixels(pixels,0,side,0,0,side,side)
        val size = pixels.size
        val input = FloatArray(size*3)
        for(i in pixels.indices) {
            val color = pixels[i]
            val r = ((color ushr 16) and 255).toFloat()
            val g = ((color ushr 8) and 255).toFloat()
            val b = (color and 255).toFloat()
            input[i] = if(rgb) r else b
            input[size+i] = g
            input[2*size+i] = if(rgb) b else r
        }
        return OnnxTensor.createTensor(env,FloatBuffer.wrap(input),longArrayOf(1,3,side.toLong(),side.toLong())).use { tensor ->
            session.run(mapOf(session.inputNames.single() to tensor)).use { result ->
                result.associate { (name,value) ->
                    val buf = (value as OnnxTensor).floatBuffer ?: error("Unreadable model output")
                    val data = FloatArray(buf.remaining()); buf.get(data)
                    check(data.isNotEmpty() && data.all { it.isFinite() }) { "Invalid model output" }
                    name to data
                }
            }
        }
    }
    class Retry(message: String): Exception(message)
    fun analyze(frame: Bitmap): FloatArray {
        // Preserve aspect ratio, pad right/bottom like the OpenCV detector.
        val factor = 640f / max(frame.width,frame.height)
        val padded = Bitmap.createBitmap(640,640,Bitmap.Config.ARGB_8888)
        val detected = try {
            Canvas(padded).drawBitmap(frame,null,RectF(0f,0f,frame.width*factor,frame.height*factor),paint)
            FaceMath.decode(run(detector,padded,false))
        } finally { padded.recycle() }
        if(detected.isEmpty()) throw Retry("No face detected. Look at the camera.")
        if(detected.size != 1) throw Retry("Only one person may be in the frame.")
        val d = detected.single()
        val face = FaceMath.Face(d.x/factor,d.y/factor,d.w/factor,d.h/factor,FloatArray(10) { d.landmarks[it]/factor },d.score)
        if(min(face.w,face.h)<64 || face.x<0 || face.y<0 || face.x+face.w>frame.width || face.y+face.h>frame.height) {
            throw Retry("Move closer and keep your whole face inside the frame.")
        }
        val t = FaceMath.alignment(face.landmarks)
        val matrix = Matrix().apply { setValues(floatArrayOf(t.a,-t.b,t.tx,t.b,t.a,t.ty,0f,0f,1f)) }
        val aligned = Bitmap.createBitmap(112,112,Bitmap.Config.ARGB_8888)
        val embedding = try {
            Canvas(aligned).drawBitmap(frame,matrix,paint)
            checkQuality(aligned)
            // SFace OpenCV reference uses RGB, original pixel scale.
            FaceMath.normalize(run(recognizer,aligned,true).getValue("fc1"))
        } finally { aligned.recycle() }
        return embedding
    }
    private fun checkQuality(bmp: Bitmap) {
        val pixels = IntArray(112*112); bmp.getPixels(pixels,0,112,0,0,112,112)
        val gray = pixels.map { 0.299*((it ushr 16) and 255)+0.587*((it ushr 8) and 255)+0.114*(it and 255) }
        val mean = gray.average()
        var sum = 0.0; var squares = 0.0; var count = 0
        for(y in 1..110) for(x in 1..110) {
            val i = y*112+x
            val lap = gray[i-1]+gray[i+1]+gray[i-112]+gray[i+112]-4*gray[i]
            sum+=lap; squares+=lap*lap; count++
        }
        if(mean !in 35.0..220.0 || squares/count-(sum/count).pow(2)<20) throw Retry("Use even lighting and hold the phone steady.")
    }
    override fun close() { sessions.asReversed().forEach { runCatching { it.close() } }; sessions.clear() }
}
