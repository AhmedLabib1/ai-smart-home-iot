package com.example.ai_smart_home

import kotlin.math.*

/** Pure numeric postprocessing, separated from Android for repeatable JVM tests. */
internal object FaceMath {
    const val DETECT = 0.90f
    const val MATCH = 0.50
    const val MARGIN = 0.05
    data class Face(val x: Float, val y: Float, val w: Float, val h: Float,
                    val landmarks: FloatArray, val score: Float)
    data class Transform(val a: Float, val b: Float, val tx: Float, val ty: Float)
    data class Person(val id: String, val name: String, val embedding: FloatArray)
    data class Match(val person: Person?, val score: Double)

    fun decode(outputs: Map<String, FloatArray>, side: Int = 640): List<Face> {
        val candidates = mutableListOf<Face>()
        for (stride in intArrayOf(8, 16, 32)) {
            val cols = side / stride
            val count = cols * cols
            val cls = outputs.getValue("cls_$stride")
            val obj = outputs.getValue("obj_$stride")
            val box = outputs.getValue("bbox_$stride")
            val kp = outputs.getValue("kps_$stride")
            require(cls.size == count && obj.size == count && box.size == count * 4 && kp.size == count * 10)
            for (i in 0 until count) {
                val score = sqrt(cls[i].coerceIn(0f, 1f) * obj[i].coerceIn(0f, 1f))
                if (!score.isFinite() || score < DETECT) continue
                val cx = (i % cols + box[4*i]) * stride
                val cy = (i / cols + box[4*i+1]) * stride
                val w = exp(box[4*i+2]) * stride
                val h = exp(box[4*i+3]) * stride
                val points = FloatArray(10) { j -> (kp[i*10+j] + if (j % 2 == 0) i % cols else i / cols) * stride }
                if (listOf(cx,cy,w,h).any { !it.isFinite() } || points.any { !it.isFinite() }) continue
                if (w <= 0 || h <= 0 || w > side*2 || h > side*2) continue
                candidates.add(Face(cx-w/2,cy-h/2,w,h,points,score))
            }
        }
        val kept = mutableListOf<Face>()
        for (candidate in candidates.sortedByDescending { it.score }.take(5000)) {
            if (kept.none { iou(it,candidate) > 0.3 }) kept.add(candidate)
            if (kept.size >= 2) break // only the exactly-one-face case can proceed
        }
        return kept
    }
    private fun iou(a: Face,b: Face): Double {
        val area = max(0f, min(a.x+a.w,b.x+b.w)-max(a.x,b.x)) *
            max(0f,min(a.y+a.h,b.y+b.h)-max(a.y,b.y))
        return (area / (a.w*a.h+b.w*b.h-area)).toDouble()
    }
    /** Least-squares, orientation-preserving similarity to SFace's 112px landmarks. */
    fun alignment(src: FloatArray): Transform {
        require(src.size == 10 && src.all { it.isFinite() })
        val dst = doubleArrayOf(38.2946,51.6963,73.5318,51.5014,56.0252,71.7366,41.5493,92.3655,70.7299,92.2041)
        val sx = (0..4).map { src[it*2].toDouble() }.average()
        val sy = (0..4).map { src[it*2+1].toDouble() }.average()
        val dx = (0..4).map { dst[it*2] }.average()
        val dy = (0..4).map { dst[it*2+1] }.average()
        var aa = 0.0; var bb = 0.0; var denom = 0.0
        for (i in 0..4) {
            val x = src[2*i]-sx; val y = src[2*i+1]-sy
            val u = dst[2*i]-dx; val v = dst[2*i+1]-dy
            aa += x*u+y*v; bb += x*v-y*u; denom += x*x+y*y
        }
        require(denom > 1e-6)
        val a = aa/denom; val b = bb/denom
        require(a*a+b*b > 1e-8)
        return Transform(a.toFloat(),b.toFloat(),(dx-a*sx+b*sy).toFloat(),(dy-b*sx-a*sy).toFloat())
    }
    fun normalize(v: FloatArray): FloatArray {
        require(v.size == 128 && v.all { it.isFinite() })
        val length = sqrt(v.sumOf { it.toDouble()*it })
        require(length > 1e-8 && length.isFinite())
        return FloatArray(v.size) { (v[it]/length).toFloat() }
    }
    fun cosine(a: FloatArray,b: FloatArray): Double {
        require(a.size == 128 && b.size == 128)
        return a.indices.sumOf { a[it].toDouble()*b[it] }.coerceIn(-1.0,1.0)
    }
    fun match(embedding: FloatArray, people: List<Person>): Match {
        val sorted = people.map { it to cosine(embedding,it.embedding) }.sortedByDescending { it.second }
        val best = sorted.firstOrNull() ?: return Match(null,0.0)
        return if (best.second >= MATCH && (sorted.size == 1 || best.second-sorted[1].second >= MARGIN))
            Match(best.first,best.second) else Match(null,best.second)
    }
    /** Debounce three consistent frames; NOT a liveness or anti-spoof check. */
    class StableFrames {
        private var first = -1L
        private var last = -1L
        private var frames = 0
        fun interrupt() { first = -1L; last = -1L; frames = 0 }
        fun observe(time: Long): Boolean {
            require(time >= 0)
            if(last >= 0 && (time < last || time-last > 900)) interrupt()
            if(first < 0) first = time
            if(last != time) frames++
            last = time
            return frames >= 3 && time-first >= 350
        }
    }
}
