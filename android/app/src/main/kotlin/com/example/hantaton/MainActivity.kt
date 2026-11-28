package com.example.hantaton

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val handler = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null
    private var listener: LocationListener? = null
    private val manager by lazy { getSystemService(Context.LOCATION_SERVICE) as LocationManager }
    private val timeout = Runnable { finishLocation(null, "Location unavailable") }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "surgut/location")
            .setMethodCallHandler { call, result ->
                if (call.method != "locate") { result.notImplemented(); return@setMethodCallHandler }
                if (pending != null) { result.error("busy", "Location request in progress", null); return@setMethodCallHandler }
                pending = result
                if (!hasPermission()) {
                    requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), 202)
                } else startLocation()
            }
    }
    private fun hasPermission() = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
        checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 202) { if (hasPermission()) startLocation() else finishLocation(null, "Permission denied") }
    }
    private fun startLocation() {
        try {
            val providers = manager.getProviders(true).filter { it == LocationManager.GPS_PROVIDER || it == LocationManager.NETWORK_PROVIDER }
            if (providers.isEmpty()) { finishLocation(null, "Location services disabled"); return }
            val last = providers.mapNotNull { manager.getLastKnownLocation(it) }.maxByOrNull { it.time }
            if (last != null && System.currentTimeMillis() - last.time < 60000) { finishLocation(last, null); return }
            val current = object : LocationListener {
                override fun onLocationChanged(location: Location) { finishLocation(location, null) }
                override fun onProviderEnabled(provider: String) {}
                override fun onProviderDisabled(provider: String) {}
                @Deprecated("Deprecated in Android") override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
            }
            listener = current
            handler.postDelayed(timeout, 15000)
            for (provider in providers) {
                try { manager.requestLocationUpdates(provider, 0L, 0f, current, Looper.getMainLooper()) } catch (_: SecurityException) {}
            }
        } catch (_: Exception) { finishLocation(null, "Location unavailable") }
    }
    private fun finishLocation(location: Location?, error: String?) {
        handler.removeCallbacks(timeout)
        listener?.let { manager.removeUpdates(it) }
        listener = null
        val result = pending ?: return
        pending = null
        if (location == null) result.error("geo", error ?: "Location unavailable", null)
        else result.success(listOf(location.latitude, location.longitude))
    }
    override fun onDestroy() { if (pending != null) finishLocation(null, "Location cancelled"); super.onDestroy() }
}
