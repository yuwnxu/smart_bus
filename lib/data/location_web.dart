import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;
import 'package:flutter/services.dart';

Future<List<double>> locateDevice() {
  final result = Completer<List<double>>();
  web.window.navigator.geolocation.getCurrentPosition(
    ((web.GeolocationPosition position) {
      result.complete([position.coords.latitude, position.coords.longitude]);
    }).toJS,
    ((web.GeolocationPositionError error) {
      result.completeError(
        PlatformException(
          code: 'geo',
          message: error.code == 1
              ? 'Доступ к местоположению закрыт'
              : 'Не удалось определить местоположение',
        ),
      );
    }).toJS,
    web.PositionOptions(timeout: 15000),
  );
  return result.future;
}
