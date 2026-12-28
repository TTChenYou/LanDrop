package com.landrop.lan_drop

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "landrop/android")
            .setMethodCallHandler { call, result ->
                if (call.method == "installedApk") {
                    result.success(installedApk())
                } else {
                    result.notImplemented()
                }
            }
    }

    /**
     * The package this app was installed from, so that other phones can get it
     * from the browser page. Installs from an app store may be split into parts
     * that do not work on another phone.
     */
    private fun installedApk(): String? =
        applicationInfo.sourceDir.takeIf { applicationInfo.splitSourceDirs.isNullOrEmpty() }
}
