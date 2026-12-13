package com.example.ai_smart_home

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Matrix
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/** Explicit foreground front-camera session, private activity. Frames never leave RAM. */
internal class FaceCameraActivity : ComponentActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val stopped = AtomicBoolean(false)
    private val handler = Handler(Looper.getMainLooper())
    private lateinit var previewView: PreviewView
    private lateinit var cameraUi: FaceCameraUi
    private var cameraProvider: ProcessCameraProvider? = null
    private var pipeline: FacePipeline? = null // worker-thread only
    private lateinit var vault: FaceVault
    private var people: List<FaceMath.Person> = emptyList()
    private lateinit var mode: String
    private lateinit var name: String
    private val stable = FaceMath.StableFrames()
    private var anchor: FloatArray? = null
    private var matchId: String? = null
    private var lastTime = 0L
    private var firstFrameTime = -1L
    @Volatile private var foreground = false
    private var began = false
    private val timeout = Runnable { complete("denied","Verification timed out. No door command sent.") }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setResult(Activity.RESULT_CANCELED)
        mode = intent.getStringExtra("mode") ?: ""
        name = intent.getStringExtra("name")?.trim().orEmpty()
        val scope = intent.getStringExtra("scope").orEmpty()
        if(savedInstanceState != null || mode !in listOf("enroll","verify") || scope.isBlank() || scope.length>512 ||
            (mode=="enroll" && name.length !in 1..40)) { finish(); return }
        vault = FaceVault(applicationContext,scope)
        cameraUi = FaceCameraUi(this, mode == "enroll") {
            complete("cancelled", "Cancelled. No door command sent.")
        }
        previewView = cameraUi.preview
        setContentView(cameraUi.root)
        if(ContextCompat.checkSelfPermission(this,Manifest.permission.CAMERA)==PackageManager.PERMISSION_GRANTED) prepare()
        else requestPermissions(arrayOf(Manifest.permission.CAMERA),33)
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode,permissions,grantResults)
        if(requestCode==33) {
            if(grantResults.firstOrNull()==PackageManager.PERMISSION_GRANTED) prepare()
            else complete("denied","Camera permission was not granted.")
        }
    }
    private fun prepare() {
        if(began || stopped.get()) return
        began=true
        worker.execute {
            try {
                people=vault.list()
                if(mode=="verify" && people.isEmpty()) { complete("denied","Enroll a person first."); return@execute }
                if(mode=="enroll" && (people.size>=20 || people.any { it.name.equals(name,true) })) {
                    complete("denied","The list is full or the name already exists."); return@execute
                }
                pipeline=FacePipeline(applicationContext.assets)
                runOnUiThread { if(!stopped.get() && !isDestroyed) startCamera() }
            } catch(e: Exception) { complete("error",e.message ?: "Cannot initialize face models") }
              catch(e: LinkageError) { complete("error","Native runtime could not load") }
        }
    }
    private fun startCamera() {
        val future=ProcessCameraProvider.getInstance(this)
        future.addListener({
            if(!stopped.get() && !isDestroyed) try {
                val provider=future.get(); cameraProvider=provider
                val preview=Preview.Builder().build().also { it.setSurfaceProvider(previewView.surfaceProvider) }
                val analysis=ImageAnalysis.Builder()
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setTargetResolution(android.util.Size(640,480)).build()
                analysis.setAnalyzer(worker) { frame -> analyze(frame) }
                provider.bindToLifecycle(this,CameraSelector.DEFAULT_FRONT_CAMERA,preview,analysis)
                cameraUi.showStatus("Camera settling. Look straight at the camera.")
                handler.postDelayed(timeout,30000)
            } catch(e: Exception) { complete("error",e.message ?: "Front camera unavailable") }
        },ContextCompat.getMainExecutor(this))
    }
    private fun analyze(image: ImageProxy) {
        var original: Bitmap? = null; var rotated: Bitmap? = null
        try {
            if(stopped.get() || !foreground) return
            val now=SystemClock.elapsedRealtime()
            if(firstFrameTime<0L) firstFrameTime=now
            // Give the front camera time to settle before evaluating any face.
            // No enrollment or verification decision is possible during warmup.
            if(now-firstFrameTime<2000L) return
            if(now-lastTime<120) return
            if(lastTime!=0L && now-lastTime>900) resetSample()
            lastTime=now
            val bitmap=image.toBitmap(); original=bitmap
            val rotation=image.imageInfo.rotationDegrees
            val upright=if(rotation==0) bitmap else Bitmap.createBitmap(bitmap,0,0,bitmap.width,bitmap.height,
                Matrix().apply { postRotate(rotation.toFloat()) },true)
            rotated=upright
            val embedding=pipeline!!.analyze(upright)
            if(stopped.get() || !foreground) return
            val match=FaceMath.match(embedding,people)
            if(mode=="verify") {
                val person=match.person
                if(person==null) { complete("denied","Unknown or ambiguous face. No door command sent.",similarity=match.score); return }
                if(matchId!=null && matchId!=person.id) { complete("denied","Identity changed during verification."); return }
                matchId=person.id
            } else {
                if(people.any { FaceMath.cosine(embedding,it.embedding)>=FaceMath.MATCH }) {
                    complete("denied","This face may already be enrolled."); return
                }
                val first=anchor
                if(first==null) anchor=embedding
                else if(FaceMath.cosine(first,embedding)<FaceMath.MATCH) {
                    resetSample(); update("Keep the same person in the camera."); return
                }
            }
            // Multiple consistent frames improve capture stability only. A photo
            // can match too; never treat this as proof of physical presence.
            if(stable.observe(now)) {
                if(mode=="enroll") {
                    finishEnrollment(anchor ?: error("No enrollment sample"))
                } else {
                    val person=match.person ?: error("Match missing")
                    if(vault.list().none { it.id==person.id }) complete("denied","Local profile was revoked.")
                    else complete("matched","Face matched (no anti-spoof check).",person.name,person.id,match.score)
                }
            } else update("Hold still. Checking face consistency...")
        } catch(e: FacePipeline.Retry) {
            val multiple=e.message?.contains("one person")==true
            resetSample()
            if(multiple) complete("denied","Multiple faces. Start again.")
            else update(e.message ?: "Adjust the camera")
        } catch(e: Exception) { complete("error",e.message ?: "Face processing failed") }
        finally { if(rotated!=null && rotated!==original) rotated.recycle(); original?.recycle(); image.close() }
    }
    private fun resetSample() { stable.interrupt(); anchor=null; matchId=null }
    private fun update(message: String) { runOnUiThread { if(!stopped.get() && !isDestroyed) cameraUi.showStatus(message) } }
    private fun finishEnrollment(embedding: FloatArray) {
        // Commit only while the explicitly consented capture is still active.
        if(!stopped.compareAndSet(false,true)) return
        runOnUiThread {
            if(isDestroyed || isFinishing) return@runOnUiThread
            if(!foreground) { deliver("cancelled","Camera session interrupted."); return@runOnUiThread }
            try {
                val saved=vault.enroll(name,embedding)
                deliver("enrolled","Face enrolled on this phone.",saved.name,saved.id)
            } catch(e: Exception) { deliver("error",e.message ?: "Enrollment failed") }
        }
    }
    private fun deliver(statusCode: String,message: String,name: String="",id: String="",similarity: Double=0.0) {
        if(isDestroyed || isFinishing) return
        setResult(Activity.RESULT_OK,Intent().putExtra("status",statusCode).putExtra("message",message)
            .putExtra("name",name).putExtra("id",id).putExtra("similarity",similarity))
        finish()
    }
    private fun complete(statusCode: String,message: String,name: String="",id: String="",similarity: Double=0.0) {
        if(!stopped.compareAndSet(false,true)) return
        runOnUiThread {
            if(statusCode=="matched" && !foreground) deliver("cancelled","Camera session interrupted.")
            else deliver(statusCode,message,name,id,similarity)
        }
    }
    override fun onResume() { super.onResume(); foreground=true }
    override fun onPause() {
        foreground=false
        super.onPause()
        // Permission prompts occur before prepare(); a backgrounded active
        // capture cannot resume an earlier match result.
        if(began && !isFinishing) complete("cancelled","Camera session interrupted.")
    }
    override fun onDestroy() {
        stopped.set(true); handler.removeCallbacks(timeout); cameraProvider?.unbindAll()
        worker.execute { pipeline?.close(); pipeline=null; anchor=null; people=emptyList() }
        worker.shutdown()
        super.onDestroy()
    }
}
