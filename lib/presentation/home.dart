import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import '../data/location.dart';
import '../data/osm.dart';
import '../domain/network.dart';
import '../domain/vehicle_details.dart';
import 'map.dart';
import 'style.dart';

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
  VehicleDetailMode detailMode = VehicleDetailMode.normal;
  bool splash=true,routeList=false,reverse=false;
  String? category;
  String? stopCategory;
  String stopFilter='';
  LatLng? nearby;
  Stop? selectedStop;
  String? selectedStopName;
  Line? selectedLine;
  Vehicle? selectedVehicle;
  Timer? clock;
  Timer? timer;
  @override void initState(){
    super.initState();
    timer=Timer(const Duration(seconds:3),(){if(mounted)setState(()=>splash=false);});
    clock=Timer.periodic(const Duration(seconds:3),(_){if(mounted&&tab==0&&!splash)setState((){_attachTripIfAvailable(_shownNetwork);});});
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
  void selectTab(int i){if(tab==i&&selectedStopName==null&&selectedLine==null)return;FocusScope.of(context).unfocus();setState((){tab=i;selectedStop=null;selectedStopName=null;selectedLine=null;selectedVehicle=null;});}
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
  void openStop(Stop s){_lastForecastLog=null;debugPrint('[Transport] Открываем карточку остановки: ${s.name}');FocusScope.of(context).unfocus();setState((){recent.removeWhere((x)=>x.name==s.name&&x.point==s.point);recent.insert(0,s);stopCategory=null;selectedStop=s;selectedStopName=s.name;selectedLine=null;selectedVehicle=null;tab=0;});}
  // Stop cards must also work for timetable entries without coordinates.
  void openNamedStop(Network n, String name) {
    final matches = n.stops.where((st) => OsmRepository.namesMatch(st.name, name)).toList();
    if (matches.length == 1) {
      openStop(matches.single);
      return;
    }
    _lastForecastLog=null;
    // Multiple platforms or no known point: show the common stop forecasts,
    // without moving the map to an arbitrary or fabricated coordinate.
    debugPrint('[Transport] Открываем карточку остановки: $name');
    FocusScope.of(context).unfocus();
    setState(() {
      stopCategory = null;
      selectedStop = null;
      selectedStopName = name;
      selectedLine = null;
      selectedVehicle = null;
      tab = 0;
    });
  }
  Vehicle? _firstActiveTrip(Line line) {
    final trips = activeVehicles([line], DateTime.now());
    trips.sort((a, b) => a.departure.compareTo(b.departure));
    return trips.isEmpty ? null : trips.first;
  }
  void _attachTripIfAvailable(Network? n) {
    if (n == null || tab != 0 || selectedLine == null || selectedVehicle != null) return;
    final line = n.lines.firstWhere((l) => l.number == selectedLine!.number,
      orElse: () => selectedLine!);
    selectedVehicle = _firstActiveTrip(line);
    if (selectedVehicle != null) {
      debugPrint('[Transport] Маршрут ${line.number}: открыт активный рейс ${selectedVehicle!.id}');
    }
  }
  void openLine(Line l) {
    debugPrint('[Transport] Открываем маршрут ${l.number} из списка');
    FocusScope.of(context).unfocus();
    setState(() {
      selectedLines.add(l.number);
      selectedLine = l;
      selectedVehicle = _firstActiveTrip(l);
      selectedStop = null;
      selectedStopName = null;
      reverse = false;
      tab = 0;
    });
    debugPrint('[Transport] Маршрут ${l.number}: ${selectedVehicle == null ? 'нет активного рейса' : 'открыт активный рейс'}');
    // Selecting the arrow must also request a road shape, like selecting a tile.
    if (!fetchingOsm && l.schedules.any((t) => t.hasSchedule &&
        !l.directions.any((d) => identical(d.timetable, t)))) {
      future.then((n) {
        if (mounted && !fetchingOsm) switchToOsm(n, approximate: true);
      });
    }
  }
  void openVehicle(Vehicle v){FocusScope.of(context).unfocus();setState((){selectedVehicle=v;selectedLine=v.line;selectedStop=null;selectedStopName=null;reverse=false;tab=0;});}
  void closePanel()=>setState((){selectedStop=null;selectedStopName=null;selectedLine=null;selectedVehicle=null;});
  bool fetchingOsm=false;
  Network? _shownNetwork;
  void _showNetwork(Network n){
    if(!mounted||identical(n,_shownNetwork))return;
    _shownNetwork=n;
    final next=Future<Network>.value(n);
    setState(() { future=next; _attachTripIfAvailable(n); });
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
  static const _occupancyProvider = SimulatedVehicleDetailsProvider();

  // Both the map and stop forecasts use the same snapshot of active trips.
  // Do not manufacture arrival predictions from unmatched timetable stops.
  List<({int seconds, OccupancyLevel level, String tripId})> _stopForecasts(
      Line line, String stopName, DateTime now, List<Vehicle> activeTrips) {
    final arrivals = <({int seconds, OccupancyLevel level, String tripId})>[];
    final seen = <String>{};
    for (final vehicle in activeTrips) {
      if (vehicle.line.number != line.number || !seen.add(vehicle.id)) continue;
      // For circular routes, use the next visit to this stop, not an earlier
      // visit with the same name or a duplicate prediction for the same bus.
      for (final prediction in upcomingStops(vehicle, now)) {
        if (!OsmRepository.namesMatch(prediction.stop.name, stopName)) continue;
        final seconds = prediction.seconds.ceil();
        if (seconds > const Duration(hours: 2).inSeconds) break;
        final atStop = Vehicle(vehicle.line, vehicle.direction, vehicle.departure,
          vehicle.direction.stopSeconds[prediction.index]);
        arrivals.add((seconds: seconds,
          level: _occupancyProvider.detailsFor(atStop).level, tripId: vehicle.id));
        break;
      }
    }
    arrivals.sort((a, b) => a.seconds.compareTo(b.seconds));
    return arrivals.take(2).toList();
  }

  String? _lastFleetLog;
  String? _lastForecastLog;

  void _logFleet(List<Vehicle> visible, List<Vehicle> all) {
    final counts = <String, int>{};
    for (final vehicle in visible) {
      counts.update(vehicle.line.number, (value) => value + 1, ifAbsent: () => 1);
    }
    final selected = selectedLines.toList()..sort();
    final message = 'На карте: ${visible.length} рейсов из ${all.length}; '
        '${selected.map((number) => "№$number: ${counts[number] ?? 0}").join(", ")}';
    if (_lastFleetLog != message) {
      _lastFleetLog = message;
      debugPrint('[Transport] $message');
    }
  }

  void _logStopForecasts(String? name, List<Line> related, DateTime now,
      List<Vehicle> visible, List<Vehicle> all) {
    if (name == null) {
      _lastForecastLog = null;
      return;
    }
    final reports = <String>[];
    for (final line in related) {
      final predictions = _stopForecasts(line, name, now, visible);
      final hidden = !selectedLines.contains(line.number) &&
          _stopForecasts(line, name, now, all).isNotEmpty;
      final info = hidden ? 'скрыт фильтром' : predictions.isEmpty
          ? 'нет активного рейса с предстоящей остановкой на загруженной схеме'
          : predictions.map((prediction) => prediction.tripId).join(', ');
      reports.add('№${line.number}: $info');
    }
    final message = 'Прогнозы "$name": ${reports.join("; ")}';
    if (_lastForecastLog != message) {
      _lastForecastLog = message;
      debugPrint('[Transport] $message');
    }
  }

  String _relativeForecast(int seconds) => seconds <= 60 ? '< 1 мин' : '${(seconds / 60).ceil()} мин';

  // Time and occupancy share one compact pill; shrink content on narrow screens.
  Widget _forecastBadge(String label, bool first, double s,
      {bool taxi = false, OccupancyLevel? level}) => Container(
    padding: EdgeInsets.symmetric(horizontal: 7*s, vertical: 4*s),
    decoration: BoxDecoration(
      color: first ? (taxi ? const Color(0xfffff3d4) : const Color(0xffffe8e7)) : pale,
      borderRadius: BorderRadius.circular(5*s),
    ),
    child: FittedBox(fit: BoxFit.scaleDown, child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, maxLines: 1, style: TextStyle(fontSize: 13*s, height: 1.15,
          color: first ? ink : muted, fontWeight: FontWeight.w700)),
        if (level != null) ...[
          SizedBox(width: 6*s),
          OccupancyPeople(level, size: 12*s),
        ],
      ],
    )),
  );

  Widget _stopRouteRow(Line line, String stopName, DateTime now, double s,
      List<Vehicle> visible, List<Vehicle> all) {
    final times = _stopForecasts(line, stopName, now, visible);
    final hidden = !selectedLines.contains(line.number) &&
        _stopForecasts(line, stopName, now, all).isNotEmpty;
    final taxi = line.category != 'Автобусы';
    // This row describes arrivals at the selected stop. Do not replace the
    // stop sheet with a route sheet when the user taps its route number.
    return Container(height: 43*s,
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: rule, width: .7))),
        child: Row(children: [
          Container(width: 50*s, height: 30*s, alignment: Alignment.center,
            decoration: BoxDecoration(color: taxi ? yellow : red,
              borderRadius: BorderRadius.circular(6*s)),
            child: Text(line.number, style: TextStyle(color: Colors.white,
              fontWeight: FontWeight.w700, fontSize: 16*s))),
          SizedBox(width: 14*s),
          Expanded(child: Row(children: [
            if (times.isEmpty)
              Flexible(child: Text(hidden ? 'Скрыт на карте' : 'Нет данных', maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 13*s))),
            for (final (i, forecast) in times.indexed) ...[
              if (i > 0) SizedBox(width: 7*s),
              Flexible(child: _forecastBadge(_relativeForecast(forecast.seconds), i == 0, s,
                taxi: taxi, level: forecast.level)),
            ],
          ])),
        ]),
    );
  }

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
      final n=snapshot.data!,panel=tab==0&&(selectedStopName!=null||selectedLine!=null),s=scaleOf(context);
      final bottom=MediaQuery.paddingOf(context).bottom;
      final lines=n.lines.where((l)=>selectedLines.contains(l.number)).toList();
      final now=DateTime.now();
      final allTrips=tab==0?activeVehicles(n.lines,now):<Vehicle>[];
      final vehicles=allTrips.where((v)=>selectedLines.contains(v.line.number)).toList();
      if(tab==0) _logFleet(vehicles,allTrips);
      Vehicle? current;
      for(final v in vehicles){if(v.id==selectedVehicle?.id){current=v;break;}}
      return Stack(children:[
        // Do not build or paint a hidden FlutterMap on list screens.
        Positioned.fill(child:tab==0?TransitMap(stops:n.stops,vehicles:vehicles,active:current,detailMode:detailMode,onCycleDetails:(){setState(() { detailMode=detailMode.next; });},onStop:openStop,onVehicle:openVehicle,onBlank:closePanel,focus:selectedStop,panelOpen:panel,loading:fetchingOsm,hasShapes:lines.any((l)=>l.directions.any((d)=>d.timetable!=null)),initialCenter:mapCenter,initialZoom:mapZoom,initialRotation:mapRotation,onCamera:(center,zoom,rotation){mapCenter=center;mapZoom=zoom;mapRotation=rotation;}):tab==1?routes(n):stops(n)),
        if(!panel&&MediaQuery.viewInsetsOf(context).bottom==0)Positioned(left:21*s,right:21*s,bottom:bottom+21*s,child:bottomBar()),
        if(panel)Positioned(left:8*s,right:8*s,bottom:bottom+8*s,child:details(n,current,now,vehicles,allTrips)),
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
    final matchedStops = <String, String>{};
    final normalizedQuery = normalizeName(q);
    final routeNumberQuery = RegExp(r'^\d{1,3}[а-яa-z]?$').hasMatch(normalizedQuery);
    // Search by a stop name and search by a route number are distinct modes.
    // In stop mode, do not offer route tiles that open the wrong sheet.
    if (normalizedQuery.isNotEmpty && !routeNumberQuery) {
      for (final name in <String>[
        ...n.stops.map((st) => st.name),
        for (final l in n.lines) ...l.schedules.expand((t) => t.stopNames),
        for (final l in n.lines) ...l.allStops.map((st) => st.name),
      ]) {
        if (normalizeName(name).contains(normalizedQuery)) {
          matchedStops.putIfAbsent(normalizeName(name), () => name);
        }
      }
    }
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
        if (matchedStops.isNotEmpty) ...[
          Padding(padding: EdgeInsets.only(bottom: 6*s), child: Text('Остановки',
            style: TextStyle(fontSize: 21*s, fontWeight: FontWeight.w700, color: ink))),
          for (final name in matchedStops.values)
            _routeSearchStop(n, name, s),
          SizedBox(height: 15*s),
        ] else ...[
          for(final cat in ['Автобусы','Маршрутные такси'])if(category==null||category==cat)routeGroup(cat,lines.where((l)=>l.category==cat).toList(),n.lines.where((l)=>l.category==cat).toList()),
        ],
        if(lines.isEmpty&&matchedStops.isEmpty)Padding(padding:EdgeInsets.all(20*s),child:const Center(child:Text('Маршруты не найдены',style:TextStyle(color:muted)))),
      ])),
    ]));
  }
  Widget _routeSearchStop(Network n, String name, double s) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: StopBadge(size: 29*s),
    title: Text(name, style: TextStyle(fontSize: 16.5*s, color: ink)),
    trailing: Icon(Icons.chevron_right, color: muted, size: 18*s),
    onTap: () => openNamedStop(n, name),
  );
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
  String direction(Network n,Stop s) => directionForName(n,s.name);
  String directionForName(Network n,String stopName){
    _indexStops(n);
    return _directionCache.putIfAbsent(stopName,(){
      final names=n.lines.expand((l)=>l.schedules).where((t)=>t.stopNames.any((name)=>OsmRepository.namesMatch(name,stopName))).map((t)=>t.to).toSet().take(2).toList();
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
          if(i-ordered.length<missingNames.length){
            final name=missingNames[i-ordered.length];
            return _routeSearchStop(n,name,s);
          }
          return Padding(padding:EdgeInsets.all(20*s),child:Center(child:Text(stopFilter=='recent'?'Недавних остановок пока нет':fetchingOsm?'Остановки загружаются':'Остановки не найдены',style:const TextStyle(color:muted))));
        },
      )),
    ]));
  }
  Widget _forecastRow(Vehicle vehicle, UpcomingStop prediction,bool next,double s) =>
    GestureDetector(behavior:HitTestBehavior.opaque,onTap:()=>openStop(prediction.stop),
      child:Container(height:48*s,decoration:const BoxDecoration(
        border:Border(bottom:BorderSide(color:rule,width:.7))),child:Row(children:[
        Icon(Icons.circle,size:8*s,color:next?blue:const Color(0xffcccccf)),
        SizedBox(width:8*s),
        Expanded(child:Text(prediction.stop.name,maxLines:1,overflow:TextOverflow.ellipsis,
          style:TextStyle(fontSize:15*s,color:ink,fontWeight:next?FontWeight.w700:FontWeight.w400))),
        SizedBox(width:8*s),
        _forecastBadge(prediction.label, next, s,
          taxi: vehicle.line.category != 'Автобусы',
          level: _occupancyProvider.detailsFor(Vehicle(vehicle.line, vehicle.direction,
            vehicle.departure, vehicle.direction.stopSeconds[prediction.index])).level),
      ])));

  Widget details(Network n,Vehicle? v,DateTime now,List<Vehicle> visible,List<Vehicle> all){
    final s=scaleOf(context),stop=selectedStop;
    final stopName=selectedStopName;
    final line=selectedLine==null?null:n.lines.firstWhere((l)=>l.number==selectedLine!.number,orElse:()=>selectedLine!);
    final isVehicle=selectedVehicle!=null;
    final predictions=v==null?const <UpcomingStop>[]:upcomingStops(v,now);
    final d=(v??selectedVehicle)?.direction??(line!=null&&line.directions.isNotEmpty?line.directions[reverse&&line.directions.length>1?1:0]:null);
    final schedule=d?.timetable??(line!=null&&line.schedules.isNotEmpty?line.schedules[reverse&&line.schedules.length>1?1:0]:null);
    final names=schedule?.stopNames??d?.stops.map((st)=>st.name).toList()??const <String>[];
    final related=stopName==null?<Line>[]:n.lines.where((l)=>
      (stop!=null&&l.matchesStop(stop)) ||
      l.allStops.any((st)=>OsmRepository.namesMatch(st.name,stopName)) ||
      l.schedules.any((t)=>t.stopNames.any((name)=>OsmRepository.namesMatch(name,stopName)))).toList();
    _logStopForecasts(stopName, related, now, visible, all);
    final stopCategories = ['Автобусы', 'Маршрутные такси'].where((c) => related.any((l) => l.category == c)).toList();
    final shownRelated = related.where((l) => stopCategory == null || l.category == stopCategory).toList();
    final caption=stopName!=null?directionForName(n,stopName):isVehicle&&schedule!=null?'${schedule.from} → ${schedule.to}':names.isNotEmpty?'${names.first} → ${names.last}':line?.title??'';
    final forecastHelp=d?.partial==true?'Расчётный прогноз по части схемы, не GPS':d?.approximate==true?'Расчётный прогноз по приближённой схеме, не GPS':'Расчётный прогноз, не GPS';
    return Material(color:Colors.white,borderRadius:BorderRadius.circular(32*s),clipBehavior:Clip.antiAlias,elevation:4,child:ConstrainedBox(constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height*.40),child:Column(mainAxisSize:MainAxisSize.min,children:[
      ColoredBox(color:stopName!=null?const Color(0xfff1eff8):const Color(0xfffff0ef),child:Column(children:[
        GestureDetector(onVerticalDragEnd:(drag){if((drag.primaryVelocity??0)>0)closePanel();},onTap:closePanel,child:SizedBox(height:15*s,width:double.infinity,child:Center(child:Container(width:57*s,height:4*s,decoration:BoxDecoration(color:const Color(0xffb4b2bb),borderRadius:BorderRadius.circular(4)))))),
        Padding(padding:EdgeInsets.fromLTRB(15*s,5*s,10*s,12*s),child:Row(children:[if(stopName!=null)StopBadge(size:34*s)else numberBox(line!,53*s,35*s),SizedBox(width:12*s),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(stopName??'${line!.category=='Автобусы'?'Автобус':'Маршрутка'} № ${line!.number}',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:17*s,fontWeight:FontWeight.w700)),Text(caption,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:13.5*s,color:muted))])),IconButton(onPressed:closePanel,icon:Icon(Icons.close,color:muted,size:23*s),tooltip:'Закрыть')]))
      ])),
      if (stopName != null && stopCategories.isNotEmpty)
        Padding(padding: EdgeInsets.fromLTRB(15*s, 7*s, 15*s, 3*s),
          child: Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 7*s, children: [
            for (final c in stopCategories)
              Pill(c, color: c == 'Автобусы' ? red : const Color(0xffeab111),
                background: c == 'Автобусы' ? const Color(0xffffe9e7) : const Color(0xfffff6df),
                active: stopCategories.length > 1 && stopCategory == c,
                onTap: () => setState(() { stopCategory = stopCategory == c ? null : c; })),
          ]))),
      Padding(padding: EdgeInsets.fromLTRB(15*s, 5*s, 15*s, 0), child:
        stopName != null ? Row(children: [
          SizedBox(width: 64*s, child: Text('Маршрут', maxLines: 1,
            style: TextStyle(color: muted, fontSize: 12*s))),
          Expanded(child: Tooltip(message: 'Расчёт по расписанию, не GPS',
            child: Text('Прогнозы', style: TextStyle(color: muted, fontSize: 12*s)))),
        ]) : Row(children: [
          Expanded(child: Text('Остановка', style: TextStyle(color: muted, fontSize: 13*s))),
          if (!isVehicle && line != null && (line.directions.length > 1 || line.schedules.length > 1))
            TextButton(onPressed: () => setState(() => reverse = !reverse), child: const Text('Обратно / туда')),
          Tooltip(message: forecastHelp, child: Text('Прогноз', style: TextStyle(color: muted, fontSize: 13*s))),
        ])),
      Flexible(child:ListView(shrinkWrap:true,padding:EdgeInsets.symmetric(horizontal:15*s),children:[
        if(isVehicle) ...[
          if (v != null)
            for(final (i, prediction) in predictions.indexed)
              _forecastRow(v, prediction, i == 0, s),
          if(predictions.isEmpty)
            Padding(padding:EdgeInsets.all(15*s),child:Text(
              v==null?'Рейс завершён или больше недоступен':'Предстоящих остановок нет',
              style:const TextStyle(color:muted))),
        ],
        if (!isVehicle && line != null) ...[
          if (names.isNotEmpty)
            for (final name in names)
              GestureDetector(behavior: HitTestBehavior.opaque,
                onTap: () => openNamedStop(n, name),
                child: Container(height: 48*s,
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: rule, width: .7))),
                  child: Row(children: [
                    Icon(Icons.circle, size: 8*s, color: const Color(0xffcccccf)),
                    SizedBox(width: 8*s),
                    Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15*s, color: ink))),
                    SizedBox(width: 8*s),
                    Text('Нет данных', style: TextStyle(color: muted, fontSize: 13*s)),
                  ]))),
          if (names.isEmpty)
            Padding(padding: EdgeInsets.all(15*s), child: const Text(
              'Нет данных об остановках маршрута', style: TextStyle(color: muted))),
        ],
        if (stopName != null) for (final l in shownRelated) _stopRouteRow(l, stopName, now, s, visible, all),
        if(stopName!=null&&related.isEmpty)const Padding(padding:EdgeInsets.all(12),child:Text('Нет опубликованного расписания для этой остановки')),
      ])),
      SizedBox(height:8*s),
    ])));
  }
}
