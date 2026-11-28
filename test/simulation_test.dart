import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:hantaton/domain/network.dart';
import 'package:hantaton/data/osm.dart';

void main() {
  const a=LatLng(61.25,73.4), b=LatLng(61.25,73.41), c=LatLng(61.26,73.41);
  test('Ways must share endpoints; no diagonal shortcut across blocks', () {
    expect(OsmRepository.joinWays([[a,b],[c,b]],a),[a,b,c]);
    expect(OsmRepository.joinWays([[a,b],[c,const LatLng(61.27,73.42)]],a),isNull);
  });
  test('Schedule uses Surgut UTC+5 and weekend', () {
    final t=Timetable('A','C',['A','C'],{'winter_sat':[600], 'winter_weekday':[700]});
    expect(t.on(surgutTime(DateTime.utc(2026,11,28,5))),[600]);
    final d=Direction('1',[const Stop('A',a),const Stop('C',c)],PathShape([a,b,c]),t);
    final l=Line('26','Автобусы','A–C',directions:[d]);
    expect(activeVehicles([l],DateTime.utc(2026,11,28,4,59)),isEmpty);
    final v=activeVehicles([l],DateTime.utc(2026,11,28,5,0,20)).single;
    expect(v.point.latitude,closeTo(a.latitude,1e-8));
    expect(v.point.longitude,greaterThan(a.longitude));
    expect(activeVehicles([l],DateTime.utc(2026,11,28,7)),isEmpty);
  });
}
