import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../domain/network.dart';
import '../data/location.dart';
import 'style.dart';

class TransitMap extends StatefulWidget {
  const TransitMap({super.key, required this.stops, required this.vehicles,
    required this.onStop, required this.onVehicle,
    required this.onBlank, required this.loading, required this.hasShapes, this.active,this.focus, this.panelOpen=false,required this.initialCenter,required this.initialZoom,required this.initialRotation,required this.onCamera});
  final List<Stop> stops;
  final List<Vehicle> vehicles;
  final Vehicle? active;
  final ValueChanged<Stop> onStop;
  final ValueChanged<Vehicle> onVehicle;
  final VoidCallback onBlank;
  final Stop? focus;
  final bool panelOpen, loading, hasShapes;
  final LatLng initialCenter;
  final double initialZoom,initialRotation;
  final void Function(LatLng,double,double) onCamera;
  @override State<TransitMap> createState()=>_TransitMapState();
}
class _TransitMapState extends State<TransitMap>{
  final controller=MapController();
  LatLng? location;
  bool failed=false, ready=false, locating=false;
  Widget? _stopLayer;
  Widget _buildStops()=>MarkerLayer(markers:[
    for(final stop in <Stop>{...widget.stops,if(widget.focus!=null)widget.focus!})Marker(point:stop.point,width:28,height:28,child:GestureDetector(onTap:()=>widget.onStop(stop),child:Center(child:StopBadge(size:widget.focus==stop?28:19)))),
  ]);
  @override void didUpdateWidget(covariant TransitMap oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!identical(widget.stops,oldWidget.stops)||widget.focus!=oldWidget.focus)_stopLayer=null;
    if(widget.focus!=null && widget.focus!=oldWidget.focus){
      WidgetsBinding.instance.addPostFrameCallback((_){if(mounted&&ready&&widget.focus!=null) controller.move(widget.focus!.point,15);});
    }
  }
  @override void dispose(){controller.dispose();super.dispose();}
  Future<void> locate() async {
    if(locating)return;
    setState(()=>locating=true);
    try{
      final p=await locateDevice().timeout(const Duration(seconds:20));
      if(!mounted)return;
      if(p==null||p.length<2)throw StateError('Нет координат');
      setState(()=>location=LatLng(p[0],p[1]));
      if(ready)controller.move(location!,15);
    }catch(e){
      if(mounted){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e is PlatformException ? e.message??'Местоположение недоступно' : 'Местоположение недоступно')));}
    }finally{if(mounted)setState(()=>locating=false);}
  }
  void zoom(double delta){if(ready)controller.move(controller.camera.center,(controller.camera.zoom+delta).clamp(10,19).toDouble());}
  Widget control(IconData icon,VoidCallback onTap,String tooltip,{double size=48,Color color=blue,double radius=16})=>Tooltip(message:tooltip,child:Glass(radius:radius,color:const Color(0xddece9e6),border:false,child:InkWell(onTap:onTap,child:SizedBox.square(dimension:size,child:Icon(icon,color:color,size:26)))));
  @override Widget build(BuildContext context){
    final s=scaleOf(context);
    final bottom=MediaQuery.paddingOf(context).bottom;
    final stopLayer=_stopLayer??=_buildStops();
    return Stack(children:[
      Positioned.fill(child:FlutterMap(mapController:controller,options:MapOptions(
        initialCenter:widget.initialCenter,initialZoom:widget.initialZoom,initialRotation:widget.initialRotation,minZoom:10,maxZoom:19,
        onPositionChanged:(camera,_)=>widget.onCamera(camera.center,camera.zoom,camera.rotation),
        onMapReady:(){ready=true;if(widget.focus!=null)controller.move(widget.focus!.point,15);},
        onTap:(_,__)=>widget.onBlank(),
      ),children:[
        TileLayer(urlTemplate:'https://tile.openstreetmap.org/{z}/{x}/{y}.png',userAgentPackageName:'ru.surgut.transport',maxNativeZoom:19,panBuffer:0,
          errorTileCallback:(_,error,___){if(!failed){failed=true;debugPrint('[Transport] Ошибка загрузки тайла карты: $error');}}),
        if(widget.active!=null)PolylineLayer(polylines:[Polyline(points:widget.active!.direction.shape.points,strokeWidth:4.8,color:const Color(0xff8c29d3),borderStrokeWidth:1.4,borderColor:Colors.white)]),
        stopLayer,
        MarkerLayer(markers:[
          for(final v in widget.vehicles)Marker(
            point:v.point,
            width:widget.active?.id==v.id?40:36,
            height:widget.active?.id==v.id?46:42,
            child:GestureDetector(
              behavior:HitTestBehavior.opaque,
              onTap:()=>widget.onVehicle(v),
              child:Center(
                child:BusPinBadge(
                  number:v.line.number,
                  color:v.line.category=='Автобусы'?red:yellow,
                  active:widget.active?.id==v.id,
                  size:widget.active?.id==v.id?35:31,
                ),
              ),
            ),
          ),
          if(location!=null)Marker(point:location!,width:24,height:24,child:Container(decoration:BoxDecoration(color:blue,shape:BoxShape.circle,border:Border.all(color:Colors.white,width:3)))),
        ]),
      ])),
      Positioned(right:16*s,top:MediaQuery.sizeOf(context).height*.42,child:Glass(radius:13*s,color:const Color(0xe5e9e6e3),border:false,child:Column(mainAxisSize:MainAxisSize.min,children:[
        InkWell(onTap:()=>zoom(1),child:SizedBox(width:46*s,height:46*s,child:Icon(Icons.add,color:blue,size:27*s))),
        Container(width:30*s,height:.6,color:const Color(0xffc9c6c4)),
        InkWell(onTap:()=>zoom(-1),child:SizedBox(width:46*s,height:46*s,child:Icon(Icons.remove,color:blue,size:27*s))),
      ]))),
      if(!widget.panelOpen)Positioned(right:16*s,bottom:bottom+95*s,child:Column(children:[
        control(locating?Icons.more_horiz:Icons.near_me_outlined,locate,'Моё местоположение',size:50*s,color:muted,radius:30*s),
      ])),
      Positioned(
        right:8*s,
        bottom:widget.panelOpen?MediaQuery.sizeOf(context).height*.40+bottom+10*s:bottom+3*s,
        child:Material(
          color:const Color(0xe6ffffff),
          borderRadius:BorderRadius.circular(5),
          clipBehavior:Clip.antiAlias,
          child:InkWell(
            onTap:()=>showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
              title:const Text('© OpenStreetMap'),
              content:const SelectableText('Картографические данные OpenStreetMap распространяются по лицензии ODbL.\n\nhttps://www.openstreetmap.org/copyright'),
              actions:[
                TextButton(onPressed:()async {
                  await Clipboard.setData(const ClipboardData(text:'https://www.openstreetmap.org/copyright'));
                  if(ctx.mounted)Navigator.pop(ctx);
                },child:const Text('Копировать ссылку')),
                TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Закрыть')),
              ],
            )),
            child:const Padding(
              padding:EdgeInsets.symmetric(horizontal:5,vertical:2),
              child:Text('© OpenStreetMap',style:TextStyle(fontSize:11,color:Colors.black87)),
            ),
          ),
        ),
      ),
    ]);
  }
}
