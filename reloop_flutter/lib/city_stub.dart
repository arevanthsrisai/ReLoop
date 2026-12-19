void openCity(String city) =>
    throw UnsupportedError('Web maps require a browser');

void openDirections(double lat, double lng, {bool osm = false}) =>
    throw UnsupportedError('Web maps require a browser');

String readSession() => '';
void storeSession(String value) {}
String _appearance = 'system';
String readAppearance() => _appearance;
void storeAppearance(String mode) {
  _appearance = mode;
}
