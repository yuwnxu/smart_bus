import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/network.dart';

const _distance = Distance();
double metres(LatLng a,LatLng b)=>_distance.as(LengthUnit.Meter,a,b);

class OsmRepository implements TransportRepository {
  final Network catalog;
  OsmRepository(this.catalog,{this.onLog});
  final void Function(String)? onLog;
  void log(String message){
    final line='[${DateTime.now().toIso8601String().substring(11,19)}] $message';
    debugPrint('[Transport] $line');
    onLog?.call(line);
  }
  void error(String message){errors.add(message);log('ОШИБКА: $message');}
  static String normalize(String s)=>s.trim().toUpperCase().replaceAll('A','А');
  static const cacheKey='surgut_osm_v4';
  static const legacyCacheKey='surgut_osm_v3';
  static const bounds='61.17,73.25,61.35,73.57';
  static const stopQuery='[out:json][timeout:20];(node["highway"="bus_stop"]($bounds);node["public_transport"~"^(platform|stop_position)\$"]["name"]($bounds);way["public_transport"="platform"]["name"]($bounds););out center;';
  static const query='''[out:json][timeout:25];
relation["type"="route"]["route"="bus"]["ref"~"^(18|26|32|37|45|47|61|68|115)\$"](61.17,73.25,61.35,73.57)->.routes;
(.routes;node(r.routes);way(r.routes););out geom;''';
  static const hosts=['overpass-api.de','overpass.kumi.systems','overpass.private.coffee'];
  final List<String> errors=[];
  static String mergeRaw(Iterable<String> documents){
    final elements=<String,Map>{};
    for(final raw in documents){
      try{for(final item in (jsonDecode(raw)['elements'] as List).cast<Map>()){
        final key="${item['type']}/${item['id']}";
        elements[key]={...?elements[key],...item};
      }}catch(_){}
    }
    return jsonEncode({'elements':elements.values.toList()});
  }
  Future<String?> _fetch(String q,String label) async {
    for(final host in hosts){
      try{
        final watch=Stopwatch()..start();log('$label → $host');
        final res=await http.get(Uri.https(host,'/api/interpreter',{'data':q})).timeout(const Duration(seconds:10));
        log('$label: HTTP ${res.statusCode}, ${watch.elapsedMilliseconds} мс, ${res.bodyBytes.length} байт');
        if(res.statusCode!=200){error('$label $host: HTTP ${res.statusCode}');continue;}
        final body=utf8.decode(res.bodyBytes);
        final data=jsonDecode(body) as Map;
        if(data['elements'] is! List||(data['elements'] as List).isEmpty){error('$label $host: пустой ответ');continue;}
        if(data['remark']!=null){error('$label $host: ${data['remark']}');}
        return body;
      }catch(e){error('$label $host: $e');}
    }
    return null;
  }
  Future<String>? _rawFuture;
  String? _latestRaw;
  Future<String> _localRaw() => _rawFuture??=_readRaw();
  Future<String> _readRaw() async {
    final sources=<String>[];
    try{sources.add(await rootBundle.loadString('assets/osm_snapshot.json'));}catch(_){}
    try{final p=await SharedPreferences.getInstance();for(final key in [legacyCacheKey,cacheKey]){final raw=p.getString(key);if(raw!=null)sources.add(raw);}}catch(_){}
    final raw=mergeRaw(sources); _latestRaw=raw;return raw;
  }
  Future<void> _save(String raw) async {try{await (await SharedPreferences.getInstance()).setString(cacheKey,_latestRaw??raw);}catch(e){error('Кэш остановок: $e');}}
  Future<Network?> cached() async {
    try{final n=parse(await _localRaw());final restored=await restoreRoads(n);log('Кэш: ${restored.stops.length} остановок, ${restored.lines.fold<int>(0,(sum,l)=>sum+l.directions.length)} направлений');return restored.stops.isEmpty?null:restored;}catch(e){error('Чтение кэша: $e');return null;}
  }
  Future<Network> loadStops() async {
    final local=await _localRaw();
    final raw=await _fetch(stopQuery,'Остановки');
    final merged=mergeRaw([_latestRaw??local,if(raw!=null)raw]);
    _latestRaw=merged;
    final n=parse(merged);
    if(n.stops.isEmpty)throw StateError(errors.isEmpty?'Нет координат остановок':errors.join('\n'));
    await _save(merged);
    final result=await restoreRoads(n);
    log('OSM: ${result.stops.length} остановок, ${result.lines.fold<int>(0,(sum,l)=>sum+l.directions.length)} направлений');
    return result;
  }
  @override Future<Network> load() async {
    final local=await _localRaw();
    final raw=await _fetch(query,'Маршруты');
    final merged=mergeRaw([_latestRaw??local,if(raw!=null)raw]);
    _latestRaw=merged;
    final n=parse(merged);
    if(n.stops.isEmpty)throw StateError(errors.isEmpty?'Нет данных схем':errors.join('\n'));
    await _save(merged);
    final result=await restoreRoads(n);
    log('OSM: ${result.stops.length} остановок, ${result.lines.fold<int>(0,(sum,l)=>sum+l.directions.length)} направлений');
    return result;
  }
  static const roadCacheKey='surgut_osrm_v1';
  String _roadKey(Line l,Timetable t)=>'${l.number}/${l.schedules.indexOf(t)}/${t.stopNames.join("|")}';
  Future<Map<String,dynamic>> _roadCache() async {
    final map=<String,dynamic>{};
    try{final raw=await rootBundle.loadString('assets/road_snapshot.json');map.addAll(Map<String,dynamic>.from(jsonDecode(raw) as Map));}catch(_){}
    try{final raw=(await SharedPreferences.getInstance()).getString(roadCacheKey);if(raw!=null)map.addAll(Map<String,dynamic>.from(jsonDecode(raw) as Map));}catch(_){}
    return map;
  }
  Future<Network> restoreRoads(Network n) async {
    final saved=await _roadCache();
    final lines=<Line>[];
    for(final l in n.lines){
      final dirs=List<Direction>.of(l.directions);
      for(final t in l.schedules){
        if(dirs.any((d)=>identical(d.timetable,t)))continue;
        final value=saved[_roadKey(l,t)];
        if(value is! Map)continue;
        try{
          final points=_points(value['points']);
          final stops=[for(final st in value['stops'] as List)Stop(st['name'] as String,LatLng((st['lat'] as num).toDouble(),(st['lon'] as num).toDouble()))];
          if(points.length<2||stops.length<2)continue;
          final delay=(value['startDelay'] as num?)?.toInt()??0;
          final partial=value['partial']==true||stops.length!=t.stopNames.length;
          final d=Direction('road-${l.number}-${l.schedules.indexOf(t)}',stops,PathShape(points),t,approximate:true,startDelay:delay,partial:partial);
          if(stops.indexed.any((p)=>metres(p.$2.point,d.shape.at(d.stopDistances[p.$1]))>200))continue;
          // Reuse stop identities from the map when available.
          final canonical=[for(final st in stops)n.stops.firstWhere((x)=>x.name==st.name&&_same(x.point,st.point),orElse:()=>st)];
          dirs.add(Direction(d.id,canonical,d.shape,t,approximate:true,startDelay:delay,partial:partial));
        }catch(_){}
      }
      lines.add(Line(l.number,l.category,l.title,schedules:l.schedules,directions:dirs));
    }
    final stops=<Stop>[...n.stops];
    for(final st in lines.expand((l)=>l.allStops)){if(!stops.any((x)=>x.name==st.name&&_same(x.point,st.point)))stops.add(st);}
    return Network(stops,lines,n.sourceLabel);
  }
  static List<LatLng> _points(dynamic raw){
    if(raw is! List)return const [];
    return [for(final p in raw)if(p is Map&&p['lat'] is num&&p['lon'] is num)LatLng((p['lat'] as num).toDouble(),(p['lon'] as num).toDouble())];
  }
  static bool _same(LatLng a,LatLng b)=>a.latitude==b.latitude&&a.longitude==b.longitude;
  static List<LatLng>? joinWays(List<List<LatLng>> parts,LatLng start){
    if(parts.isEmpty)return null;
    // Try both directions of the first member. Never insert a straight gap.
    List<LatLng>? attempt(bool reverse){
      final path=reverse?parts.first.reversed.toList():List<LatLng>.of(parts.first);
      for(final part in parts.skip(1)){
        if(_same(path.last,part.first)){path.addAll(part.skip(1));}
        else if(_same(path.last,part.last)){path.addAll(part.reversed.skip(1));}
        else{return null;}
      }
      return path;
    }
    final a=attempt(false),b=attempt(true);
    if(a==null)return b;
    if(b==null)return a;
    return metres(a.first,start)<=metres(b.first,start)?a:b;
  }
  static final _nameKeys=<String,String>{};
  static final _numberKeys=<String,String>{};
  static final _digits=RegExp(r'\d+');
  static String _key(String name)=>_nameKeys.putIfAbsent(name,()=>_normalizeKey(name));
  static String _normalizeKey(String name){
    var s=normalizeName(name.replaceAll(RegExp(r'(^|\s)ул\.?(?=\s|$)',caseSensitive:false),' ')).replaceAllMapped(RegExp(r'(\d+)(й|ый|ой|ий)'),(m)=>m[1]!)
      .replaceAll('железнодорожныйвокзал','ждвокзал').replaceAll('ул.','').replaceAll('улица','')
      .replaceAll('проспект','').replaceAll('просп','').replaceAll('микрорайон','мкр')
      .replaceAll('поселок','пос').replaceAll('потребованию','').replaceAll('торговоразвлекательныйцентр','трц')
      .replaceAll('жилойкомплекс','жк').replaceAll('имени','').replaceAll('медицинскоеучилище','медучилище')
      .replaceAll('трансагентство','трансагенство').replaceAll('кинотеатр','').replaceAll('магазин','');
    const aliases={'речнойвокзал':'речнойпорт','снежный':'посснежный','взлетный':'посвзлетный',
      'больничныйкомплекс':'больничныйкомплекс','ждстанция':'ждвокзал','паркзасаймой':'засаймой'};
    return aliases[s]??s;
  }
  static bool namesMatch(String a,String b){
    final x=_key(a),y=_key(b);
    if(x.isEmpty||y.isEmpty)return false;
    // Never conflate distinct numbered schools or microdistricts.
    if(x==y)return true;
    final nx=_numberKeys.putIfAbsent(x,()=>_digits.allMatches(x).map((m)=>m[0]).join(',')),ny=_numberKeys.putIfAbsent(y,()=>_digits.allMatches(y).map((m)=>m[0]).join(','));
    if(nx.isNotEmpty&&ny.isNotEmpty&&nx!=ny)return false;
    return x==y||(x.length>=6&&y.length>=6&&(x.contains(y)||y.contains(x)));
  }
  static Timetable? matchingTable(Line l,List<Stop> stops){
    if(stops.length<2)return null;
    for(final t in l.schedules){if(namesMatch(t.from,stops.first.name)&&namesMatch(t.to,stops.last.name))return t;}
    // A relation can use different terminal names. Compare ordered stop sequences.
    Timetable? best; var score=0;
    for(final t in l.schedules){
      var cursor=0,count=0;
      for(final st in stops){
        for(var i=cursor;i<t.stopNames.length;i++){
          if(namesMatch(st.name,t.stopNames[i])){count++;cursor=i+1;break;}
        }
      }
      if(count>score&&count>=3&&count>=stops.length*.5){best=t;score=count;}
    }
    return best;
  }
  Network parse(String raw){
    final elements=(jsonDecode(raw)['elements'] as List).cast<Map>();
    final byId=<String,Map>{for(final e in elements)'${e['type']}/${e['id']}':e};
    final stopById=<String,Stop>{};
    for(final e in elements){
      if(e['type']!='node'&&e['type']!='way')continue;
      final tags=e['tags'] as Map?;
      final name=(tags?['name:ru']??tags?['name'])?.toString().trim();
      if(name==null||name.isEmpty)continue;
      final isStop=tags?['highway']=='bus_stop'||tags?['public_transport']=='platform'||tags?['public_transport']=='stop_position';
      if(!isStop)continue;
      LatLng? p;
      if(e['lat'] is num&&e['lon'] is num){p=LatLng((e['lat'] as num).toDouble(),(e['lon'] as num).toDouble());}
      else if(e['center'] is Map){final c=e['center'] as Map;if(c['lat'] is num&&c['lon'] is num)p=LatLng((c['lat'] as num).toDouble(),(c['lon'] as num).toDouble());}
      else{final pts=_points(e['geometry']);if(pts.isNotEmpty)p=pts[pts.length~/2];}
      if(p!=null)stopById['${e['type']}/${e['id']}']=Stop(name,p);
    }
    final known={for(final l in catalog.lines)normalize(l.number):l};
    final grouped=<String,List<Direction>>{};
    for(final e in elements){
      if(e['type']!='relation')continue;
      final tags=e['tags'] as Map?;
      final ref=normalize(tags?['ref']?.toString()??'');
      final line=known[ref];if(line==null)continue;
      final members=e['members'] as List? ?? const [];
      final platforms=<Stop>[],positions=<Stop>[],parts=<List<LatLng>>[];
      for(final rawMember in members){
        final m=rawMember as Map;
        final role=m['role']?.toString()??'',type=m['type'],id='$type/${m['ref']}';
        if(role.startsWith('platform')||role.startsWith('stop')){
          final stop=stopById[id];if(stop!=null){final list=role.startsWith('platform')?platforms:positions;if(list.isEmpty||list.last!=stop)list.add(stop);}
          continue;
        }
        if(type!='way')continue;
        final way=byId[id],wayTags=way?['tags'] as Map?;
        // Only actual OSM highway ways, no platform/building outlines.
        if(wayTags?['highway']==null||['footway','path','steps','cycleway','pedestrian','construction','proposed'].contains(wayTags?['highway']))continue;
        final p=_points(m['geometry']??way?['geometry']);if(p.length>1)parts.add(p);
      }
      final stops=platforms.length>=positions.length?platforms:positions;
      if(stops.length<2){log('№$ref OSM: менее двух остановок в отношении ${e['id']}');continue;}
      final points=joinWays(parts,stops.first.point);
      if(points==null||points.length<2||metres(points.first,stops.first.point)>400||metres(points.last,stops.last.point)>400){log('№$ref OSM: разрыв/несовпадение дорожных участков ${e['id']}');continue;}
      final shape=PathShape(points);
      final table=matchingTable(line,stops);
      final direction=Direction(e['id'].toString(),stops,shape,table);
      // Reject mismatched stop sequence, not just disconnected road segments.
      if(stops.indexed.any((pair)=>metres(pair.$2.point,shape.at(direction.stopDistances[pair.$1]))>400)){log('№$ref OSM: порядок остановок не совпадает');continue;}
      log('№$ref OSM: ${shape.points.length} точек, расписание ${table==null?'не сопоставлено':'сопоставлено'}');
      final group=grouped.putIfAbsent(ref,()=>[]);
      if(group.any((d)=>d.timetable!=null&&identical(d.timetable,table)))continue;
      group.add(direction);
    }
    final lines=[for(final l in catalog.lines)Line(l.number,l.category,l.title,schedules:l.schedules,directions:grouped[normalize(l.number)]??const [])];
    return Network([...catalog.stops,...stopById.values],lines,catalog.sourceLabel.contains('OpenStreetMap')?catalog.sourceLabel:'${catalog.sourceLabel}; OpenStreetMap');
  }
  // Use published stop order and actual road routing. Missing names do not
  // prevent routing between the remaining matched anchors.
  Future<Network> completeMissing(Network network,Set<String> selected,{void Function(Network)? onProgress}) async {
    final lines=List<Line>.of(network.lines);
    final saved=await _roadCache();
    // Start with routes having complete coordinates (CSV route 47).
    final order=[for(var i=0;i<lines.length;i++)if(selected.contains(lines[i].number))i];
    order.sort((a,b){int rank(Line l)=>l.schedules.any((t)=>t.hasSchedule&&t.hasFullCoordinates)?0:1;return rank(lines[a]).compareTo(rank(lines[b]));});
    for(final li in order){
      await Future<void>.delayed(Duration.zero);
      final l=lines[li];
      if(!selected.contains(l.number)||!l.schedules.any((t)=>t.hasSchedule))continue;
      final dirs=List<Direction>.of(l.directions);
      for(final t in l.schedules){
        if(!t.hasSchedule||dirs.any((d)=>identical(d.timetable,t)))continue;
        final matched=t.hasFullCoordinates
          ? [for(final (i,st) in t.knownStops.indexed)(index:i,stop:st!)]
          : matchAnchors(t.stopNames,network.stops);
        final missing=t.stopNames.where((name)=>!network.stops.any((s)=>namesMatch(s.name,name))).toList();
        if(t.hasFullCoordinates)log('№${l.number}: координаты из локального CSV, поиск по названиям пропущен');
        log('№${l.number} ${t.from} → ${t.to}: ${matched.length}/${t.stopNames.length} опорных остановок; не найдены: ${missing.join(", ")}');
        if(matched.length<2){error('№${l.number}: недостаточно координат');continue;}
        final stops=matched.map((m)=>m.stop).toList();
        final delay=matched.first.index*120;
        final partial=matched.length!=t.stopNames.length;
        try{
          final d=await _routeRoad(l,t,stops,startDelay:delay,partial:partial);
          if(d==null){error('№${l.number}: дорожная схема недоступна (маркер не создаётся без дороги)');continue;}
          dirs.add(d);
          saved[_roadKey(l,t)]={'points':[for(final p in d.shape.points){'lat':p.latitude,'lon':p.longitude}],
            'stops':[for(final st in stops){'name':st.name,'lat':st.point.latitude,'lon':st.point.longitude}],
            'startDelay':delay,'partial':partial};
          try{await (await SharedPreferences.getInstance()).setString(roadCacheKey,jsonEncode(saved));}catch(e){error('Кэш дорожных схем: $e');}
          lines[li]=Line(l.number,l.category,l.title,schedules:l.schedules,directions:List.of(dirs));
          log('№${l.number}: схема готова, ${d.shape.points.length} точек, ${d.shape.length.round()} м${partial?' (частичная)':''}');
          onProgress?.call(Network(network.stops,List.of(lines),network.sourceLabel));
        }catch(e){error('№${l.number}: $e');}
        finally{await Future<void>.delayed(const Duration(milliseconds:1100));}
      }
    }
    return Network(network.stops,lines,network.sourceLabel);
  }
  static List<({int index,Stop stop})> matchAnchors(List<String> names,List<Stop> all){
    final indices=<int>[],options=<List<Stop>>[];
    for(var i=0;i<names.length;i++){
      final exact=all.where((s)=>_key(s.name)==_key(names[i])).toList();
      final matches=exact.isNotEmpty?exact:all.where((s)=>namesMatch(s.name,names[i])).toList();
      if(matches.isNotEmpty){indices.add(i);options.add(matches);}
    }
    if(indices.length<2)return [];
    // Split widely separated matches; route only the best supported section.
    var begin=0,bestStart=0,bestEnd=1;
    for(var i=1;i<=indices.length;i++){
      if(i==indices.length||indices[i]-indices[i-1]>5){
        if(i-begin>bestEnd-bestStart){bestStart=begin;bestEnd=i;}
        begin=i;
      }
    }
    final ix=indices.sublist(bestStart,bestEnd),opts=options.sublist(bestStart,bestEnd);
    if(ix.length<2)return [];
    var costs=List<double>.filled(opts.first.length,0);
    final previous=<List<int>>[];
    for(var i=1;i<opts.length;i++){
      final next=List<double>.filled(opts[i].length,double.infinity),back=List<int>.filled(opts[i].length,-1);
      for(var j=0;j<opts[i].length;j++)for(var k=0;k<opts[i-1].length;k++){
        final distance=metres(opts[i-1][k].point,opts[i][j].point);
        if(distance>9000)continue;
        final score=costs[k]+distance;
        if(score<next[j]){next[j]=score;back[j]=k;}
      }
      previous.add(back);costs=next;
    }
    var best=0;for(var i=1;i<costs.length;i++){if(costs[i]<costs[best])best=i;}
    if(!costs[best].isFinite)return [];
    final result=<({int index,Stop stop})>[(index:ix.last,stop:opts.last[best])];
    for(var i=previous.length-1;i>=0;i--){best=previous[i][best];if(best<0)return [];result.add((index:ix[i],stop:opts[i][best]));}
    return result.reversed.toList();
  }
  static List<Stop>? matchStops(List<String> names,List<Stop> all){
    final options=[for(final name in names)all.where((s)=>_key(s.name)==_key(name)).isNotEmpty?all.where((s)=>_key(s.name)==_key(name)).toList():all.where((s)=>namesMatch(s.name,name)).toList()];
    if(options.any((o)=>o.isEmpty))return null;
    // Choose a geographically coherent sequence among same-name platforms.
    var costs=List<double>.filled(options.first.length,0);
    final previous=<List<int>>[];
    for(var i=1;i<options.length;i++){
      final next=List<double>.filled(options[i].length,double.infinity),back=List<int>.filled(options[i].length,-1);
      for(var j=0;j<options[i].length;j++)for(var k=0;k<options[i-1].length;k++){
        final d=metres(options[i-1][k].point,options[i][j].point);
        if(d>9000)continue;
        final score=costs[k]+d;
        if(score<next[j]){next[j]=score;back[j]=k;}
      }
      previous.add(back);costs=next;
    }
    var best=0;for(var i=1;i<costs.length;i++){if(costs[i]<costs[best])best=i;}
    if(!costs[best].isFinite)return null;
    final result=<Stop>[options.last[best]];
    for(var i=previous.length-1;i>=0;i--){best=previous[i][best];if(best<0)return null;result.add(options[i][best]);}
    return result.reversed.toList();
  }
  Future<Direction?> _routeRoad(Line l,Timetable t,List<Stop> stops,{int startDelay=0,bool partial=false})async{
    final coords=stops.map((s)=>'${s.point.longitude.toStringAsFixed(6)},${s.point.latitude.toStringAsFixed(6)}').join(';');
    const servers=['https://routing.openstreetmap.de/routed-car','https://router.project-osrm.org'];
    for(final server in servers){
      try{
        final uri=Uri.parse('$server/route/v1/driving/$coords?overview=full&geometries=geojson&steps=false');
        final watch=Stopwatch()..start();log('№${l.number}: OSRM $server, ${stops.length} остановок');
        final res=await http.get(uri).timeout(const Duration(seconds:10));
        log('№${l.number}: HTTP ${res.statusCode}, ${watch.elapsedMilliseconds} мс');
        if(res.statusCode!=200){error('№${l.number}: HTTP ${res.statusCode}');continue;}
        final data=jsonDecode(res.body) as Map;
        if(data['code']!='Ok'){error('№${l.number}: ${data['code']} ${data['message']??''}');continue;}
        final waypoints=data['waypoints'] as List;
        if(waypoints.length!=stops.length||waypoints.any((w)=>(w['distance'] as num)>150)){error('№${l.number}: остановки слишком далеко от дороги');continue;}
        final route=(data['routes'] as List).first as Map;
        final pts=[for(final p in route['geometry']['coordinates'] as List)LatLng((p[1] as num).toDouble(),(p[0] as num).toDouble())];
        if(pts.length<2)continue;
        final shape=PathShape(pts);
        final d=Direction('road-${l.number}-${l.schedules.indexOf(t)}',stops,shape,t,approximate:true,startDelay:startDelay,partial:partial);
        if(stops.indexed.any((pair)=>metres(pair.$2.point,shape.at(d.stopDistances[pair.$1]))>200)){error('№${l.number}: остановки не совпали с дорожной схемой');continue;}
        return d;
      }catch(e){error('№${l.number}: $server: $e');}
      await Future<void>.delayed(const Duration(milliseconds:1100));
    }
    return null;
  }
}
