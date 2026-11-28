import 'dart:convert';
import 'package:flutter/services.dart';
import '../domain/network.dart';

class CatalogRepository implements TransportRepository {
  @override
  Future<Network> load() async {
    final data = jsonDecode(await rootBundle.loadString('assets/network.json')) as Map;
    final lines = <Line>[];
    for(final r in data['routes'] as List){
      final tables=<Timetable>[];
      for(final s in r['schedules'] as List){
        tables.add(Timetable.fromJson(s as Map));
      }
      lines.add(Line(r['number'] as String,r['category'] as String,r['title'] as String,schedules:tables));
    }
    final stops=<String,Stop>{};
    for(final line in lines){for(final table in line.schedules){for(final stop in table.knownStops.whereType<Stop>()){
      stops['${normalizeName(stop.name)}/${stop.point.latitude}/${stop.point.longitude}']=stop;
    }}}
    return Network(stops.values.toList(),lines,data['source'] as String);
  }
}
