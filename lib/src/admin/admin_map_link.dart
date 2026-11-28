/// A recorded observation only; never requests browser/device location.
Uri? recordedGpsMapUri(double? latitude, double? longitude) {
  if (latitude == null ||
      longitude == null ||
      !latitude.isFinite ||
      !longitude.isFinite ||
      latitude < -90 ||
      latitude > 90 ||
      longitude < -180 ||
      longitude > 180) {
    return null;
  }
  return Uri.https('www.openstreetmap.org', '/', {
    'mlat': latitude.toString(),
    'mlon': longitude.toString(),
  }).replace(fragment: 'map=18/$latitude/$longitude');
}
