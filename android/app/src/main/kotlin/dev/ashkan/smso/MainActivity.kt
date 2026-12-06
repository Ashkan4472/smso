package dev.ashkan.smso

import android.Manifest
import android.app.Service
import android.app.role.RoleManager
import android.content.BroadcastReceiver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.IBinder
import android.provider.ContactsContract
import android.provider.Settings
import android.provider.Telephony
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var roleResult: MethodChannel.Result? = null // separate so contacts/read requests cannot steal it

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "smso").setMethodCallHandler { call, result ->
            when (call.method) {
                "requestRead" ->
                    if (checkSelfPermission(Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED) result.success(true)
                    else { pending = result; requestPermissions(arrayOf(Manifest.permission.READ_SMS), REQ_PERM) }
                "contacts" ->
                    if (checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED) bg(result) { contacts() }
                    else { pending = result; requestPermissions(arrayOf(Manifest.permission.READ_CONTACTS), REQ_CONTACTS) }
                "isDefault" -> result.success(isDefault())
                "defaultInfo" -> result.success(diag())
                "requestDefault" ->
                    if (isDefault()) result.success(true)
                    else { roleResult = result; startActivityForResult(defaultSmsIntent(), REQ_ROLE) }
                "openDefaultApps" -> { startActivity(Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS)); result.success(null) }
                "filesDir" -> result.success(filesDir.absolutePath)
                "list" -> bg(result) { list() }
                "delete" -> bg(result) {
                    call.arguments<List<Number>>()!!.map { it.toLong() }.chunked(300).sumOf { ch ->
                        val n = contentResolver.delete(Telephony.Sms.CONTENT_URI,
                            "_id IN (${ch.joinToString(",") { "?" }})", ch.map { it.toString() }.toTypedArray())
                        if (n > 0) n else ch.sumOf { // fallback: one by one
                            contentResolver.delete(ContentUris.withAppendedId(Telephony.Sms.CONTENT_URI, it), null, null)
                        }
                    }
                }
                "restore" -> bg(result) {
                    call.arguments<List<Map<String, Any>>>()!!.count { m ->
                        contentResolver.insert(Telephony.Sms.CONTENT_URI, ContentValues().apply {
                            put("address", m["address"] as String)
                            put("body", m["body"] as String)
                            put("date", (m["date"] as Number).toLong())
                            put("type", (m["type"] as Number).toInt())
                            put("read", if (m["read"] == true) 1 else 0)
                        }) != null
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    // RoleManager is authoritative on Q+; getDefaultSmsPackage can lag or be wrong on some OEMs.
    private fun isDefault() =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
            getSystemService(RoleManager::class.java).isRoleHeld(RoleManager.ROLE_SMS)
        else Telephony.Sms.getDefaultSmsPackage(this) == packageName

    private fun diag() = "role=${if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) isDefault() else "n/a"}, " +
        "default=${Telephony.Sms.getDefaultSmsPackage(this)}"

    private fun defaultSmsIntent(): Intent =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
            getSystemService(RoleManager::class.java).createRequestRoleIntent(RoleManager.ROLE_SMS)
        else Intent(Telephony.Sms.Intents.ACTION_CHANGE_DEFAULT)
            .putExtra(Telephony.Sms.Intents.EXTRA_PACKAGE_NAME, packageName)

    private fun list(): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        contentResolver.query(
            Telephony.Sms.CONTENT_URI, arrayOf("_id", "address", "body", "date", "type", "read"),
            null, null, "date DESC"
        )?.use { c ->
            while (c.moveToNext()) out.add(mapOf(
                "id" to c.getLong(0), "address" to (c.getString(1) ?: ""), "body" to (c.getString(2) ?: ""),
                "date" to c.getLong(3), "type" to c.getInt(4), "read" to (c.getInt(5) == 1),
            ))
        }
        return out
    }

    private fun contacts(): Map<String, String> {
        val out = HashMap<String, String>()
        contentResolver.query(
            ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
            arrayOf(ContactsContract.CommonDataKinds.Phone.NUMBER, ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME),
            null, null, null
        )?.use { c ->
            while (c.moveToNext()) {
                val n = c.getString(0); val d = c.getString(1)
                if (n != null && d != null) out[n] = d
            }
        }
        return out
    }

    private fun bg(result: MethodChannel.Result, f: () -> Any?) = Thread {
        try { val v = f(); runOnUiThread { result.success(v) } }
        catch (e: Exception) { runOnUiThread { result.error("smso", e.message, null) } }
    }.start()

    override fun onRequestPermissionsResult(code: Int, perms: Array<out String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, perms, grants)
        val ok = grants.firstOrNull() == PackageManager.PERMISSION_GRANTED
        when (code) {
            REQ_PERM -> take()?.success(ok)
            REQ_CONTACTS -> take()?.let { r -> if (ok) bg(r) { contacts() } else r.success(emptyMap<String, String>()) }
        }
    }

    @Deprecated("startActivityForResult is enough for one role request")
    override fun onActivityResult(code: Int, res: Int, data: Intent?) {
        super.onActivityResult(code, res, data)
        if (code == REQ_ROLE) { roleResult?.success(res == RESULT_OK || isDefault()); roleResult = null }
    }

    private fun take() = pending.also { pending = null }

    companion object { const val REQ_PERM = 1; const val REQ_ROLE = 2; const val REQ_CONTACTS = 3 }
}

/** While SMSO is the default SMS app, nobody else stores incoming SMS: we must, or they are lost. */
class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent)
        if (parts.isNullOrEmpty()) return
        ctx.contentResolver.insert(Telephony.Sms.Inbox.CONTENT_URI, ContentValues().apply {
            put("address", parts[0].originatingAddress)
            put("body", parts.joinToString("") { it.messageBody ?: "" })
            put("date", System.currentTimeMillis())
            put("date_sent", parts[0].timestampMillis)
            put("read", 0)
            put("seen", 0)
        })
    }
}

// ponytail: MMS arriving while SMSO is default are not downloaded. Keep cleanup sessions short; see docs/decisions.md.
class MmsReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {}
}

/** Required component for the SMS role; quick-reply from the dialer is not supported. */
class RespondService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int { stopSelf(startId); return START_NOT_STICKY }
}
