package com.example.ai_smart_home

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.KeyStore
import java.security.MessageDigest
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Per-Firebase-account, device-local encrypted templates. No photos are stored. */
internal class FaceVault(context: Context, scope: String) {
    private val digest = MessageDigest.getInstance("SHA-256").digest(scope.toByteArray(Charsets.UTF_8))
        .joinToString("") { "%02x".format(it.toInt() and 255) }
    private val alias = "atrium.face.v2.$digest"
    private val file = AtomicFile(File(context.noBackupFilesDir,"$alias.bin"))
    private val aad = "Atrium|SFace-v1|$digest".toByteArray(Charsets.UTF_8)
    private fun key(create: Boolean): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = ks.getKey(alias,null) as? SecretKey
        if(existing != null) return existing
        check(create) { "Local face key unavailable. Delete local face data to reset." }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).build())
        }.generateKey()
    }
    fun list(): List<FaceMath.Person> = synchronized(lock) {
        val bytes = try { file.readFully() } catch(e: java.io.FileNotFoundException) { return@synchronized emptyList() }
        require(bytes.size in 29..200000 && bytes[0].toInt()==1) { "Invalid local face store" }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE,key(false),GCMParameterSpec(128,bytes.copyOfRange(1,13)))
        cipher.updateAAD(aad)
        val rows = JSONArray(String(cipher.doFinal(bytes.copyOfRange(13,bytes.size)),Charsets.UTF_8))
        require(rows.length() <= 20)
        (0 until rows.length()).map { i ->
            val row = rows.getJSONObject(i); val e = row.getJSONArray("embedding")
            require(e.length()==128)
            FaceMath.Person(row.getString("id"),row.getString("name"),FaceMath.normalize(FloatArray(128) { e.getDouble(it).toFloat() }))
        }
    }
    private fun save(people: List<FaceMath.Person>) {
        require(people.size <= 20)
        val rows = JSONArray()
        people.forEach { person ->
            val values = JSONArray(); person.embedding.forEach { values.put(it.toDouble()) }
            rows.put(JSONObject().put("id",person.id).put("name",person.name).put("embedding",values))
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE,key(true)); cipher.updateAAD(aad)
        require(cipher.iv.size == 12)
        val bytes = byteArrayOf(1)+cipher.iv+cipher.doFinal(rows.toString().toByteArray(Charsets.UTF_8))
        val stream = file.startWrite()
        try { stream.write(bytes); file.finishWrite(stream) }
        catch(e: Exception) { file.failWrite(stream); throw e }
    }
    fun enroll(name: String, embedding: FloatArray): FaceMath.Person = synchronized(lock) {
        val people = list(); val trimmed = name.trim()
        require(trimmed.length in 1..40) { "Use a name up to 40 characters" }
        check(people.size<20) { "Local face list is full" }
        check(people.none { it.name.equals(trimmed,true) }) { "That name is already enrolled" }
        val normalized = FaceMath.normalize(embedding)
        check(people.none { FaceMath.cosine(normalized,it.embedding)>=FaceMath.MATCH }) { "This face may already be enrolled" }
        val person = FaceMath.Person(UUID.randomUUID().toString(),trimmed,normalized)
        save(people+person); person
    }
    fun remove(id: String) = synchronized(lock) {
        val people = list(); val remaining = people.filterNot { it.id==id }
        check(remaining.size<people.size) { "Local profile not found" }
        if(remaining.isEmpty()) clear() else save(remaining)
    }
    fun clear() = synchronized(lock) {
        // Delete the key first, making any remaining ciphertext unreadable.
        KeyStore.getInstance("AndroidKeyStore").apply { load(null); deleteEntry(alias) }
        file.delete()
    }
    companion object { private val lock = Any() }
}
