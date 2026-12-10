import 'package:geolocator/geolocator.dart';

import 'outing.dart';

/// Reads the phone's position while the app is open. Asks for permission
/// only when [ask] is true (the person turned the outing quest on);
/// otherwise a missing permission just means no reading.
Future<Spot?> deviceLocate({bool ask = false}) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && ask) {
      permission = await Geolocator.requestPermission();
    }
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      return null;
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 20),
      ),
    );
    return (lat: position.latitude, lon: position.longitude);
  } on Object {
    return null;
  }
}
