part of 'main.dart';

extension _Location on _ExchangeState {
  LatLng _defaultCenter(J? geo) {
    if (geo != null && geo['lat'] is num && geo['lng'] is num) {
      return LatLng(
        (geo['lat'] as num).toDouble(),
        (geo['lng'] as num).toDouble(),
      );
    }
    return const LatLng(17.3850, 78.4867);
  }

  String formatGeoLabel(J geo, {String? fallback}) {
    final parts = [
      if ((geo['locality'] ?? '').toString().trim().isNotEmpty)
        geo['locality'].toString().trim(),
      if ((geo['city'] ?? '').toString().trim().isNotEmpty)
        geo['city'].toString().trim(),
    ];
    if (parts.isNotEmpty) return parts.join(', ');
    if ((geo['state'] ?? '').toString().trim().isNotEmpty) {
      return geo['state'].toString().trim();
    }
    return fallback ?? '${geo['lat']}, ${geo['lng']}';
  }

  Future<void> showDirectionsMenu(J? geo, String? fallbackPlace) async {
    final hasCoords = geo != null && geo['lat'] is num && geo['lng'] is num;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Open in Maps'),
        content: Text(
          hasCoords
              ? 'Get directions to ${formatGeoLabel(geo, fallback: fallbackPlace)}${geo['approximate'] == true ? ' (approximate locality)' : ''}.'
              : 'Search ${fallbackPlace ?? 'location'} in an external map app.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          if (hasCoords) ...[
            OutlinedButton(
              onPressed: () {
                Navigator.pop(ctx);
                openDirections(
                  (geo['lat'] as num).toDouble(),
                  (geo['lng'] as num).toDouble(),
                  osm: true,
                );
              },
              child: const Text('OpenStreetMap'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                openDirections(
                  (geo['lat'] as num).toDouble(),
                  (geo['lng'] as num).toDouble(),
                );
              },
              child: const Text('Google Maps'),
            ),
          ] else if (fallbackPlace != null && fallbackPlace.trim().isNotEmpty)
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                openCity(fallbackPlace);
              },
              child: const Text('Search city'),
            ),
        ],
      ),
    );
  }

  Future<J?> pickLocationDialog({J? initialGeo, String? initialCity}) async {
    var center = _defaultCenter(initialGeo);
    var locality = (initialGeo?['locality'] ?? '').toString();
    var city = (initialGeo?['city'] ?? initialCity ?? '').toString();
    var stateName = (initialGeo?['state'] ?? '').toString();
    var pinCode = (initialGeo?['pinCode'] ?? '').toString();
    final searchCtrl = TextEditingController();
    final locCtrl = TextEditingController(text: locality);
    final cityCtrl = TextEditingController(text: city);
    final stateCtrl = TextEditingController(text: stateName);
    final pinCtrl = TextEditingController(text: pinCode);
    final mapController = MapController();
    var searching = false;
    var results = <J>[];
    var statusMsg = '';

    void applyResult(J r, StateSetter refresh) {
      final lat = (r['lat'] as num).toDouble();
      final lng = (r['lng'] as num).toDouble();
      center = LatLng(lat, lng);
      locCtrl.text = (r['locality'] ?? '').toString();
      cityCtrl.text = (r['city'] ?? '').toString();
      stateCtrl.text = (r['state'] ?? '').toString();
      pinCtrl.text = (r['pinCode'] ?? '').toString();
      results = [];
      refresh(() {});
      try {
        mapController.move(center, 14);
      } catch (_) {}
    }

    final confirmed = await showDialog<J>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: const Text('Select location'),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: searchCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Search address, locality or PIN',
                          prefixIcon: Icon(Icons.search),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: searching
                          ? null
                          : () async {
                              final q = searchCtrl.text.trim();
                              if (q.isEmpty) return;
                              refresh(() {
                                searching = true;
                                statusMsg = '';
                              });
                              try {
                                final res = await send('geocode', {'query': q});
                                results =
                                    ((res['results'] as List?) ?? []).cast<J>();
                                if (results.isEmpty) {
                                  statusMsg =
                                      'No matching places found. Tap the map or enter manually.';
                                }
                              } on FormatException catch (e) {
                                statusMsg = e.message;
                              } catch (_) {
                                statusMsg =
                                    'Search unavailable. Tap the map or enter manually.';
                              } finally {
                                if (ctx.mounted) {
                                  refresh(() => searching = false);
                                }
                              }
                            },
                      child: const Text('Search'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.my_location),
                      label: const Text('Use current GPS'),
                      onPressed: searching
                          ? null
                          : () async {
                              refresh(() {
                                searching = true;
                                statusMsg = '';
                              });
                              try {
                                var perm = await Geolocator.checkPermission();
                                if (perm == LocationPermission.denied) {
                                  perm = await Geolocator.requestPermission();
                                }
                                if (perm == LocationPermission.denied ||
                                    perm == LocationPermission.deniedForever) {
                                  throw const FormatException(
                                    'Location permission denied. Search or tap the map.',
                                  );
                                }
                                final pos = await Geolocator.getCurrentPosition();
                                final rev = await send('reverseGeocode', {
                                  'lat': pos.latitude,
                                  'lng': pos.longitude,
                                });
                                if (ctx.mounted) applyResult(rev, refresh);
                              } on FormatException catch (e) {
                                statusMsg = e.message;
                              } catch (_) {
                                statusMsg =
                                    'Could not read GPS location. Search or tap the map.';
                              } finally {
                                if (ctx.mounted) {
                                  refresh(() => searching = false);
                                }
                              }
                            },
                    ),
                  ],
                ),
                if (searching) const LinearProgressIndicator(),
                if (statusMsg.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      statusMsg,
                      style: const TextStyle(color: Color(0xff944216)),
                    ),
                  ),
                for (final r in results)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.place_outlined, color: forest),
                    title: Text(r['label'] ?? ''),
                    subtitle: Text(r['displayName'] ?? ''),
                    onTap: () => applyResult(r, refresh),
                  ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 220,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: FlutterMap(
                      mapController: mapController,
                      options: MapOptions(
                        initialCenter: center,
                        initialZoom: 12,
                        onTap: (_, point) async {
                          refresh(() {
                            center = point;
                            searching = true;
                          });
                          try {
                            final rev = await send('reverseGeocode', {
                              'lat': point.latitude,
                              'lng': point.longitude,
                            });
                            if (ctx.mounted) applyResult(rev, refresh);
                          } catch (_) {
                            if (ctx.mounted) refresh(() {});
                          } finally {
                            if (ctx.mounted) {
                              refresh(() => searching = false);
                            }
                          }
                        },
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'app.reloop.marketplace',
                        ),
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: center,
                              width: 36,
                              height: 36,
                              child: const Icon(
                                Icons.location_pin,
                                color: forest,
                                size: 36,
                              ),
                            ),
                          ],
                        ),
                        const Align(
                          alignment: Alignment.bottomRight,
                          child: ColoredBox(
                            color: Color(0xccffffff),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              child: Text(
                                '© OpenStreetMap contributors',
                                style: TextStyle(fontSize: 10),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: locCtrl,
                        decoration: const InputDecoration(labelText: 'Locality'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: cityCtrl,
                        decoration: const InputDecoration(labelText: 'City'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: stateCtrl,
                        decoration: const InputDecoration(labelText: 'State'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: pinCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'PIN code'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final geo = <String, dynamic>{
                  'lat': double.parse(center.latitude.toStringAsFixed(6)),
                  'lng': double.parse(center.longitude.toStringAsFixed(6)),
                  'locality': locCtrl.text.trim(),
                  'city': cityCtrl.text.trim(),
                  'state': stateCtrl.text.trim(),
                  'pinCode': pinCtrl.text.trim(),
                };
                final label = formatGeoLabel(
                  geo,
                  fallback: cityCtrl.text.trim(),
                );
                if (label.trim().isEmpty) return;
                Navigator.pop(ctx, {'label': label, 'geo': geo});
              },
              child: const Text('Confirm location'),
            ),
          ],
        ),
      ),
    );
    return confirmed;
  }

  Widget marketplaceMapView(
    List<J> rows, {
    required bool isSupply,
    J? selectedRow,
    required ValueChanged<J> onSelect,
  }) {
    final mappable = rows
        .where(
          (r) =>
              r['geo'] is J &&
              r['geo']['lat'] is num &&
              r['geo']['lng'] is num,
        )
        .toList();
    final center = mappable.isNotEmpty
        ? _defaultCenter(mappable.first['geo'] as J)
        : _defaultCenter(user['geo'] as J?);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 360,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: FlutterMap(
              options: MapOptions(initialCenter: center, initialZoom: 11.5),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'app.reloop.marketplace',
                ),
                MarkerLayer(
                  markers: [
                    if (user['geo'] is J)
                      Marker(
                        point: _defaultCenter(user['geo'] as J),
                        width: 34,
                        height: 34,
                        child: const Tooltip(
                          message: 'Your location',
                          child: Icon(
                            Icons.person_pin_circle,
                            color: Colors.blueAccent,
                            size: 32,
                          ),
                        ),
                      ),
                    for (final r in mappable.take(60))
                      Marker(
                        point: _defaultCenter(r['geo'] as J),
                        width: 38,
                        height: 38,
                        child: GestureDetector(
                          onTap: () => onSelect(r),
                          child: Icon(
                            Icons.location_on,
                            color: selectedRow?['id'] == r['id']
                                ? const Color(0xff944216)
                                : forest,
                            size: 34,
                          ),
                        ),
                      ),
                  ],
                ),
                const Align(
                  alignment: Alignment.bottomRight,
                  child: ColoredBox(
                    color: Color(0xccffffff),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        '© OpenStreetMap contributors',
                        style: TextStyle(fontSize: 10),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (mappable.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              'No coordinates available for the current filtered listings.',
            ),
          ),
        if (selectedRow != null) ...[
          const SizedBox(height: 12),
          tile(
            "${selectedRow['listingTitle'] ?? selectedRow['material']} · ${selectedRow['kg']} ${selectedRow['unit'] ?? 'kg'}",
            "${organisation(selectedRow)} • ${selectedRow['location']}${selectedRow['geo']?['approximate'] == true ? ' (approx. locality)' : ''}\n₹${selectedRow['price']}/${selectedRow['unit'] ?? 'kg'} · ${selectedRow['description'] ?? ''}",
            image: selectedRow['image'] as String?,
            button: Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.directions_outlined),
                  label: const Text('Get Directions'),
                  onPressed: () => showDirectionsMenu(
                    selectedRow['geo'] as J?,
                    selectedRow['location'] as String?,
                  ),
                ),
                if (isSupply &&
                    (selectedRow['price'] as int? ?? 0) > 0 &&
                    (cityDemo || !mine(selectedRow)))
                  OutlinedButton(
                    onPressed: () => transact('bid', selectedRow),
                    child: const Text('Make offer'),
                  ),
                if (!isSupply && (cityDemo || !mine(selectedRow)))
                  OutlinedButton(
                    onPressed: () => transact('proposeSale', selectedRow),
                    child: const Text('Send selling proposal'),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> showRouteMapDialog({
    required String title,
    required List<J> stops,
    bool optimize = false,
  }) async {
    final validStops = stops
        .where((s) => s['lat'] is num && s['lng'] is num)
        .toList();
    if (validStops.length < 2) {
      note('Coordinates are unavailable for one or more stops.');
      return;
    }
    J? routeRes;
    await run(() async {
      routeRes = await send('route', {
        'stops': validStops,
        'optimize': optimize,
      });
    });
    if (routeRes == null || !mounted) return;
    final pts = ((routeRes!['points'] as List?) ?? [])
        .map((c) => LatLng((c[0] as num).toDouble(), (c[1] as num).toDouble()))
        .toList();
    final orderedStops = ((routeRes!['stops'] as List?) ?? validStops).cast<J>();
    final dest = orderedStops.last;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 540,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${routeRes!['distanceKm']} km (${routeRes!['distanceType'] == 'road' ? 'Road route · ${routeRes!['provider']}' : 'Straight-line estimate'}) · Est. ${routeRes!['durationMin']} min',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: forest,
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 260,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: FlutterMap(
                    options: MapOptions(
                      initialCenter: LatLng(
                        (orderedStops.first['lat'] as num).toDouble(),
                        (orderedStops.first['lng'] as num).toDouble(),
                      ),
                      initialZoom: 11.5,
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'app.reloop.marketplace',
                      ),
                      if (pts.length >= 2)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: pts,
                              color: forest,
                              strokeWidth: 4,
                            ),
                          ],
                        ),
                      MarkerLayer(
                        markers: [
                          for (var i = 0; i < orderedStops.length; i++)
                            Marker(
                              point: LatLng(
                                (orderedStops[i]['lat'] as num).toDouble(),
                                (orderedStops[i]['lng'] as num).toDouble(),
                              ),
                              width: 34,
                              height: 34,
                              child: CircleAvatar(
                                backgroundColor: i == orderedStops.length - 1
                                    ? const Color(0xff944216)
                                    : forest,
                                child: Text(
                                  i == orderedStops.length - 1
                                      ? 'D'
                                      : '${i + 1}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const Align(
                        alignment: Alignment.bottomRight,
                        child: ColoredBox(
                          color: Color(0xccffffff),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Text(
                              '© OpenStreetMap contributors',
                              style: TextStyle(fontSize: 10),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < orderedStops.length; i++)
                Text(
                  '${i == orderedStops.length - 1 ? 'D (Delivery)' : '${i + 1} (Pickup)'}: ${orderedStops[i]['label'] ?? ''}',
                  style: const TextStyle(fontSize: 13),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.directions),
            label: const Text('Get Directions'),
            onPressed: () => showDirectionsMenu(dest, dest['label'] as String?),
          ),
        ],
      ),
    );
  }
}
