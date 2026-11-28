package com.example.hantaton

import android.Manifest
import android.content.pm.PackageManager
import android.location.*
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
 private var pending: MethodChannel.Result? = null
 private var listener: LocationListener? = null
 private val handler = Handler(Looper.getMainLooper())
 private val manager get() = getSystemService(LOCATION_SERVICE) as LocationManager
 override fun configureFlutterEngine(engine: FlutterEngine) {
 super.configureFlutterEngine(engine)
 MethodChannel(engine.dartExecutor.binaryMessenger,"surgut/location").setMethodCallHandler { call, result ->
 if(call.method != "locate") result.notImplemented()
 else if(pending != null) result.error("busy","Идёт поиск местоположения",null)
 else {
 pending=result
 if(!allowed()) requestPermissions(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION,Manifest.permission.ACCESS_FINE_LOCATION),42)
 else locate()
 }}
 }
 private fun allowed() = checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION)==PackageManager.PERMISSION_GRANTED
 override fun onRequestPermissionsResult(requestCode:Int,permissions:Array<out String>,grantResults:IntArray){
 super.onRequestPermissionsResult(requestCode,permissions,grantResults)
 if(requestCode==42){ if(allowed()) locate() else finishLocation(null,"Доступ к местоположению закрыт") }
 }
 private fun locate(){
 try {
 val providers=manager.getProviders(true).filter { it=="network" || (it=="gps" && checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)==PackageManager.PERMISSION_GRANTED) }
 if(providers.isEmpty()){finishLocation(null,"Включите геолокацию устройства");return}
 val callback=object: LocationListener{
 override fun onLocationChanged(location:Location){finishLocation(location,"")}
 override fun onProviderEnabled(provider:String){}
 override fun onProviderDisabled(provider:String){}
 @Deprecated("Legacy Android") override fun onStatusChanged(provider:String?,status:Int,extras:Bundle?){}
 }
 listener=callback
 providers.forEach { manager.requestLocationUpdates(it,0L,0f,callback,Looper.getMainLooper()) }
 handler.postDelayed({finishLocation(null,"Не удалось определить местоположение")},15000)
 }catch(e:RuntimeException){finishLocation(null,"Геолокация недоступна")}
 }
 private fun finishLocation(location:Location?,message:String){
 handler.removeCallbacksAndMessages(null)
 listener?.let { manager.removeUpdates(it) };listener=null
 if(location==null) pending?.error("location",message,null) else pending?.success(listOf(location.latitude,location.longitude))
 pending=null
 }
 override fun onDestroy(){finishLocation(null,"Поиск завершён");super.onDestroy()}
}
