package com.example.ai_smart_home

import kotlin.math.abs
import kotlin.math.ln

/** Standalone deterministic regression tests: no images, Android SDK or model files. */
fun main() {
    val a = FloatArray(128).apply { this[0]=1f }
    val b = FloatArray(128).apply { this[1]=1f }
    val c = FloatArray(128).apply { this[0]=.99f; this[1]=.01f }
    val person=FaceMath.Person("a","A",FaceMath.normalize(a))
    val other=FaceMath.Person("b","B",FaceMath.normalize(b))
    val ambiguous=FaceMath.Person("c","C",FaceMath.normalize(c))
    check(FaceMath.match(a,listOf(person,other)).person?.id=="a")
    check(FaceMath.match(a,listOf(other)).person==null)
    check(FaceMath.match(a,listOf(person,ambiguous)).person==null)
    check(FaceMath.match(a,emptyList()).person==null)
    check(runCatching { FaceMath.normalize(FloatArray(128)) }.isFailure)
    check(runCatching { FaceMath.normalize(FloatArray(128) { Float.NaN }) }.isFailure)
    val stable=FaceMath.StableFrames()
    check(!stable.observe(0)); check(!stable.observe(0)); check(!stable.observe(180)); check(stable.observe(360))
    stable.interrupt()
    check(!stable.observe(400)); check(!stable.observe(600)); check(!stable.observe(1700))
    check(!stable.observe(1880)); check(stable.observe(2060))
    stable.interrupt()
    check(!stable.observe(2200)); check(!stable.observe(2400)); stable.interrupt()
    check(!stable.observe(2600)); check(!stable.observe(2780)); check(stable.observe(2960))
    val points=floatArrayOf(38.2946f,51.6963f,73.5318f,51.5014f,56.0252f,71.7366f,41.5493f,92.3655f,70.7299f,92.2041f)
    val src=FloatArray(10) { i -> points[i]*2 + if(i%2==0) 12 else 20 }
    val transform=FaceMath.alignment(src)
    check(abs(transform.a-.5f)<1e-4 && abs(transform.b)<1e-4 && abs(transform.tx+6)<1e-3 && abs(transform.ty+10)<1e-3)
    val output=mutableMapOf<String,FloatArray>()
    for(s in intArrayOf(8,16,32)) {
        val count=(640/s)*(640/s)
        output["cls_$s"]=FloatArray(count); output["obj_$s"]=FloatArray(count)
        output["bbox_$s"]=FloatArray(count*4); output["kps_$s"]=FloatArray(count*10)
    }
    check(FaceMath.decode(output).isEmpty())
    fun addFace(index: Int) {
        output.getValue("cls_8")[index]=.99f; output.getValue("obj_8")[index]=.99f
        output.getValue("bbox_8")[4*index+2]=ln(10f); output.getValue("bbox_8")[4*index+3]=ln(10f)
    }
    addFace(20*80+20); addFace(20*80+21)
    val face=FaceMath.decode(output).single()
    check(abs(face.w-80f)<1e-3 && abs(face.x-120f)<1e-3)
    addFace(50*80+50); check(FaceMath.decode(output).size==2)
    println("FaceMath tests passed: matching, ambiguity, invalid vectors, stable frames, alignment, YuNet decoding and NMS.")
}
