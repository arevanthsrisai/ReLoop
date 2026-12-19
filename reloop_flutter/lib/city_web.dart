import 'package:web/web.dart' as web;

void openCity(String city) {
  final url = Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': city,
  });
  web.window.open(url.toString(), '_blank', 'noopener,noreferrer');
}

void openDirections(double lat, double lng, {bool osm = false}) {
  final url = osm
      ? Uri.https('www.openstreetmap.org', '/directions', {'to': '$lat,$lng'})
      : Uri.https('www.google.com', '/maps/dir/', {
          'api': '1',
          'destination': '$lat,$lng',
        });
  web.window.open(url.toString(), '_blank', 'noopener,noreferrer');
}

String readSession() {
  try {
    return web.window.sessionStorage.getItem('reloop.tab') ?? '';
  } catch (_) {
    return '';
  }
}

void storeSession(String value) {
  try {
    if (value.isEmpty) {
      web.window.sessionStorage.removeItem('reloop.tab');
    } else {
      web.window.sessionStorage.setItem('reloop.tab', value);
    }
  } catch (_) {
    /* Storage may be disabled. Keep the in-memory session. */
  }
}

const _appearanceKey = 'reloop.appearance';
String readAppearance() {
  try {
    return web.window.localStorage.getItem(_appearanceKey) ?? 'system';
  } catch (_) {
    return 'system';
  }
}

void storeAppearance(String mode) {
  web.document.documentElement?.setAttribute('data-theme', mode);
  try {
    web.window.localStorage.setItem(_appearanceKey, mode);
  } catch (_) {
    /* Private storage may be unavailable; retain the active mode. */
  }
}
