package cc.craftingtable.builderos

import android.content.Context
import android.content.Intent
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

@Serializable
data class GitHubRelease(
    @SerialName("tag_name") val tag: String, val body: String? = null, val assets: List<Asset> = emptyList(),
) {
    @Serializable
    data class Asset(val name: String, @SerialName("browser_download_url") val url: String, val digest: String? = null)

    val version: String get() = tag.removePrefix("v")
    val apk: Asset? get() = assets.firstOrNull { it.name.endsWith(".apk") }
}

/** Checks GitHub Releases, and hands a verified APK to Android's installer. */
object Updates {
    const val REPO = "devasenan134/builderos"
    private val json = Json { ignoreUnknownKeys = true }
    private val http = OkHttpClient.Builder().callTimeout(3, TimeUnit.MINUTES).build()

    suspend fun latest(): GitHubRelease = withContext(Dispatchers.IO) {
        val req = Request.Builder().url("https://api.github.com/repos/$REPO/releases/latest").header("Accept", "application/vnd.github+json").build()
        http.newCall(req).execute().use { r ->
            if (r.code == 404) throw ApiException("No release has been published on GitHub yet.")
            if (!r.isSuccessful) throw ApiException("GitHub answered with an error (${r.code}). Try again later.")
            json.decodeFromString(GitHubRelease.serializer(), r.body.string())
        }
    }

    suspend fun download(context: Context, release: GitHubRelease): File = withContext(Dispatchers.IO) {
        val asset = release.apk ?: throw ApiException("This release has no Android build.")
        val bytes = http.newCall(Request.Builder().url(asset.url).build()).execute().use { r ->
            if (!r.isSuccessful) throw ApiException("The download failed (${r.code}).")
            r.body.bytes()
        }
        if (!matches(bytes, asset.digest)) throw ApiException("The download doesn't match GitHub's checksum, so it wasn't installed.")
        val dir = File(context.cacheDir, "updates").apply { deleteRecursively(); mkdirs() }
        File(dir, "BuilderOS.apk").apply { writeBytes(bytes) }
    }

    /** Android asks for confirmation, and only accepts an APK signed with this app's key. */
    fun install(context: Context, apk: File) {
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.updates", apk)
        context.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    fun isNewer(a: String, b: String): Boolean {
        val x = a.split(".").map { it.toIntOrNull() ?: 0 }
        val y = b.split(".").map { it.toIntOrNull() ?: 0 }
        for (i in 0 until maxOf(x.size, y.size)) {
            val l = x.getOrElse(i) { 0 }
            val r = y.getOrElse(i) { 0 }
            if (l != r) return l > r
        }
        return false
    }

    /** A missing digest fails: nothing unverified gets installed. */
    fun matches(bytes: ByteArray, digest: String?): Boolean =
        digest?.lowercase() == "sha256:" + MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
}
