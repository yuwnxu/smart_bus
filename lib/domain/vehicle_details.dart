import 'dart:math' as math;
import 'package:latlong2/latlong.dart';
import 'network.dart';

/// Map-only display modes. No change to the transport timetable or GPS model.
enum VehicleDetailMode { normal, equipment, registration }

extension VehicleDetailModeLabel on VehicleDetailMode {
  String get label => switch (this) {
    VehicleDetailMode.normal => 'Номера маршрутов',
    VehicleDetailMode.equipment => 'Оснащение (условное)',
    VehicleDetailMode.registration => 'Госномера (условные)',
  };
  VehicleDetailMode get next =>
      VehicleDetailMode.values[(index + 1) % VehicleDetailMode.values.length];
}

enum OccupancyLevel { manySeats, seats, standing, crowded }

extension OccupancyLevelLabel on OccupancyLevel {
  String get label => switch (this) {
    OccupancyLevel.manySeats => 'Много мест',
    OccupancyLevel.seats => 'Есть места',
    OccupancyLevel.standing => 'Стоя',
    OccupancyLevel.crowded => 'Переполнено',
  };
  int get bars => index + 1;
}

/// Replace this provider with the team's API when its contract is available.
/// All values are synthetic, not validator, equipment or registration records.
abstract interface class VehicleDetailsProvider {
  VehicleDetails detailsFor(Vehicle vehicle);
}

class VehicleDetails {
  const VehicleDetails({required this.level, required this.accessible,
    required this.airConditioned, required this.registration});
  final OccupancyLevel level;
  final bool accessible, airConditioned;
  final String registration;
}

/// Stable per trip: no random jumps on rebuild. Occupancy changes at stops.
class SimulatedVehicleDetailsProvider implements VehicleDetailsProvider {
  const SimulatedVehicleDetailsProvider();

  static int _seed(String value) {
    var hash = 17;
    for (final unit in value.codeUnits) {
      hash = (hash * 31 + unit) % 2147483647;
    }
    return hash;
  }

  static OccupancyLevel levelFor(double load) => load < .35
      ? OccupancyLevel.manySeats
      : load < .65
          ? OccupancyLevel.seats
          : load < .90
              ? OccupancyLevel.standing
              : OccupancyLevel.crowded;

  @override
  VehicleDetails detailsFor(Vehicle vehicle) {
    final seed = _seed(vehicle.id);
    final random = math.Random(seed);
    final times = vehicle.direction.stopSeconds;
    var stop = 0;
    while (stop + 1 < times.length && times[stop + 1] <= vehicle.elapsed) {
      stop++;
    }
    // Example load profile, independent of actual passenger counts.
    // The same trip and stop always produce the same value.
    final progress = times.length > 1 ? stop / (times.length - 1) : 0.0;
    final peak = math.sin(math.pi * progress);
    final base = .10 + random.nextDouble() * .60;
    final profile = (base + peak * .38 + (random.nextDouble() - .5) * .18)
        .clamp(0.0, 1.0).toDouble();
    final suffix = (100 + seed % 900).toString();
    return VehicleDetails(
      level: levelFor(profile),
      accessible: seed % 5 != 0,
      airConditioned: seed % 3 != 0,
      registration: 'М $suffix ЕМ · усл.',
    );
  }
}

/// Bearing in degrees clockwise from north, using the local forward road
/// segment. Skips zero-length points and uses the last segment at the end.
double roadHeading(PathShape shape, double metres) {
  if (shape.points.length < 2 || shape.length <= 0) return 0;
  final at = metres.clamp(0.0, shape.length).toDouble();
  var lo = 0, hi = shape.distances.length - 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) ~/ 2;
    if (shape.distances[mid] <= at) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  var segment = lo;
  while (segment < shape.points.length - 1 &&
      shape.distances[segment + 1] <= shape.distances[segment]) {
    segment++;
  }
  if (segment == shape.points.length - 1) {
    segment = shape.points.length - 2;
    while (segment > 0 &&
        shape.distances[segment + 1] <= shape.distances[segment]) {
      segment--;
    }
  }
  return _bearing(shape.points[segment], shape.points[segment + 1]);
}

double _bearing(LatLng a, LatLng b) {
  final latA = a.latitude * math.pi / 180;
  final latB = b.latitude * math.pi / 180;
  final lon = (b.longitude - a.longitude) * math.pi / 180;
  final y = math.sin(lon) * math.cos(latB);
  final x = math.cos(latA) * math.sin(latB) -
      math.sin(latA) * math.cos(latB) * math.cos(lon);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

double vehicleHeading(Vehicle vehicle) => roadHeading(
  vehicle.direction.shape, vehicle.direction.distanceAt(vehicle.elapsed));


/// Forecast for a specific simulated trip, never for an unrelated departure.
class UpcomingStop {
  const UpcomingStop(this.index, this.stop, this.seconds);
  final int index;
  final Stop stop;
  final double seconds;
  String get label => seconds <= 60 ? '< 1 мин' : '${(seconds / 60).ceil()} мин';
}

List<UpcomingStop> upcomingStops(Vehicle vehicle, DateTime now) {
  final elapsed = surgutTime(now).difference(vehicle.departure).inMilliseconds / 1000;
  final direction = vehicle.direction;
  return [
    for (var i = 0; i < direction.stops.length; i++)
      if (direction.stopSeconds[i] >= elapsed)
        UpcomingStop(i, direction.stops[i], direction.stopSeconds[i] - elapsed),
  ];
}
