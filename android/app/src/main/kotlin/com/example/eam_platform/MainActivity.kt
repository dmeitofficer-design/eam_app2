package com.example.eam_platform

import android.content.Intent
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Push bridge for lib/features/notifications/presentation/push_notifications.dart.
// Firebase starts itself from the google_* strings build.gradle.kts copies
// from .env; without them there is no FirebaseApp and "token" returns null.
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    // A tapped push opens the app with its data as extras: "link" is the route.
    private var pendingLink: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pendingLink = intent?.getStringExtra("link")
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "eam/push").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "token" -> {
                        if (FirebaseApp.getApps(this@MainActivity).isEmpty()) {
                            result.success(null)
                        } else {
                            FirebaseMessaging.getInstance().token
                                .addOnSuccessListener { result.success(it) }
                                .addOnFailureListener { result.error("fcm", it.message, null) }
                        }
                    }
                    "takeLink" -> {
                        result.success(pendingLink)
                        pendingLink = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra("link")?.let { channel?.invokeMethod("open", it) }
    }
}
