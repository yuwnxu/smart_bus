import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:hantaton/domain/network.dart';
import 'package:hantaton/domain/vehicle_details.dart';

void main() {
  const a = LatLng(61.25, 73.40);
  const b = LatLng(61.25, 73.41);
  const c = LatLng(61.26, 73.41);
  test('Arrow follows local road tangent and reverses in the other direction', () {
    final shape = PathShape([a,b,c]);
    expect(roadHeading(shape, 0), closeTo(90, .02));
    expect(roadHeading(shape, shape.distances[1]), closeTo(0, .02));
    expect(roadHeading(shape, shape.length), closeTo(0, .02));
    final reverse = PathShape([c,b,a]);
    expect(roadHeading(reverse, 0), closeTo(180, .02));
    expect(roadHeading(reverse, reverse.length), closeTo(270, .02));
  });
  test('Duplicate points do not give an incorrect heading', () {
    final shape = PathShape([a,a,b,b]);
    expect(roadHeading(shape, 0), closeTo(90,.02));
    expect(roadHeading(shape, shape.length), closeTo(90,.02));
  });
  test('Info button cycles through three modes', () {
    var mode = VehicleDetailMode.normal;
    for (final expected in [VehicleDetailMode.equipment, VehicleDetailMode.registration,
      VehicleDetailMode.normal]) {
      mode = mode.next;
      expect(mode, expected);
    }
  });
  test('Forecast skips passed stops and updates by time', () {
    final t = Timetable('A','C',['A','B','C'],{'weekday':[600]});
    final d = Direction('1',[const Stop('A',a),const Stop('B',b),const Stop('C',c)],PathShape([a,b,c]),t);
    final l = Line('26','Автобусы','A–C',directions:[d]);
    final departure = DateTime.utc(2026,11,28,10);
    final utc = departure.subtract(const Duration(hours:5));
    final beforeB = utc.add(Duration(seconds:d.stopSeconds[1].floor()-20));
    final trip = Vehicle(l,d,departure,0);
    final predictions = upcomingStops(trip,beforeB);
    expect(predictions.map((x)=>x.stop.name), ['B','C']);
    expect(predictions.first.label, '< 1 мин');
    expect(upcomingStops(trip,utc.add(Duration(seconds:d.duration.ceil()+1))),isEmpty);
  });
  test('Occupancy scale has four ordered levels', () {
    expect([.1,.5,.8,.98].map(SimulatedVehicleDetailsProvider.levelFor).map((l)=>l.bars), [1,2,3,4]);
  });
  test('Same simulated trip has stable metadata between redraws', () {
    final t = Timetable('A','C',['A','B','C'],{'weekday':[600]});
    final d = Direction('1',[const Stop('A',a),const Stop('B',b),const Stop('C',c)],PathShape([a,b,c]),t);
    final l = Line('26','Автобусы','A–C',directions:[d]);
    final departure = DateTime.utc(2026,11,28,10);
    const provider = SimulatedVehicleDetailsProvider();
    final x=provider.detailsFor(Vehicle(l,d,departure,10));
    final y=provider.detailsFor(Vehicle(l,d,departure,13));
    expect(x.registration,y.registration);
    expect(x.accessible,y.accessible);
    expect(x.airConditioned,y.airConditioned);
    expect(x.level,y.level);
  });
}
