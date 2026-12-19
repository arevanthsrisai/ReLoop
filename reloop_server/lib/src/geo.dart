part of 'market.dart';

final _geoMemoryCache = <String, J>{};

J? parseGeo(dynamic raw) {
  if (raw == null) return null;
  if (raw is! J) reject('Invalid location coordinates');
  final lat = raw['lat'];
  final lng = raw['lng'];
  if (lat is! num || lng is! num) reject('Invalid location coordinates');
  final dLat = lat.toDouble();
  final dLng = lng.toDouble();
  if (dLat < -90 || dLat > 90 || dLng < -180 || dLng > 180) {
    reject('Coordinates out of range');
  }
  String optText(String k, int max) {
    final v = raw[k];
    if (v == null) return '';
    if (v is! String || v.trim().length > max) reject('Check $k');
    return v.trim();
  }

  return {
    'lat': double.parse(dLat.toStringAsFixed(6)),
    'lng': double.parse(dLng.toStringAsFixed(6)),
    'locality': optText('locality', 80),
    'city': optText('city', 80),
    'state': optText('state', 80),
    'pinCode': optText('pinCode', 12),
  };
}

J? publicGeo(J? geo, {required bool isHousehold, required bool isOwner}) {
  if (geo == null) return null;
  if (!isHousehold || isOwner) return geo;
  final lat = (geo['lat'] as num).toDouble();
  final lng = (geo['lng'] as num).toDouble();
  return {
    'lat': double.parse(lat.toStringAsFixed(2)),
    'lng': double.parse(lng.toStringAsFixed(2)),
    'locality': geo['locality'] ?? '',
    'city': geo['city'] ?? '',
    'state': geo['state'] ?? '',
    'approximate': true,
  };
}

(double, double)? coordsOf(J obj) {
  final geo = obj['geo'];
  if (geo is J && geo['lat'] is num && geo['lng'] is num) {
    return ((geo['lat'] as num).toDouble(), (geo['lng'] as num).toDouble());
  }
  final loc = (obj['location'] ?? '').toString();
  return loc.isEmpty ? null : _coords(loc);
}

double? haversineKm((double, double)? a, (double, double)? b) {
  if (a == null || b == null) return null;
  const r = 6371.0;
  final dLat = (b.$1 - a.$1) * pi / 180;
  final dLon = (b.$2 - a.$2) * pi / 180;
  final h =
      sin(dLat / 2) * sin(dLat / 2) +
      cos(a.$1 * pi / 180) *
          cos(b.$1 * pi / 180) *
          sin(dLon / 2) *
          sin(dLon / 2);
  final km = 2 * r * asin(sqrt(h));
  return double.parse((km < 0.2 ? 0.2 : km).toStringAsFixed(1));
}

List<J> optimizePickupOrder(
  List<J> pickups, {
  (double, double)? startCoords,
  (double, double)? destCoords,
}) {
  if (pickups.length <= 1) return pickups;
  final remaining = List<J>.from(pickups);
  final ordered = <J>[];
  var current = startCoords ?? coordsOf(remaining.first);
  while (remaining.isNotEmpty) {
    var bestIdx = 0;
    var bestScore = double.infinity;
    for (var i = 0; i < remaining.length; i++) {
      final c = coordsOf(remaining[i]);
      final leg = haversineKm(current, c) ?? 9999.0;
      final toDest = destCoords != null
          ? (haversineKm(c, destCoords) ?? 0.0) * 0.15
          : 0.0;
      final score = leg + toDest;
      if (score < bestScore) {
        bestScore = score;
        bestIdx = i;
      }
    }
    final picked = remaining.removeAt(bestIdx);
    ordered.add(picked);
    current = coordsOf(picked) ?? current;
  }
  return ordered;
}

Future<J?> _readGeoCache(String key) async {
  final mem = _geoMemoryCache[key];
  if (mem != null) return mem;
  try {
    final rows = await pool.execute(
      Sql.named(
        'SELECT payload::text FROM public.rl_geo_cache WHERE cache_key=@key',
      ),
      parameters: {'key': key},
    );
    if (rows.isEmpty) return null;
    final parsed = jsonDecode(rows.first.first as String) as J;
    if (_geoMemoryCache.length >= 256) {
      _geoMemoryCache.remove(_geoMemoryCache.keys.first);
    }
    return _geoMemoryCache[key] = parsed;
  } catch (_) {
    return null;
  }
}

Future<void> _writeGeoCache(String key, J payload) async {
  if (_geoMemoryCache.length >= 256) {
    _geoMemoryCache.remove(_geoMemoryCache.keys.first);
  }
  _geoMemoryCache[key] = payload;
  try {
    await pool.execute(
      Sql.named(
        'INSERT INTO public.rl_geo_cache(cache_key,payload) VALUES (@key,CAST(@payload AS jsonb)) ON CONFLICT(cache_key) DO UPDATE SET payload=excluded.payload',
      ),
      parameters: {'key': key, 'payload': jsonEncode(payload)},
    );
  } catch (_) {}
}

String _geoBaseUrl() {
  final env = {...localVisionConfig(), ...Platform.environment};
  final raw = env['GEOCODING_URL']?.trim();
  return (raw != null && raw.isNotEmpty)
      ? raw
      : 'https://nominatim.openstreetmap.org';
}

J _nominatimToGeo(J item) {
  final addr = item['address'] is J ? item['address'] as J : const <String, dynamic>{};
  final locality =
      (addr['suburb'] ??
              addr['neighbourhood'] ??
              addr['quarter'] ??
              addr['village'] ??
              addr['town'] ??
              '')
          .toString();
  final city =
      (addr['city'] ?? addr['state_district'] ?? addr['county'] ?? '')
          .toString();
  final state = (addr['state'] ?? '').toString();
  final pin = (addr['postcode'] ?? '').toString();
  final lat = double.tryParse((item['lat'] ?? '').toString()) ?? 0.0;
  final lng = double.tryParse((item['lon'] ?? '').toString()) ?? 0.0;
  final label = [
    if (locality.isNotEmpty) locality,
    if (city.isNotEmpty) city,
    if (state.isNotEmpty) state,
  ].join(', ');
  return {
    'label': label.isEmpty ? (item['display_name'] ?? '').toString() : label,
    'displayName': (item['display_name'] ?? '').toString(),
    'lat': double.parse(lat.toStringAsFixed(6)),
    'lng': double.parse(lng.toStringAsFixed(6)),
    'locality': locality,
    'city': city,
    'state': state,
    'pinCode': pin,
  };
}

Future<J> geocodeAddress(J p, {http.Client Function()? clientFactory}) async {
  final query = text(p, 'query', max: 180);
  final key = 'geo:${hash(query.toLowerCase())}';
  final cached = await _readGeoCache(key);
  if (cached != null) return cached;

  final base = Uri.parse(_geoBaseUrl());
  final uri = base.replace(
    path: '${base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path}/search',
    queryParameters: {
      'q': query,
      'format': 'jsonv2',
      'addressdetails': '1',
      'countrycodes': 'in',
      'limit': '5',
    },
  );
  final client = clientFactory?.call() ?? http.Client();
  try {
    final res = await client
        .get(
          uri,
          headers: const {
            'User-Agent': 'ReLoop/1.0 (https://reloop-yugmora26.serverpod.space)',
            'Accept': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) reject('Location search unavailable');
    final list = jsonDecode(res.body);
    if (list is! List) reject('Invalid location response');
    final out = {'results': list.whereType<J>().map(_nominatimToGeo).toList()};
    await _writeGeoCache(key, out);
    return out;
  } on FormatException {
    rethrow;
  } catch (_) {
    reject('Location search unavailable. Enter address manually.');
  } finally {
    client.close();
  }
}

Future<J> reverseGeocodeCoords(J p, {http.Client Function()? clientFactory}) async {
  final lat = p['lat'];
  final lng = p['lng'];
  if (lat is! num || lng is! num) reject('Invalid coordinates');
  final rLat = double.parse(lat.toDouble().toStringAsFixed(4));
  final rLng = double.parse(lng.toDouble().toStringAsFixed(4));
  final key = 'rev:$rLat,$rLng';
  final cached = await _readGeoCache(key);
  if (cached != null) return cached;

  final base = Uri.parse(_geoBaseUrl());
  final uri = base.replace(
    path: '${base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path}/reverse',
    queryParameters: {
      'lat': '$rLat',
      'lon': '$rLng',
      'format': 'jsonv2',
      'addressdetails': '1',
    },
  );
  final client = clientFactory?.call() ?? http.Client();
  try {
    final res = await client
        .get(
          uri,
          headers: const {
            'User-Agent': 'ReLoop/1.0 (https://reloop-yugmora26.serverpod.space)',
            'Accept': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) {
      return {
        'lat': rLat,
        'lng': rLng,
        'locality': '',
        'city': '',
        'state': '',
        'pinCode': '',
        'label': '$rLat, $rLng',
      };
    }
    final item = jsonDecode(res.body);
    if (item is! J) reject('Invalid location response');
    final out = _nominatimToGeo(item);
    await _writeGeoCache(key, out);
    return out;
  } catch (_) {
    return {
      'lat': rLat,
      'lng': rLng,
      'locality': '',
      'city': '',
      'state': '',
      'pinCode': '',
      'label': '$rLat, $rLng',
    };
  } finally {
    client.close();
  }
}

Future<J> computeRoute(
  J p, {
  String? orsKey,
  http.Client Function()? clientFactory,
}) async {
  final rawStops = p['stops'];
  if (rawStops is! List || rawStops.length < 2 || rawStops.length > 25) {
    reject('Provide between 2 and 25 stops');
  }
  var stops = <J>[];
  for (final s in rawStops) {
    if (s is! J || s['lat'] is! num || s['lng'] is! num) {
      reject('Invalid route stop');
    }
    stops.add({
      ...s,
      'lat': (s['lat'] as num).toDouble(),
      'lng': (s['lng'] as num).toDouble(),
    });
  }
  if (p['optimize'] == true && stops.length > 2) {
    final pickups = stops.sublist(0, stops.length - 1);
    final dest = stops.last;
    stops = [
      ...optimizePickupOrder(
        pickups,
        destCoords: (dest['lat'] as double, dest['lng'] as double),
      ),
      dest,
    ];
  }

  final coordSig = [
    for (final s in stops)
      '${(s['lat'] as double).toStringAsFixed(4)},${(s['lng'] as double).toStringAsFixed(4)}',
  ].join(';');
  final cacheKey = 'route:${hash(coordSig)}';
  final cached = await _readGeoCache(cacheKey);
  if (cached != null) return {...cached, 'stops': stops};

  final env = {...localVisionConfig(), ...Platform.environment};
  final apiKey = (orsKey != null && orsKey.trim().isNotEmpty)
      ? orsKey.trim()
      : env['ORS_API_KEY']?.trim();
  final routingUrl =
      env['ROUTING_BASE_URL']?.trim().isNotEmpty == true
          ? env['ROUTING_BASE_URL']!.trim()
          : 'https://api.openrouteservice.org/v2/directions/driving-car';

  if (apiKey != null && apiKey.isNotEmpty) {
    final client = clientFactory?.call() ?? http.Client();
    try {
      final geojsonUri = Uri.parse(
        routingUrl.endsWith('/geojson') ? routingUrl : '$routingUrl/geojson',
      );
      final res = await client
          .post(
            geojsonUri,
            headers: {
              'Authorization': apiKey,
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'coordinates': [
                for (final s in stops) [s['lng'], s['lat']],
              ],
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as J;
        final feat = (body['features'] as List).first as J;
        final summary = feat['properties']['summary'] as J;
        final coords = (feat['geometry']['coordinates'] as List)
            .map((c) => [(c[1] as num).toDouble(), (c[0] as num).toDouble()])
            .toList();
        final km = double.parse(
          ((summary['distance'] as num).toDouble() / 1000).toStringAsFixed(1),
        );
        final minDur = ((summary['duration'] as num).toDouble() / 60).round();
        final out = {
          'distanceKm': km < 0.2 ? 0.2 : km,
          'durationMin': minDur < 1 ? 1 : minDur,
          'distanceType': 'road',
          'provider': 'OpenRouteService',
          'points': coords,
          'stops': stops,
        };
        await _writeGeoCache(cacheKey, out);
        return out;
      }
    } catch (_) {
      // Fall back to Haversine straight-line distance cleanly.
    } finally {
      client.close();
    }
  }

  var straightKm = 0.0;
  final points = <List<double>>[];
  for (var i = 0; i < stops.length; i++) {
    final lat = stops[i]['lat'] as double;
    final lng = stops[i]['lng'] as double;
    points.add([lat, lng]);
    if (i > 0) {
      final prev = stops[i - 1];
      straightKm +=
          haversineKm(
            (prev['lat'] as double, prev['lng'] as double),
            (lat, lng),
          ) ??
          0.0;
    }
  }
  final roundedKm = double.parse(
    (straightKm < 0.2 ? 0.2 : straightKm).toStringAsFixed(1),
  );
  return {
    'distanceKm': roundedKm,
    'durationMin': max(1, (roundedKm / 28.0 * 60).round()),
    'distanceType': 'straight_line',
    'provider': 'Haversine estimate',
    'points': points,
    'stops': stops,
  };
}
