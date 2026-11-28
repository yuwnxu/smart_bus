import 'package:latlong2/latlong.dart';
import 'dart:math' as math;

class Stop {
  final String name;
  final LatLng point;
  const Stop(this.name, this.point);
}

String normalizeName(String s) => s.toLowerCase().replaceAll('ё','е').replaceAll(RegExp(r'[^а-яa-z0-9]'), '');
DateTime surgutTime(DateTime t) => t.toUtc().add(const Duration(hours: 5));

String formatDeparture(DateTime time,DateTime local){
  final date=DateTime.utc(time.year,time.month,time.day),today=DateTime.utc(local.year,local.month,local.day);
  final days=date.difference(today).inDays;
  final clock='${time.hour.toString().padLeft(2,'0')}:${time.minute.toString().padLeft(2,'0')}';
  return days==0?clock:days==1?'завтра $clock':'${time.day}.${time.month.toString().padLeft(2,'0')} $clock';
}

class Timetable {
  final String from, to;
  final List<String> stopNames;
  final Map<String, List<int>> times;
  final List<Stop?> knownStops;
  const Timetable(this.from, this.to, this.stopNames, this.times, {this.knownStops=const []});
  bool get hasSchedule => times.values.any((v)=>v.isNotEmpty);
  bool get hasFullCoordinates => knownStops.length==stopNames.length && knownStops.length>=2 && knownStops.every((s)=>s!=null);
  factory Timetable.fromJson(Map s) {
    final names=List<String>.from(s['stops'] as List);
    final coords=s['coordinates'] as List? ?? const [];
    return Timetable(s['from'] as String,s['to'] as String,names,
      {for(final e in (s['times'] as Map).entries)e.key as String:List<int>.from(e.value as List)},
      knownStops:[for(var i=0;i<names.length;i++)
        if(i<coords.length && coords[i] is List && (coords[i] as List).length==2)
          Stop(names[i],LatLng((coords[i][0] as num).toDouble(),(coords[i][1] as num).toDouble())) else null]);
  }
  // Scheduled terminal departures + an explicitly estimated intermediate offset.
  List<String> nextAt(int index, DateTime now, {int? offsetSeconds}) {
    if(index<0||index>=stopNames.length)return const [];
    final local=surgutTime(now), midnight=DateTime.utc(local.year,local.month,local.day);
    final result=<DateTime>[];
    for(var day=-1;day<=7;day++){
      final date=midnight.add(Duration(days:day));
      for(final m in on(date)){
        final t=date.add(Duration(seconds:m*60+(offsetSeconds??index*120)));
        if(!t.isBefore(local))result.add(t);
      }
    }
    result.sort();
    return result.take(3).map((t)=>formatDeparture(t,local)).toList();
  }
  List<int> on(DateTime local) {
    final season = local.month >= 5 && local.month <= 8 ? 'summer' : 'winter';
    final day = local.weekday == 6 ? 'sat' : local.weekday == 7 ? 'sun' : 'weekday';
    return times['${season}_$day'] ?? times['${season}_${day == 'weekday' ? 'weekday' : 'weekend'}'] ?? times[day] ?? times[day == 'weekday' ? 'weekday' : 'weekend'] ?? const [];
  }
}

class PathShape {
  final List<LatLng> points;
  final List<double> distances;
  PathShape(this.points): distances = _distances(points);
  static List<double> _distances(List<LatLng> p) {
    final d = <double>[0];
    for(var i=1;i<p.length;i++) { d.add(d.last + const Distance().as(LengthUnit.Meter,p[i-1],p[i])); }
    return d;
  }
  double get length => distances.last;
  LatLng at(double metres) {
    if(metres <= 0) return points.first;
    if(metres >= length) return points.last;
    var lo=0,hi=distances.length-1;
    while(hi-lo>1) { final mid=(hi+lo)~/2; if(distances[mid]<=metres) {lo=mid;} else {hi=mid;} }
    final a=points[lo],b=points[hi], f=(metres-distances[lo])/(distances[hi]-distances[lo]);
    return LatLng(a.latitude+(b.latitude-a.latitude)*f,a.longitude+(b.longitude-a.longitude)*f);
  }
  // Project onto a road segment, rather than jumping between stop coordinates.
  double project(Stop stop, {double after=0}) {
    var best=double.infinity, result=after;
    final cosLat=math.cos(stop.point.latitude*math.pi/180);
    for(var i=1;i<points.length;i++) {
      if(distances[i]<after) continue;
      final a=points[i-1], b=points[i];
      final x=(b.longitude-a.longitude)*cosLat,y=b.latitude-a.latitude;
      final px=(stop.point.longitude-a.longitude)*cosLat,py=stop.point.latitude-a.latitude;
      final den=x*x+y*y;
      if(den==0)continue;
      final minFraction=((after-distances[i-1])/(distances[i]-distances[i-1])).clamp(0.0,1.0).toDouble();
      final f=((px*x+py*y)/den).clamp(minFraction,1.0).toDouble();
      final error=(px-f*x)*(px-f*x)+(py-f*y)*(py-f*y);
      if(error<best){best=error;result=distances[i-1]+(distances[i]-distances[i-1])*f;}
    }
    return result;
  }
}

class Direction {
  final String id;
  final List<Stop> stops;
  final PathShape shape;
  final Timetable? timetable;
  final bool approximate;
  final int startDelay;
  final bool partial;
  late final List<double> stopDistances = _stopDistances();
  late final List<double> stopSeconds = [for(var i=0;i<stopDistances.length;i++) startDelay+stopDistances[i]/(23/3.6)+i*18];
  Direction(this.id,this.stops,this.shape,this.timetable,{this.approximate=false,this.startDelay=0,this.partial=false});
  List<double> _stopDistances(){
    final d=<double>[];
    for(var i=0;i<stops.length;i++) {d.add(i==0?0:i==stops.length-1?shape.length:shape.project(stops[i],after:d.last));}
    return d;
  }
  double get duration => stopSeconds.isEmpty?shape.length/(23/3.6):stopSeconds.last;
  double distanceAt(double elapsed){
    for(var i=1;i<stopSeconds.length;i++){
      if(elapsed<=stopSeconds[i]){
        final runEnd=math.max(stopSeconds[i-1]+.001,stopSeconds[i]-18);
        final f=((elapsed-stopSeconds[i-1])/(runEnd-stopSeconds[i-1])).clamp(0.0,1.0).toDouble();
        return stopDistances[i-1]+(stopDistances[i]-stopDistances[i-1])*f;
      }
    }
    return shape.length;
  }
  List<String> departures(int index, DateTime now){
    if(timetable==null||index<0||index>=stopSeconds.length)return const [];
    final local=surgutTime(now), midnight=DateTime.utc(local.year,local.month,local.day);
    final result=<DateTime>[];
    for(var day=-1;day<=7;day++){
      final date=midnight.add(Duration(days:day));
      for(final m in timetable!.on(date)){
        final t=date.add(Duration(seconds:m*60+stopSeconds[index].round()));
        if(!t.isBefore(local))result.add(t);
      }
    }
    result.sort();
    return result.take(3).map((t)=>formatDeparture(t,local)).toList();
  }
}

class Line {
  final String number, category, title;
  final List<Timetable> schedules;
  final List<Direction> directions;
  const Line(this.number,this.category,this.title,{this.schedules=const [],this.directions=const []});
  List<Stop> get stops => directions.isEmpty?const []:directions.first.stops;
  List<Stop> get allStops => directions.expand((d)=>d.stops).toList();
  bool matchesStop(Stop s)=>allStops.contains(s);
  List<String> departuresFor(Stop s,DateTime now){
    final results=<String>{};
    for(final d in directions){for(var i=0;i<d.stops.length;i++){if(d.stops[i]==s)results.addAll(d.departures(i,now));}}
    final sorted=results.toList()..sort((a,b){final x=a.startsWith('завтра'),y=b.startsWith('завтра');return x==y?a.compareTo(b):x?1:-1;});
    return sorted.take(3).toList();
  }
}

class Vehicle {
  final Line line;
  final Direction direction;
  final DateTime departure;
  final double elapsed;
  const Vehicle(this.line,this.direction,this.departure,this.elapsed);
  String get id=>'${line.number}/${direction.id}/${departure.millisecondsSinceEpoch}';
  LatLng get point=>direction.shape.at(direction.distanceAt(elapsed));
  String eta(int index,DateTime now){
    final seconds=departure.add(Duration(seconds:direction.stopSeconds[index].round())).difference(surgutTime(now)).inSeconds;
    return seconds< -30?'—':seconds<=60?'< 1 мин':'${(seconds/60).ceil()} мин';
  }
}

List<Vehicle> activeVehicles(Iterable<Line> lines, DateTime now){
  final local=surgutTime(now),midnight=DateTime.utc(local.year,local.month,local.day);
  final result=<Vehicle>[];
  for(final line in lines){for(final d in line.directions){
    if(d.timetable==null||d.shape.length<50)continue;
    for(var day=-1;day<=0;day++){
      final date=midnight.add(Duration(days:day));
      for(final minute in d.timetable!.on(date)){
        final depart=date.add(Duration(minutes:minute));
        final elapsed=local.difference(depart).inMilliseconds/1000;
        if(elapsed>=d.startDelay&&elapsed<d.duration)result.add(Vehicle(line,d,depart,elapsed));
      }
    }
  }}
  return result;
}

class Network {
  final List<Stop> stops;
  final List<Line> lines;
  final String sourceLabel;
  const Network(this.stops,this.lines,this.sourceLabel);
}
abstract interface class TransportRepository { Future<Network> load(); }
