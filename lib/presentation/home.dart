import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import '../data/location.dart';
import '../data/osm.dart';
import '../domain/network.dart';
import 'map.dart';
import 'style.dart';

const offline='Расчётное движение · не GPS';
const tabs=['Карта','Маршруты','Остановки'];
class Home extends StatefulWidget {
  const Home({super.key,required this.repository});
  final TransportRepository repository;
  @override State<Home> createState()=>_HomeState();
}
class _HomeState extends State<Home>{
  late Future<Network> future=widget.repository.load();
  final routeSearch=TextEditingController(),stopSearch=TextEditingController();
  final selectedLines=<String>{'26','32','37','47'};
  final recent=<Stop>[];
  int tab=0;
  bool splash=true,routeList=false,reverse=false;
  String? category;
  String stopFilter='';
  LatLng? nearby;
  Stop? selectedStop;
  Line? selectedLine;
  Vehicle? selectedVehicle;
  Timer? clock;
  Timer? timer;
  @override void initState(){
    super.initState();
    timer=Timer(const Duration(milliseconds:650),(){if(mounted)setState(()=>splash=false);});
    clock=Timer.periodic(const Duration(seconds:3),(_){if(mounted&&tab==0&&!splash)setState((){});});
    _initialLoad();
  }
  Network mergeNetwork(Network a,Network b){
    final stops=<String,Stop>{for(final st in [...a.stops,...b.stops])'${st.name}/${st.point.latitude}/${st.point.longitude}':st};
    final lines=<Line>[];
    for(final old in a.lines){
      final next=b.lines.firstWhere((l)=>l.number==old.number,orElse:()=>old);
      final dirs=<Direction>[...old.directions];
      for(final d in next.directions){
        final i=dirs.indexWhere((x)=>x.id==d.id||(x.timetable!=null&&identical(x.timetable,d.timetable)));
        if(i<0){dirs.add(d);}else if((dirs[i].approximate&&!d.approximate)||(dirs[i].partial&&!d.partial)){dirs[i]=d;}
      }
      lines.add(Line(old.number,old.category,old.title,schedules:old.schedules,directions:dirs));
    }
    return Network(stops.values.toList(),lines,b.sourceLabel);
  }
  Future<void> _initialLoad() async {
    try {
      final catalog=await future;
      debugPrint('[Transport] Каталог: ${catalog.stops.length} локальных остановок, ${catalog.lines.length} маршрутов');
      if(!mounted)return;
      final cached=await OsmRepository(catalog).cached();
      if(!mounted)return;
      if(cached!=null){
        _showNetwork(cached);
        debugPrint('[Transport] Кэш применён; проверяем отсутствующие схемы.');
        final missing=cached.lines.where((l)=>selectedLines.contains(l.number)).any((l)=>l.schedules.any((t)=>t.hasSchedule&&!l.directions.any((d)=>identical(d.timetable,t))));
        if(!missing){final count=activeVehicles(cached.lines.where((l)=>selectedLines.contains(l.number)),DateTime.now()).length;final message='Локальный кэш: ${cached.stops.length} остановок, все стартовые схемы загружены; активных рейсов: $count';debugPrint('[Transport] $message');return;}
      }
      await switchToOsm(cached??catalog);
    }catch(e,stack){debugPrint('[Transport] Ошибка загрузки: $e\n$stack');}
  }
  @override void dispose(){timer?.cancel();clock?.cancel();routeSearch.dispose();stopSearch.dispose();super.dispose();}
  void selectTab(int i){if(tab==i&&selectedStop==null&&selectedLine==null)return;FocusScope.of(context).unfocus();setState((){tab=i;selectedStop=null;selectedLine=null;selectedVehicle=null;});}
  void toggle(Line l){
    setState((){if(!selectedLines.remove(l.number))selectedLines.add(l.number);});
    if(selectedLines.contains(l.number)&&l.schedules.any((t)=>t.hasSchedule)&&l.directions.every((d)=>d.timetable==null)&&!fetchingOsm){
      future.then((n){if(mounted&&!fetchingOsm)switchToOsm(n,approximate:true);});
    }
  }
  bool allSelected(Iterable<Line> lines)=>lines.isNotEmpty&&lines.every((l)=>selectedLines.contains(l.number));
  void toggleAll(Iterable<Line> lines){
    setState((){if(allSelected(lines)){selectedLines.removeAll(lines.map((l)=>l.number));}else{selectedLines.addAll(lines.map((l)=>l.number));}});
    if(!fetchingOsm&&lines.any((l)=>selectedLines.contains(l.number)&&l.schedules.any((t)=>t.hasSchedule)&&l.directions.every((d)=>d.timetable==null))){
      future.then((n){if(mounted&&!fetchingOsm)switchToOsm(n,approximate:true);});
    }
  }
  void openStop(Stop s){FocusScope.of(context).unfocus();setState((){recent.removeWhere((x)=>x.name==s.name&&x.point==s.point);recent.insert(0,s);selectedStop=s;selectedLine=null;selectedVehicle=null;tab=0;});}
  void openLine(Line l){FocusScope.of(context).unfocus();setState((){selectedLines.add(l.number);selectedLine=l;selectedVehicle=null;selectedStop=null;reverse=false;tab=0;});}
  void openVehicle(Vehicle v){FocusScope.of(context).unfocus();setState((){selectedVehicle=v;selectedLine=v.line;selectedStop=null;reverse=false;tab=0;});}
  void closePanel()=>setState((){selectedStop=null;selectedLine=null;selectedVehicle=null;});
  bool fetchingOsm=false;
  Network? _shownNetwork;
  void _showNetwork(Network n){
    if(!mounted||identical(n,_shownNetwork))return;
    _shownNetwork=n;
    final next=Future<Network>.value(n);
    setState(() { future=next; });
  }
  Future<void> switchToOsm(Network n,{bool approximate=false}) async {
    if(fetchingOsm||!mounted)return;
    setState(()=>fetchingOsm=true);
    final repository=OsmRepository(n);
    var result=n;
    void update(Network value){
      final before=result.lines.fold<int>(0,(total,l)=>total+l.directions.where((d)=>d.timetable?.hasSchedule==true).length);
      result=mergeNetwork(result,value);_showNetwork(result);
      final after=result.lines.fold<int>(0,(total,l)=>total+l.directions.where((d)=>d.timetable?.hasSchedule==true).length);
      if(after>before){final count=activeVehicles(result.lines.where((l)=>selectedLines.contains(l.number)),DateTime.now()).length;repository.log('Дорожных направлений с расписанием: $after; активных выбранных автобусов: $count');}
    }
    Future<void> fetchRelations()async{
      try{final value=await repository.load();update(value);}catch(e){repository.error('Схемы: $e');}
    }
    try {
      // Relations and stops are independent. Never block the UI or OSRM on a slow relation request.
      final relationTask=approximate?Future<void>.value():fetchRelations();
      Future<void> fetchStops() async {
        try{final value=await repository.loadStops();update(value);}catch(e){repository.error('Остановки: $e');}
      }
      final stopsTask=approximate?Future<void>.value():fetchStops();
      // The cached stop coordinates are sufficient to begin routing now.
      // Never wait for an Overpass response before starting OSRM.
      final selection=Set<String>.of(selectedLines);
      final initialStopCount=result.stops.length;
      if(initialStopCount>0){
        repository.log('Начинаем построение по $initialStopCount локальным остановкам');
        update(await repository.completeMissing(result,selection,onProgress:update));
      }
      await stopsTask;
      await relationTask;
      if(!mounted)return;
      // Retry only when newly downloaded stops can improve the anchors,
      // or when the user selected another route during the first pass.
      final extra=Set<String>.of(selectedLines)..removeAll(selection);
      if(result.stops.length>initialStopCount){extra.addAll(selectedLines);}
      if(extra.isNotEmpty){
        update(await repository.completeMissing(result,extra,onProgress:update));
      }
      if(!mounted)return;
      final shapes=result.lines.where((l)=>selectedLines.contains(l.number)&&l.directions.any((d)=>d.timetable!=null)).length;
      final vehicles=activeVehicles(result.lines.where((l)=>selectedLines.contains(l.number)),DateTime.now()).length;
      final local=surgutTime(DateTime.now());
      final summary='Остановок: ${result.stops.length}; выбранных маршрутов со схемой: $shapes; активных рейсов: $vehicles; время Сургута: ${local.hour}:${local.minute.toString().padLeft(2,'0')}';
      repository.log(summary);if(vehicles==0){repository.log(shapes==0?'Автобусов нет: ни одной пригодной дорожной схемы.':'Автобусов нет: на загруженных участках сейчас нет активных рейсов по расписанию.');}
    }catch(e,stack){repository.error('$e\n$stack');}
    finally{if(mounted)setState(()=>fetchingOsm=false);}
  }
  String firstTime(List<String> values)=>values.isEmpty?'':values.first;
  String visibleArrival(String value)=>const {'—','–','-'}.contains(value.trim())?'':value;
  List<String> stopDepartures(Line line,Stop stop,DateTime now){
    final out=<String>{};
    for(final t in line.schedules){
      final available=line.directions.where((d)=>identical(d.timetable,t));
      final d=available.isEmpty?null:available.first;
      for(final (i,name) in t.stopNames.indexed){
        if(!OsmRepository.namesMatch(name,stop.name))continue;
        final idx=d?.stops.indexWhere((s)=>OsmRepository.namesMatch(s.name,name))??-1;
        if(d!=null&&idx>=0){out.addAll(d.departures(idx,now));}else{out.addAll(t.nextAt(i,now));}
      }
    }
    // 'today' precedes 'tomorrow', then later service dates.
    int rank(String x)=>x.startsWith('завтра')?1:x.contains('.')?2:0;
    return (out.toList()..sort((a,b)=>rank(a)!=rank(b)?rank(a).compareTo(rank(b)):a.compareTo(b))).take(3).toList();
  }
  String _stopTimesText(Line l,Stop s,DateTime now){final values=stopDepartures(l,s,now);return values.take(2).join('   ');}
  Future<void> filterNearby()async{
    if(stopFilter=='nearby'){setState(()=>stopFilter='');return;}
    try{final p=await locateDevice().timeout(const Duration(seconds:20));if(!mounted)return;if(p==null||p.length<2)throw StateError('Нет координат');setState((){nearby=LatLng(p[0],p[1]);stopFilter='nearby';});}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e is PlatformException?e.message??'Местоположение недоступно':'Местоположение недоступно')));}
  }
  Widget logoScreen()=>Scaffold(body:LayoutBuilder(builder:(context,c)=>Stack(children:[
    Align(alignment:const Alignment(0,-.24),child:Transform.scale(scale:scaleOf(context),child:const TransportLogo())),
    Align(alignment:const Alignment(0,.57),child:Text('УМНЫЙ\nТРАНСПОРТ',textAlign:TextAlign.center,style:TextStyle(color:const Color(0xff796093),fontWeight:FontWeight.w800,fontSize:36*scaleOf(context),height:1.02))),
  ])));
  LatLng mapCenter=const LatLng(61.253,73.41);
  double mapZoom=13.6,mapRotation=0;
  @override Widget build(BuildContext context){
    if(splash)return logoScreen();
    return Scaffold(extendBody:true,resizeToAvoidBottomInset:true,body:FutureBuilder<Network>(future:future,builder:(context,snapshot){
      if(snapshot.hasError)return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[const Text('Не удалось загрузить данные'),TextButton(onPressed:(){final next=widget.repository.load();setState(() { future=next; }); _initialLoad();},child:const Text('Повторить'))]));
      if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
      final n=snapshot.data!,panel=tab==0&&(selectedStop!=null||selectedLine!=null),s=scaleOf(context);
      final bottom=MediaQuery.paddingOf(context).bottom;
      final lines=n.lines.where((l)=>selectedLines.contains(l.number)).toList();
      final now=DateTime.now();
      final vehicles=tab==0?activeVehicles(lines,now):<Vehicle>[];
      Vehicle? current;
      for(final v in vehicles){if(v.id==selectedVehicle?.id){current=v;break;}}
      return Stack(children:[
        // Do not build or paint a hidden FlutterMap on list screens.
        Positioned.fill(child:tab==0?TransitMap(stops:n.stops,vehicles:vehicles,active:current,onStop:openStop,onVehicle:openVehicle,onBlank:closePanel,focus:selectedStop,panelOpen:panel,loading:fetchingOsm,hasShapes:lines.any((l)=>l.directions.any((d)=>d.timetable!=null)),initialCenter:mapCenter,initialZoom:mapZoom,initialRotation:mapRotation,onCamera:(center,zoom,rotation){mapCenter=center;mapZoom=zoom;mapRotation=rotation;}):tab==1?routes(n):stops(n)),
        if(!panel&&MediaQuery.viewInsetsOf(context).bottom==0)Positioned(left:21*s,right:21*s,bottom:bottom+21*s,child:bottomBar()),
        if(panel)Positioned(left:8*s,right:8*s,bottom:bottom+8*s,child:details(n,current,now)),
      ]);
    }));
  }
  Widget bottomBar(){final s=scaleOf(context);return Glass(radius:34*s,color:const Color(0xdffafafa),child:Padding(padding:EdgeInsets.all(4*s),child:Row(children:[for(var i=0;i<tabs.length;i++)Expanded(child:GestureDetector(behavior:HitTestBehavior.opaque,onTap:()=>selectTab(i),child:AnimatedContainer(duration:const Duration(milliseconds:160),height:54*s,decoration:BoxDecoration(color:tab==i?const Color(0xcfe0e0e2):Colors.transparent,borderRadius:BorderRadius.circular(30*s)),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[TransitIcon(['map','bus','stop'][i],size:27*s,color:tab==i?blue:ink),SizedBox(height:2*s),Text(tabs[i],style:TextStyle(color:tab==i?blue:ink,fontSize:10.5*s,fontWeight:tab==i?FontWeight.w600:FontWeight.w500))]))))])));}
  Widget largeHeader(String title, double s) => Padding(
    padding: EdgeInsets.fromLTRB(16*s, 15*s, 16*s, 9*s),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(title, style: TextStyle(fontSize: 34*s,
        fontWeight: FontWeight.w800, height: 1.12, color: ink,
        letterSpacing: -.7*s)),
    ),
  );
  Widget routes(Network n){final s=scaleOf(context),q=routeSearch.text.trim().toLowerCase();
    final lines=n.lines.where((l)=>q.isEmpty||OsmRepository.normalize(l.number).contains(OsmRepository.normalize(q))||l.title.toLowerCase().contains(q)||l.allStops.any((st)=>st.name.toLowerCase().contains(q))||l.schedules.any((t)=>t.stopNames.any((name)=>name.toLowerCase().contains(q)))).toList();
    final all=allSelected(n.lines);
    return SafeArea(bottom:false,child:Column(children:[
      Padding(padding:EdgeInsets.fromLTRB(16*s,8*s,16*s,0),child:Row(children:[
        Glass(radius:24*s,color:const Color(0xfffafafa),child:InkWell(onTap:()=>toggleAll(n.lines),child:Padding(padding:EdgeInsets.symmetric(horizontal:15*s,vertical:13*s),child:Text(all?'Очистить выбор':'Выбрать все',style:TextStyle(fontSize:15*s,color:ink))))),
        const Spacer(),
        Glass(radius:23*s,color:const Color(0xfffafafa),child:InkWell(onTap:()=>setState(()=>routeList=!routeList),child:Padding(padding:EdgeInsets.symmetric(horizontal:14*s,vertical:11*s),child:Icon(routeList?Icons.grid_view_rounded:Icons.format_list_bulleted_rounded,size:24*s,color:ink)))),
      ])),
      largeHeader('Маршруты',s),
      Padding(padding:EdgeInsets.symmetric(horizontal:16*s),child:SearchField(controller:routeSearch,hint:'Номер или остановка',onChanged:(_)=>setState((){}))),
      SizedBox(height:14*s),
      Padding(padding:EdgeInsets.symmetric(horizontal:16*s),child:Row(children:[
        Pill('Автобусы',color:red,background:const Color(0xffffe9e7),active:category=='Автобусы',onTap:()=>setState(()=>category=category=='Автобусы'?null:'Автобусы')),
        SizedBox(width:8*s),Pill('Маршрутные такси',color:const Color(0xffeab111),background:const Color(0xfffff6df),active:category=='Маршрутные такси',onTap:()=>setState(()=>category=category=='Маршрутные такси'?null:'Маршрутные такси')),
      ])),
      Expanded(child:ListView(padding:EdgeInsets.fromLTRB(16*s,17*s,16*s,100*s),children:[
        for(final cat in ['Автобусы','Маршрутные такси'])if(category==null||category==cat)routeGroup(cat,lines.where((l)=>l.category==cat).toList(),n.lines.where((l)=>l.category==cat).toList()),
        if(lines.isEmpty)Padding(padding:EdgeInsets.all(20*s),child:const Center(child:Text('Маршруты не найдены',style:TextStyle(color:muted)))),
      ])),
    ]));
  }
  Widget routeGroup(String cat,List<Line> visible,List<Line> all){final s=scaleOf(context),c=cat=='Автобусы'?red:yellow;return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Row(children:[Container(width:28*s,height:29*s,decoration:BoxDecoration(color:c,borderRadius:BorderRadius.circular(7*s)),alignment:Alignment.center,child:Text(cat=='Автобусы'?'А':'М',style:TextStyle(color:Colors.white,fontWeight:FontWeight.w700,fontSize:13*s))),SizedBox(width:9*s),Expanded(child:Text(cat,style:TextStyle(color:ink,fontSize:21*s,fontWeight:FontWeight.w700))),TinySwitch(value:allSelected(all),color:c,onTap:()=>toggleAll(all))]),
    SizedBox(height:12*s),
    if(routeList)for(final l in visible)GestureDetector(onTap:()=>toggle(l),onLongPress:()=>openLine(l),child:Container(padding:EdgeInsets.symmetric(vertical:9*s),decoration:const BoxDecoration(border:Border(bottom:BorderSide(color:rule,width:.8))),child:Row(children:[numberBox(l,44*s,36*s),SizedBox(width:12*s),Expanded(child:Text(l.title,style:TextStyle(fontSize:14*s))),IconButton(onPressed:()=>openLine(l),icon:const Icon(Icons.chevron_right,color:muted))])))
    else Padding(padding:EdgeInsets.symmetric(horizontal:9*s),child:GridView.builder(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),padding:EdgeInsets.zero,itemCount:visible.length,gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:6,crossAxisSpacing:7*s,mainAxisSpacing:7*s,childAspectRatio:.96),itemBuilder:(context,i)=>GestureDetector(onTap:()=>toggle(visible[i]),onLongPress:()=>openLine(visible[i]),child:Semantics(selected:selectedLines.contains(visible[i].number),button:true,label:'Маршрут ${visible[i].number}',child:numberBox(visible[i],null,null))))),
    SizedBox(height:15*s),const Divider(height:1,thickness:.8,color:rule),SizedBox(height:10*s),
  ]);}
  Widget numberBox(Line l,double? w,double? h){final s=scaleOf(context),active=selectedLines.contains(l.number),c=l.category=='Автобусы'?red:yellow;return AnimatedContainer(duration:const Duration(milliseconds:120),width:w,height:h,alignment:Alignment.center,decoration:BoxDecoration(color:active?c:pale,borderRadius:BorderRadius.circular(9*s),border:Border.all(color:active?c:const Color(0xffd0cfd3),width:1.4*s)),child:Text(l.number,style:TextStyle(color:active?Colors.white:muted,fontSize:(l.number.length>2?17:21)*s,fontWeight:FontWeight.w700)));}
  Network? _indexedNetwork;
  final _directionCache=<String,String>{};
  final _missingNames=<String>[];
  void _indexStops(Network n){
    if(identical(n,_indexedNetwork))return;
    _indexedNetwork=n;_directionCache.clear();_missingNames.clear();
    final localNames=<String>{for(final l in n.lines)for(final t in l.schedules)...t.stopNames};
    for(final name in localNames){
      if(!n.stops.any((st)=>OsmRepository.namesMatch(name,st.name)))_missingNames.add(name);
    }
    _missingNames.sort();
  }
  String direction(Network n,Stop s){
    _indexStops(n);
    return _directionCache.putIfAbsent(s.name,(){
      final names=n.lines.expand((l)=>l.schedules).where((t)=>t.stopNames.any((name)=>OsmRepository.namesMatch(name,s.name))).map((t)=>t.to).toSet().take(2).toList();
      return names.isEmpty?'':'в сторону ${names.join(', ')}';
    });
  }
  Widget stops(Network n){final s=scaleOf(context),q=stopSearch.text.trim().toLowerCase();
    _indexStops(n);
    final missingNames=stopFilter.isNotEmpty?<String>[]:_missingNames.where((name)=>name.toLowerCase().contains(q)).toList();
    final ordered=n.stops.where((st)=>st.name.toLowerCase().contains(q)).toList();
    if(stopFilter=='recent'){int index(Stop st)=>recent.indexWhere((x)=>x.name==st.name&&x.point==st.point);ordered.removeWhere((st)=>index(st)<0);ordered.sort((a,b)=>index(a).compareTo(index(b)));}
    else if(stopFilter=='nearby'&&nearby!=null){const d=Distance();ordered.sort((a,b)=>d(nearby!,a.point).compareTo(d(nearby!,b.point)));}
    else {const first=['Посёлок Звёздный','Больничный комплекс','Музыкальный колледж','Гидростроитель','Парк Нефтяников','Набережный проспект','Школа №15','Магазин Изумруд','Гостиница Обь'];int rank(Stop st){final i=first.indexOf(st.name);return i<0?first.length:i;}ordered.sort((a,b)=>rank(a).compareTo(rank(b)));}
    return SafeArea(bottom:false,child:Column(children:[
      SizedBox(height:53*s),
      largeHeader('Остановки',s),
      Padding(padding:EdgeInsets.symmetric(horizontal:16*s),child:SearchField(controller:stopSearch,hint:'Название остановки',onChanged:(_)=>setState((){}))),SizedBox(height:14*s),
      Padding(padding:EdgeInsets.symmetric(horizontal:16*s),child:Row(children:[Pill('Ближайшие',icon:Icons.near_me,color:stopFilter=='nearby'?Colors.white:ink,background:stopFilter=='nearby'?blue:pale,onTap:filterNearby),SizedBox(width:9*s),Pill('Недавние',icon:Icons.history,color:stopFilter=='recent'?Colors.white:ink,background:stopFilter=='recent'?blue:pale,onTap:()=>setState(()=>stopFilter=stopFilter=='recent'?'':'recent'))])),
      SizedBox(height:12*s),Expanded(child:ListView.builder(
        key:const PageStorageKey('stops-list'),
        padding:EdgeInsets.fromLTRB(16*s,3*s,16*s,100*s),
        itemCount:1+ordered.length+missingNames.length+(ordered.isEmpty&&missingNames.isEmpty?1:0),
        itemBuilder:(context,index){
          if(index==0)return Padding(padding:EdgeInsets.only(bottom:8*s),child:Row(children:[StopBadge(size:25*s),SizedBox(width:12*s),Expanded(child:Text('Автобусные остановки',style:TextStyle(fontSize:21*s,fontWeight:FontWeight.w700)))]));
          final i=index-1;
          if(i<ordered.length){final st=ordered[i];return GestureDetector(behavior:HitTestBehavior.opaque,onTap:()=>openStop(st),child:Row(children:[StopBadge(size:29*s),SizedBox(width:14*s),Expanded(child:Container(constraints:BoxConstraints(minHeight:54*s),padding:EdgeInsets.symmetric(vertical:7*s),decoration:const BoxDecoration(border:Border(bottom:BorderSide(color:rule,width:.7))),child:Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[Text(st.name,style:TextStyle(fontSize:16.5*s,color:ink),maxLines:1,overflow:TextOverflow.ellipsis),if(direction(n,st).isNotEmpty)Text(direction(n,st),style:TextStyle(fontSize:13*s,color:muted),maxLines:1,overflow:TextOverflow.ellipsis)])),Icon(Icons.chevron_right,color:const Color(0xffc6c6c8),size:18*s)])))]));}
          if(i-ordered.length<missingNames.length){final name=missingNames[i-ordered.length];return ListTile(contentPadding:EdgeInsets.zero,leading:StopBadge(size:29*s),title:Text(name,style:TextStyle(fontSize:16.5*s,color:ink)),subtitle:const Text('Координаты недоступны'),trailing:const Icon(Icons.chevron_right,color:muted),onTap:()=>showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:Text(name),content:SingleChildScrollView(child:Text([for(final l in n.lines)for(final t in l.schedules)for(final (i,x) in t.stopNames.indexed)if(OsmRepository.namesMatch(x,name))'№${l.number} → ${t.to}: ${t.nextAt(i,DateTime.now()).join(" · ")}', 'Время расчётное. Точное положение остановки недоступно.'].join('\n\n'))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Закрыть'))])));}
          return Padding(padding:EdgeInsets.all(20*s),child:Center(child:Text(stopFilter=='recent'?'Недавних остановок пока нет':fetchingOsm?'Остановки загружаются':'Остановки не найдены',style:const TextStyle(color:muted))));
        },
      )),
    ]));
  }
  Widget details(Network n,Vehicle? v,DateTime now){
    final s=scaleOf(context),stop=selectedStop;
    final line=selectedLine==null?null:n.lines.firstWhere((l)=>l.number==selectedLine!.number,orElse:()=>selectedLine!);
    final d=v?.direction??(line!=null&&line.directions.isNotEmpty?line.directions[reverse&&line.directions.length>1?1:0]:null);
    final schedule=d?.timetable??(line!=null&&line.schedules.isNotEmpty?line.schedules[reverse&&line.schedules.length>1?1:0]:null);
    final names=d?.stops.map((st)=>st.name).toList()??schedule?.stopNames??const <String>[];
    final related=stop==null?<Line>[]:n.lines.where((l)=>l.matchesStop(stop)||l.schedules.any((t)=>t.stopNames.any((name)=>OsmRepository.namesMatch(name,stop.name)))).toList();
    final caption=stop!=null?direction(n,stop):names.isNotEmpty?'${names.first} → ${names.last}':line?.title??'';
    final subtitle=v!=null?(v.direction.partial?'Расчётное движение · часть схемы':v.direction.approximate?'Расчётное движение · схема приближённая':offline):line!=null&&d==null?'Время промежуточных остановок приблизительное':offline;
    return Material(color:Colors.white,borderRadius:BorderRadius.circular(32*s),clipBehavior:Clip.antiAlias,elevation:4,child:ConstrainedBox(constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height*.40),child:Column(mainAxisSize:MainAxisSize.min,children:[
      ColoredBox(color:stop!=null?const Color(0xfff1eff8):const Color(0xfffff0ef),child:Column(children:[
        GestureDetector(onVerticalDragEnd:(drag){if((drag.primaryVelocity??0)>0)closePanel();},onTap:closePanel,child:SizedBox(height:15*s,width:double.infinity,child:Center(child:Container(width:57*s,height:4*s,decoration:BoxDecoration(color:const Color(0xffb4b2bb),borderRadius:BorderRadius.circular(4)))))),
        Padding(padding:EdgeInsets.fromLTRB(15*s,5*s,10*s,12*s),child:Row(children:[if(stop!=null)StopBadge(size:34*s)else numberBox(line!,53*s,35*s),SizedBox(width:12*s),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(stop?.name??'${line!.category=='Автобусы'?'Автобус':'Маршрутка'} № ${line!.number}',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:17*s,fontWeight:FontWeight.w700)),Text(caption,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:13.5*s,color:muted))])),IconButton(onPressed:closePanel,icon:Icon(Icons.close,color:muted,size:23*s),tooltip:'Закрыть')]))
      ])),
      Padding(padding:EdgeInsets.fromLTRB(15*s,5*s,15*s,0),child:Row(children:[Expanded(child:Text(stop!=null?'Маршрут':'Остановка',style:TextStyle(color:muted,fontSize:13*s))),if(v==null&&line!=null&&(line.directions.length>1||line.schedules.length>1))TextButton(onPressed:()=>setState(()=>reverse=!reverse),child:const Text('Обратно / туда')),Text(v!=null?'Прибытие':'Расчётное',style:TextStyle(color:muted,fontSize:13*s))])),
      Flexible(child:ListView(shrinkWrap:true,padding:EdgeInsets.symmetric(horizontal:15*s),children:[
        if(line!=null)for(final (i,name) in names.indexed)GestureDetector(onTap:d!=null?()=>openStop(d.stops[i]):null,child:Container(height:48*s,decoration:const BoxDecoration(border:Border(bottom:BorderSide(color:rule,width:.7))),child:Row(children:[Icon(Icons.circle,size:8*s,color:i==0?blue:const Color(0xffcccccf)),SizedBox(width:8*s),Expanded(child:Text(name,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:15*s,color:ink))),Text(visibleArrival(v!=null?v.eta(i,now):firstTime(d?.departures(i,now)??schedule?.nextAt(i,now)??const <String>[])),style:const TextStyle(color:muted))]))),
        if(line!=null&&d==null&&schedule!=null)Padding(padding:const EdgeInsets.all(12),child:Text(schedule.hasSchedule?'Отправления от ${schedule.from}: ${schedule.nextAt(0,now).join(' · ')}':'Расписание не предоставлено')),
        if(line!=null&&names.isEmpty)const Padding(padding:EdgeInsets.all(12),child:Text('Список остановок недоступен')),
        if(stop!=null)for(final l in related)GestureDetector(onTap:()=>openLine(l),child:Container(height:51*s,decoration:const BoxDecoration(border:Border(bottom:BorderSide(color:rule,width:.7))),child:Row(children:[Container(width:50*s,height:31*s,alignment:Alignment.center,decoration:BoxDecoration(color:l.category=='Автобусы'?red:yellow,borderRadius:BorderRadius.circular(7*s)),child:Text(l.number,style:TextStyle(color:Colors.white,fontWeight:FontWeight.w700,fontSize:16*s))),SizedBox(width:12*s),Expanded(child:Text(_stopTimesText(l,stop,now),style:TextStyle(fontSize:15*s,color:ink))),const Icon(Icons.chevron_right,color:muted)]))),
        if(stop!=null&&related.isEmpty)const Padding(padding:EdgeInsets.all(12),child:Text('Нет опубликованного расписания для этой остановки')),
      ])),
      Padding(padding:EdgeInsets.fromLTRB(12*s,7*s,12*s,8*s),child:Text(subtitle,textAlign:TextAlign.center,style:TextStyle(fontSize:11*s,color:muted))),
    ])));
  }
}
