import 'package:flutter/services.dart';

Future<List<double>?> locateDevice() =>
    const MethodChannel('surgut/location').invokeListMethod<double>('locate');
