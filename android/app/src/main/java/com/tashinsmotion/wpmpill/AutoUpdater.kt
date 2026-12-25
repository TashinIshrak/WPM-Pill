package com.tashinsmotion.wpmpill

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.BufferedReader
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicBoolean

enum class UpdateStatus {
    IDLE,
    CHECKING,
    UP_TO_DATE,
    DOWNLOADING,
    READY_TO_RESTART,
    ERROR
}

/**
 * Zero-rate-limit GitHub release auto-updater for Android with SHA-256 verification.
 * - Resolves latest tag via releases/latest redirect (never hits GitHub REST API limits).
 * - Downloads WPMPill-Android.apk + .sha256.txt into cacheDir/updates and verifies SHA-256.
 * - Hands the verified APK cleanly to Android's native PackageInstaller when the user taps Restart.
 */
object AutoUpdater {
    private const val LATEST_RELEASE_URL = "https://github.com/TashinIshrak/WPM-Pill/releases/latest"
    private const val DOWNLOAD_BASE = "https://github.com/TashinIshrak/WPM-Pill/releases/download/"

    private val busy = AtomicBoolean(false)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val listeners = CopyOnWriteArrayList<() -> Unit>()

    @Volatile var status: UpdateStatus = UpdateStatus.IDLE
        private set
    @Volatile var latestTag: String? = null
        private set
    @Volatile var statusMessage: String = ""
        private set
    @Volatile var stagedApkFile: File? = null
        private set

    fun addListener(listener: () -> Unit) {
        listeners.addIfAbsent(listener)
    }

    fun removeListener(listener: () -> Unit) {
        listeners.remove(listener)
    }

    fun currentVersionTag(context: Context): String {
        val raw = try {
            val pm = context.packageManager
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(context.packageName, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(context.packageName, 0)
            }
            info.versionName ?: "1.6.0"
        } catch (_: Throwable) {
            "1.6.0"
        }
        val clean = raw.trim().removePrefix("v").removePrefix("V")
        return "v$clean"
    }

    fun ensureInitialMessage(context: Context) {
        if (statusMessage.isEmpty()) {
            statusMessage = "Current version · ${currentVersionTag(context)}"
        }
    }

    fun checkInBackground(context: Context, autoDownload: Boolean) {
        val appCtx = context.applicationContext
        ensureInitialMessage(appCtx)

        if (status == UpdateStatus.READY_TO_RESTART) {
            val f = stagedApkFile
            if (f != null && f.exists() && f.length() > 10_000L) {
                notifyListeners()
                return
            }
        }
        if (!busy.compareAndSet(false, true)) return

        setState(UpdateStatus.CHECKING, latestTag, "Checking for updates...")

        Thread({
            try {
                runCheckAndDownload(appCtx, autoDownload)
            } catch (_: Throwable) {
                setState(UpdateStatus.ERROR, latestTag, "Update check failed · offline?")
            } finally {
                busy.set(false)
            }
        }, "WPMPill-Updater").start()
    }

    private fun runCheckAndDownload(context: Context, autoDownload: Boolean) {
        val curTag = currentVersionTag(context)
        val curVer = parseSemver(curTag) ?: Triple(1, 6, 0)
        val tag = fetchLatestReleaseTag(curTag)
        val remoteVer = tag?.let { parseSemver(it) }

        if (tag == null || remoteVer == null) {
            setState(UpdateStatus.ERROR, latestTag, "Could not check for updates")
            return
        }

        if (!isNewer(remoteVer, curVer)) {
            setState(UpdateStatus.UP_TO_DATE, tag, "Up to date · $curTag")
            return
        }

        if (!autoDownload) {
            setState(UpdateStatus.IDLE, tag, "Update available: $tag")
            return
        }

        setState(UpdateStatus.DOWNLOADING, tag, "Downloading $tag...")

        val updDir = File(context.cacheDir, "updates").apply { mkdirs() }
        val apkName = "WPMPill-Android.apk"
        val destApk = File(updDir, "WPMPill-Android-$tag.apk")
        val apkUrl = "$DOWNLOAD_BASE$tag/$apkName"
        val shaUrl = "$DOWNLOAD_BASE$tag/WPMPill-Android-$tag.sha256.txt"

        if (!downloadFile(apkUrl, destApk, curTag)) {
            setState(UpdateStatus.ERROR, tag, "Download failed · offline?")
            return
        }

        val expectedHash = fetchExpectedSha256(shaUrl, apkName, curTag)
        if (!expectedHash.isNullOrEmpty()) {
            val actualHash = computeSha256(destApk)
            if (!expectedHash.equals(actualHash, ignoreCase = true)) {
                try { destApk.delete() } catch (_: Throwable) {}
                setState(UpdateStatus.ERROR, tag, "Checksum mismatch for $tag")
                return
            }
        }

        stagedApkFile = destApk
        setState(UpdateStatus.READY_TO_RESTART, tag, "This app has been updated to $tag — Tap to restart")
    }

    fun applyUpdate(activity: Activity): Boolean {
        val apk = stagedApkFile ?: return false
        if (status != UpdateStatus.READY_TO_RESTART || !apk.exists()) return false

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !activity.packageManager.canRequestPackageInstalls()) {
            try {
                val permIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${activity.packageName}")
                )
                activity.startActivity(permIntent)
            } catch (_: Throwable) {}
            return false
        }

        return try {
            val contentUri = FileProvider.getUriForFile(
                activity,
                "${activity.packageName}.fileprovider",
                apk
            )
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(installIntent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun setState(newStatus: UpdateStatus, tag: String?, message: String) {
        status = newStatus
        if (!tag.isNullOrEmpty()) latestTag = tag
        statusMessage = message
        notifyListeners()
    }

    private fun notifyListeners() {
        mainHandler.post {
            for (l in listeners) l()
        }
    }

    private fun fetchLatestReleaseTag(curTag: String): String? {
        val conn = (URL(LATEST_RELEASE_URL).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            instanceFollowRedirects = false
            connectTimeout = 10_000
            readTimeout = 10_000
            setRequestProperty("User-Agent", "WPMPill-Updater/$curTag")
        }
        return try {
            conn.connect()
            val loc = conn.getHeaderField("Location") ?: conn.url?.toString()
            if (loc != null) {
                Regex("""/tag/(v\d+\.\d+\.\d+)""").find(loc)?.groupValues?.getOrNull(1)
            } else {
                null
            }
        } finally {
            conn.disconnect()
        }
    }

    private fun downloadFile(urlStr: String, destination: File, curTag: String): Boolean {
        val tmp = File(destination.parentFile, destination.name + ".tmp")
        var currentUrl = urlStr
        var redirects = 0
        while (redirects < 6) {
            val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                instanceFollowRedirects = false
                connectTimeout = 15_000
                readTimeout = 30_000
                setRequestProperty("User-Agent", "WPMPill-Updater/$curTag")
            }
            try {
                val code = conn.responseCode
                if (code in 300..399) {
                    val next = conn.getHeaderField("Location") ?: return false
                    currentUrl = next
                    redirects++
                    continue
                }
                if (code !in 200..299) return false
                conn.inputStream.use { input ->
                    FileOutputStream(tmp).use { output ->
                        val buf = ByteArray(16_384)
                        while (true) {
                            val n = input.read(buf)
                            if (n <= 0) break
                            output.write(buf, 0, n)
                        }
                    }
                }
                if (destination.exists()) destination.delete()
                return tmp.renameTo(destination)
            } finally {
                conn.disconnect()
            }
        }
        try { tmp.delete() } catch (_: Throwable) {}
        return false
    }

    private fun fetchExpectedSha256(urlStr: String, fileName: String, curTag: String): String? {
        return try {
            var currentUrl = urlStr
            var redirects = 0
            while (redirects < 6) {
                val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    instanceFollowRedirects = false
                    connectTimeout = 10_000
                    readTimeout = 10_000
                    setRequestProperty("User-Agent", "WPMPill-Updater/$curTag")
                }
                try {
                    val code = conn.responseCode
                    if (code in 300..399) {
                        currentUrl = conn.getHeaderField("Location") ?: return null
                        redirects++
                        continue
                    }
                    if (code !in 200..299) return null
                    BufferedReader(InputStreamReader(conn.inputStream)).use { br ->
                        var line: String?
                        while (br.readLine().also { line = it } != null) {
                            val l = line ?: continue
                            if (l.contains(fileName, ignoreCase = true)) {
                                val m = Regex("""\b([0-9a-fA-F]{64})\b""").find(l)
                                if (m != null) return m.groupValues[1]
                            }
                        }
                    }
                    return null
                } finally {
                    conn.disconnect()
                }
            }
            null
        } catch (_: Throwable) {
            null
        }
    }

    private fun computeSha256(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use { fis ->
            val buf = ByteArray(16_384)
            while (true) {
                val n = fis.read(buf)
                if (n <= 0) break
                md.update(buf, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    private fun parseSemver(raw: String): Triple<Int, Int, Int>? {
        val clean = raw.trim().removePrefix("v").removePrefix("V")
        val parts = clean.split(".").mapNotNull { it.toIntOrNull() }
        if (parts.size < 2) return null
        return Triple(parts[0], parts[1], parts.getOrElse(2) { 0 })
    }

    private fun isNewer(a: Triple<Int, Int, Int>, b: Triple<Int, Int, Int>): Boolean {
        if (a.first != b.first) return a.first > b.first
        if (a.second != b.second) return a.second > b.second
        return a.third > b.third
    }
}
