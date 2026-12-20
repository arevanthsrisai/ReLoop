part of 'main.dart';

const _osmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const _osmAgent = 'app.reloop.marketplace';

// Keep attribution, route lines, markers and photos out of the raster filter.
Widget _mapTiles(BuildContext context) => ColorFiltered(
  colorFilter: context.palette.brightness == Brightness.dark
      ? const ColorFilter.matrix(<double>[
          -.62,
          -.12,
          -.06,
          0,
          220,
          -.09,
          -.63,
          -.08,
          0,
          235,
          -.08,
          -.12,
          -.60,
          0,
          229,
          0,
          0,
          0,
          1,
          0,
        ])
      : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
  child: TileLayer(
    urlTemplate: _osmTileUrl,
    userAgentPackageName: _osmAgent,
    panBuffer: 1,
    keepBuffer: 2,
  ),
);

Widget _osmAttribution(BuildContext context) => Align(
  alignment: Alignment.bottomRight,
  child: ColoredBox(
    color: context.palette.surface.withValues(alpha: .94),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(
        '© OpenStreetMap contributors',
        style: TextStyle(fontSize: 10),
      ),
    ),
  ),
);

Widget _mapControls(
  BuildContext context, {
  required VoidCallback onZoomIn,
  required VoidCallback onZoomOut,
  VoidCallback? onRecenter,
  VoidCallback? onGps,
}) => Positioned(
  top: 8,
  right: 8,
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Material(
        elevation: 2,
        borderRadius: BorderRadius.circular(8),
        color: context.palette.surface,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Zoom in',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.add, size: 20),
              onPressed: onZoomIn,
            ),
            const Divider(height: 1, thickness: 1),
            IconButton(
              tooltip: 'Zoom out',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.remove, size: 20),
              onPressed: onZoomOut,
            ),
            if (onRecenter != null) ...[
              const Divider(height: 1, thickness: 1),
              IconButton(
                tooltip: 'Recenter',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.center_focus_strong, size: 18),
                onPressed: onRecenter,
              ),
            ],
            if (onGps != null) ...[
              const Divider(height: 1, thickness: 1),
              IconButton(
                tooltip: 'Use current GPS',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.my_location, size: 18, color: context.accent),
                onPressed: onGps,
              ),
            ],
          ],
        ),
      ),
    ],
  ),
);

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

  Future<J?> pickLocationDialog({J? initialGeo, String? initialCity}) =>
      showDialog<J>(
        context: context,
        builder: (_) => _LocationPickerDialog(
          initialCenter: _defaultCenter(initialGeo),
          initialGeo: initialGeo,
          initialCity: initialCity,
          send: send,
          formatGeoLabel: formatGeoLabel,
        ),
      );

  Widget marketplaceMapView(
    List<J> rows, {
    required bool isSupply,
    required List<J> samples,
    J? selectedRow,
    required ValueChanged<J> onSelect,
  }) => _MarketplaceMapView(
    rows: rows,
    example: selectedRow != null && samples.contains(selectedRow)
        ? exampleCard(isSupply ? 'supplies' : 'demands', selectedRow)
        : null,
    isSupply: isSupply,
    userGeo: user['geo'] is J ? user['geo'] as J : null,
    userLocation: user['location']?.toString(),
    selectedRow: selectedRow,
    onSelect: onSelect,
    defaultCenter: _defaultCenter,
    distanceKm: distanceKm,
    lotImageUrl: lotImageUrl,
    showFullImage: showFullImage,
    organisation: organisation,
    showDirectionsMenu: showDirectionsMenu,
    onMakeOffer: (r) => transact('bid', r),
    onProposeSale: (r) => transact('proposeSale', r),
    onMatchDemand: (r) => match(r),
    onShowDetails: (r) => showListingDetailDialog(r, isSupply: isSupply),
    onSwitchToList: () => updateState(() {
      mappedTabs.remove(isSupply ? 'supplies' : 'demands');
      mapSelections.remove(isSupply ? 'supplies' : 'demands');
    }),
    canPropose: (r) => cityDemo || !mine(r),
  );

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
    await showDialog<void>(
      context: context,
      builder: (_) => _RouteMapDialog(
        title: title,
        initialStops: validStops,
        optimize: optimize,
        send: send,
        showDirectionsMenu: showDirectionsMenu,
      ),
    );
  }
}

class _LocationPickerDialog extends StatefulWidget {
  const _LocationPickerDialog({
    required this.initialCenter,
    required this.initialGeo,
    required this.initialCity,
    required this.send,
    required this.formatGeoLabel,
  });
  final LatLng initialCenter;
  final J? initialGeo;
  final String? initialCity;
  final Future<J> Function(String, J) send;
  final String Function(J, {String? fallback}) formatGeoLabel;

  @override
  State<_LocationPickerDialog> createState() => _LocationPickerDialogState();
}

class _LocationPickerDialogState extends State<_LocationPickerDialog> {
  final _mapController = MapController();
  late final _searchCtrl = TextEditingController();
  late final _locCtrl = TextEditingController(
    text: (widget.initialGeo?['locality'] ?? '').toString(),
  );
  late final _cityCtrl = TextEditingController(
    text: (widget.initialGeo?['city'] ?? widget.initialCity ?? '').toString(),
  );
  late final _stateCtrl = TextEditingController(
    text: (widget.initialGeo?['state'] ?? '').toString(),
  );
  late final _pinCtrl = TextEditingController(
    text: (widget.initialGeo?['pinCode'] ?? '').toString(),
  );

  late LatLng _pin = widget.initialCenter;
  double _zoom = 13.0;
  bool _searching = false;
  String _statusMsg = '';
  List<J> _results = [];
  Timer? _debounce;
  int _reqSeq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _mapController.dispose();
    _searchCtrl.dispose();
    _locCtrl.dispose();
    _cityCtrl.dispose();
    _stateCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  void _applyResult(J r) {
    final lat = (r['lat'] as num).toDouble();
    final lng = (r['lng'] as num).toDouble();
    setState(() {
      _pin = LatLng(lat, lng);
      _locCtrl.text = (r['locality'] ?? '').toString();
      _cityCtrl.text = (r['city'] ?? '').toString();
      _stateCtrl.text = (r['state'] ?? '').toString();
      _pinCtrl.text = (r['pinCode'] ?? '').toString();
      _results = [];
      _statusMsg = '';
    });
    try {
      _mapController.move(_pin, _zoom < 14 ? 14 : _zoom);
    } catch (_) {}
  }

  Future<void> _searchAddress(String q) async {
    final query = q.trim();
    if (query.length < 3) return;
    final seq = ++_reqSeq;
    setState(() {
      _searching = true;
      _statusMsg = '';
    });
    try {
      final res = await widget.send('geocode', {'query': query});
      if (!mounted || seq != _reqSeq) return;
      final list = ((res['results'] as List?) ?? []).cast<J>();
      setState(() {
        _results = list;
        _statusMsg = list.isEmpty
            ? 'No matching places found. Tap or drag on the map, or enter manually.'
            : '';
      });
    } on FormatException catch (e) {
      if (mounted && seq == _reqSeq) setState(() => _statusMsg = e.message);
    } catch (_) {
      if (mounted && seq == _reqSeq) {
        setState(
          () =>
              _statusMsg = 'Search unavailable. Tap the map or enter manually.',
        );
      }
    } finally {
      if (mounted && seq == _reqSeq) setState(() => _searching = false);
    }
  }

  Future<void> _reversePin(LatLng point) async {
    final seq = ++_reqSeq;
    setState(() {
      _pin = point;
      _searching = true;
      _statusMsg = '';
    });
    try {
      final rev = await widget.send('reverseGeocode', {
        'lat': point.latitude,
        'lng': point.longitude,
      });
      if (!mounted || seq != _reqSeq) return;
      setState(() {
        _locCtrl.text = (rev['locality'] ?? '').toString();
        _cityCtrl.text = (rev['city'] ?? '').toString();
        _stateCtrl.text = (rev['state'] ?? '').toString();
        _pinCtrl.text = (rev['pinCode'] ?? '').toString();
      });
    } catch (_) {
      // Keep coordinates even if reverse lookup fails.
    } finally {
      if (mounted && seq == _reqSeq) setState(() => _searching = false);
    }
  }

  Future<void> _useGps() async {
    final seq = ++_reqSeq;
    setState(() {
      _searching = true;
      _statusMsg = '';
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
      if (!mounted || seq != _reqSeq) return;
      final pt = LatLng(pos.latitude, pos.longitude);
      try {
        _mapController.move(pt, 15);
      } catch (_) {}
      await _reversePin(pt);
    } on FormatException catch (e) {
      if (mounted && seq == _reqSeq) setState(() => _statusMsg = e.message);
    } catch (_) {
      if (mounted && seq == _reqSeq) {
        setState(
          () => _statusMsg =
              'Could not read GPS location. Search or tap the map.',
        );
      }
    } finally {
      if (mounted && seq == _reqSeq) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mapHeight = MediaQuery.sizeOf(context).height < 640 ? 190.0 : 240.0;
    final currentPreview = {
      'lat': double.parse(_pin.latitude.toStringAsFixed(6)),
      'lng': double.parse(_pin.longitude.toStringAsFixed(6)),
      'locality': _locCtrl.text.trim(),
      'city': _cityCtrl.text.trim(),
      'state': _stateCtrl.text.trim(),
      'pinCode': _pinCtrl.text.trim(),
    };
    final previewLabel = widget.formatGeoLabel(
      currentPreview,
      fallback: _cityCtrl.text.trim(),
    );

    return AlertDialog(
      scrollable: true,
      title: const Text('Select location'),
      content: SizedBox(
        width: 540,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Search address, locality or PIN',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (val) {
                      _debounce?.cancel();
                      _debounce = Timer(
                        const Duration(milliseconds: 450),
                        () => _searchAddress(val),
                      );
                    },
                    onSubmitted: _searchAddress,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _searching
                      ? null
                      : () => _searchAddress(_searchCtrl.text),
                  child: const Text('Search'),
                ),
              ],
            ),
            if (_searching) const LinearProgressIndicator(),
            if (_statusMsg.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _statusMsg,
                  style: TextStyle(color: context.caution),
                ),
              ),
            for (final r in _results)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.place_outlined, color: context.accent),
                title: Text(r['label'] ?? ''),
                subtitle: Text(
                  r['displayName'] ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => _applyResult(r),
              ),
            const SizedBox(height: 10),
            SizedBox(
              height: mapHeight,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(
                  children: [
                    FlutterMap(
                      mapController: _mapController,
                      options: MapOptions(
                        backgroundColor: context.palette.surfaceContainer,
                        initialCenter: _pin,
                        initialZoom: _zoom,
                        interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                        ),
                        onPositionChanged: (pos, _) {
                          _zoom = pos.zoom;
                        },
                        onTap: (_, point) => _reversePin(point),
                      ),
                      children: [
                        _mapTiles(context),
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: _pin,
                              width: 40,
                              height: 40,
                              child: GestureDetector(
                                onPanUpdate: (details) {
                                  final camera = _mapController.camera;
                                  final pt = camera.latLngToScreenOffset(_pin);
                                  final moved = camera.screenOffsetToLatLng(
                                    pt + details.delta,
                                  );
                                  setState(() => _pin = moved);
                                },
                                onPanEnd: (_) => _reversePin(_pin),
                                child: Icon(
                                  Icons.location_pin,
                                  color: context.accent,
                                  size: 40,
                                ),
                              ),
                            ),
                          ],
                        ),
                        _osmAttribution(context),
                      ],
                    ),
                    _mapControls(
                      context,
                      onZoomIn: () =>
                          _mapController.move(_pin, (_zoom + 1).clamp(3, 18)),
                      onZoomOut: () =>
                          _mapController.move(_pin, (_zoom - 1).clamp(3, 18)),
                      onRecenter: () => _mapController.move(_pin, 14),
                      onGps: _searching ? null : _useGps,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Selected: ${previewLabel.isEmpty ? 'Tap or drag pin on map' : previewLabel} (${_pin.latitude.toStringAsFixed(4)}, ${_pin.longitude.toStringAsFixed(4)})',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: context.accent,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _locCtrl,
                    decoration: const InputDecoration(labelText: 'Locality'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _cityCtrl,
                    decoration: const InputDecoration(labelText: 'City'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _stateCtrl,
                    decoration: const InputDecoration(labelText: 'State'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _pinCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'PIN code'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (previewLabel.trim().isEmpty) return;
            Navigator.pop(context, {
              'label': previewLabel,
              'geo': currentPreview,
            });
          },
          child: const Text('Confirm location'),
        ),
      ],
    );
  }
}

class _MarketplaceMapView extends StatefulWidget {
  const _MarketplaceMapView({
    required this.rows,
    required this.example,
    required this.isSupply,
    required this.userGeo,
    required this.userLocation,
    required this.selectedRow,
    required this.onSelect,
    required this.defaultCenter,
    required this.distanceKm,
    required this.lotImageUrl,
    required this.showFullImage,
    required this.organisation,
    required this.showDirectionsMenu,
    required this.onMakeOffer,
    required this.onProposeSale,
    required this.onMatchDemand,
    required this.onShowDetails,
    required this.onSwitchToList,
    required this.canPropose,
  });
  final List<J> rows;
  final Widget? example;
  final bool isSupply;
  final J? userGeo;
  final String? userLocation;
  final J? selectedRow;
  final ValueChanged<J> onSelect;
  final LatLng Function(J?) defaultCenter;
  final double? Function(String?, String?) distanceKm;
  final String? Function(String?, {bool thumb}) lotImageUrl;
  final Future<void> Function(String, {String? title, bool isDemo})
  showFullImage;
  final String Function(J) organisation;
  final Future<void> Function(J?, String?) showDirectionsMenu;
  final ValueChanged<J> onMakeOffer;
  final ValueChanged<J> onProposeSale;
  final ValueChanged<J> onMatchDemand;
  final ValueChanged<J> onShowDetails;
  final VoidCallback onSwitchToList;
  final bool Function(J) canPropose;

  @override
  State<_MarketplaceMapView> createState() => _MarketplaceMapViewState();
}

class _MarketplaceMapViewState extends State<_MarketplaceMapView> {
  final _mapController = MapController();
  double _zoom = 11.5;
  int? _viewport;

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  List<List<J>> _clusterRows(List<J> mappable) {
    // Grid-based clustering scaled by zoom so dense areas stay fast and clean.
    if (_zoom >= 14.5) {
      return [
        for (final r in mappable) [r],
      ];
    }
    final cell = _zoom < 10 ? 0.08 : (_zoom < 12 ? 0.03 : 0.012);
    final buckets = <String, List<J>>{};
    for (final r in mappable) {
      final lat = (r['geo']['lat'] as num).toDouble();
      final lng = (r['geo']['lng'] as num).toDouble();
      final key = '${(lat / cell).floor()}:${(lng / cell).floor()}';
      (buckets[key] ??= []).add(r);
    }
    return buckets.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    final mappable = widget.rows
        .where(
          (r) =>
              r['geo'] is J && r['geo']['lat'] is num && r['geo']['lng'] is num,
        )
        .toList();
    final initialCenter = widget.userGeo != null
        ? widget.defaultCenter(widget.userGeo)
        : (mappable.isNotEmpty
              ? widget.defaultCenter(mappable.first['geo'] as J)
              : widget.defaultCenter(null));
    final clusters = _clusterRows(mappable);
    final size = MediaQuery.sizeOf(context);
    final mapHeight = (size.height * .48).clamp(
      210.0,
      size.width < 520 ? 350.0 : 480.0,
    );
    if (mappable.isEmpty) _viewport = null;
    if (mappable.isEmpty) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.location_off_outlined),
          title: const Text('No mapped posts'),
          subtitle: const Text(
            'Switch to List view to see posts without a location pin, or reset your filters.',
          ),
          trailing: TextButton(
            onPressed: widget.onSwitchToList,
            child: const Text('List view'),
          ),
        ),
      );
    }
    final points = [
      for (final r in mappable) widget.defaultCenter(r['geo'] as J),
    ];
    final fit = CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(points),
      padding: const EdgeInsets.all(52),
      maxZoom: 14,
    );
    final viewport = Object.hash(
      size.width,
      size.height,
      Object.hashAll(points),
    );
    if (_viewport != viewport) {
      _viewport = viewport;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _viewport == viewport && widget.rows.isNotEmpty) {
          _mapController.fitCamera(fit);
        }
      });
    }
    final sel = widget.selectedRow;
    final selThumb = sel != null
        ? widget.lotImageUrl(sel['image'] as String?, thumb: true)
        : null;
    final selFull = sel != null
        ? widget.lotImageUrl(sel['image'] as String?, thumb: false)
        : null;
    final selDist = sel != null
        ? widget.distanceKm(widget.userLocation, sel['location']?.toString())
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: mapHeight,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    backgroundColor: context.palette.surfaceContainer,
                    initialCenter: initialCenter,
                    initialZoom: _zoom,
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                    ),
                    onPositionChanged: (pos, _) {
                      if ((pos.zoom - _zoom).abs() >= 0.6) {
                        setState(() => _zoom = pos.zoom);
                      } else {
                        _zoom = pos.zoom;
                      }
                    },
                  ),
                  children: [
                    _mapTiles(context),
                    MarkerLayer(
                      markers: [
                        if (widget.userGeo != null)
                          Marker(
                            point: widget.defaultCenter(widget.userGeo),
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
                        for (final cluster in clusters)
                          if (cluster.length == 1)
                            Marker(
                              point: widget.defaultCenter(
                                cluster.single['geo'] as J,
                              ),
                              width: 38,
                              height: 38,
                              child: GestureDetector(
                                onTap: () => widget.onSelect(cluster.single),
                                child: CircleAvatar(
                                  backgroundColor:
                                      identical(sel, cluster.single)
                                      ? mapDestination
                                      : (widget.isSupply ? forest : mapDemand),
                                  child: Icon(
                                    widget.isSupply
                                        ? Icons.storefront
                                        : Icons.inventory_2_outlined,
                                    color: onBrand,
                                    size: 18,
                                  ),
                                ),
                              ),
                            )
                          else
                            Marker(
                              point: widget.defaultCenter(
                                cluster.first['geo'] as J,
                              ),
                              width: 40,
                              height: 40,
                              child: GestureDetector(
                                onTap: () {
                                  final pt = widget.defaultCenter(
                                    cluster.first['geo'] as J,
                                  );
                                  _mapController.move(
                                    pt,
                                    (_zoom + 2).clamp(3, 17),
                                  );
                                },
                                child: CircleAvatar(
                                  backgroundColor: forest,
                                  child: Text(
                                    '${cluster.length}',
                                    style: const TextStyle(
                                      color: onBrand,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                    _osmAttribution(context),
                  ],
                ),
                _mapControls(
                  context,
                  onZoomIn: () => _mapController.move(
                    _mapController.camera.center,
                    (_zoom + 1).clamp(3, 18),
                  ),
                  onZoomOut: () => _mapController.move(
                    _mapController.camera.center,
                    (_zoom - 1).clamp(3, 18),
                  ),
                  onRecenter: () => _mapController.fitCamera(fit),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            '${mappable.length} of ${widget.rows.length} posts mapped · Tap a group to zoom or a pin for details.',
          ),
        ),
        if (widget.example != null) ...[
          const SizedBox(height: 12),
          widget.example!,
        ] else if (sel != null) ...[
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (selThumb != null && selFull != null) ...[
                    InkWell(
                      onTap: () => widget.showFullImage(
                        selFull,
                        title: (sel['listingTitle'] ?? sel['material'])
                            .toString(),
                        isDemo: !(sel['image'] as String).startsWith('db:'),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          selThumb,
                          width: 64,
                          height: 64,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Icon(
                            Icons.recycling,
                            size: 36,
                            color: context.accent,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "${sel['listingTitle'] ?? sel['material']} · ${sel['kg']} ${sel['unit'] ?? 'kg'}",
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: context.accent,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          "${widget.organisation(sel)} • ${sel['location']}${sel['geo']?['approximate'] == true ? ' (approx. locality)' : ''}${selDist != null ? ' · ~$selDist km' : ''}",
                        ),
                        Text(
                          "₹${sel['price']}/${sel['unit'] ?? 'kg'}${sel['description'] != null && sel['description'].toString().isNotEmpty ? ' · ${sel['description']}' : ''}",
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (!widget.isSupply)
                          Text(
                            _arrangement(sel),
                            style: TextStyle(
                              color: context.accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            TextButton.icon(
                              icon: const Icon(Icons.info_outline),
                              label: const Text('Details'),
                              onPressed: () => widget.onShowDetails(sel),
                            ),
                            TextButton.icon(
                              icon: const Icon(Icons.directions_outlined),
                              label: const Text('Get Directions'),
                              onPressed: () => widget.showDirectionsMenu(
                                sel['geo'] as J?,
                                sel['location'] as String?,
                              ),
                            ),
                            if (widget.isSupply &&
                                (sel['price'] as int? ?? 0) > 0 &&
                                widget.canPropose(sel))
                              OutlinedButton(
                                onPressed: () => widget.onMakeOffer(sel),
                                child: const Text('Make offer'),
                              ),
                            if (!widget.isSupply && widget.canPropose(sel))
                              OutlinedButton(
                                onPressed: () => widget.onProposeSale(sel),
                                child: const Text('Send selling proposal'),
                              ),
                            if (!widget.isSupply)
                              TextButton.icon(
                                icon: const Icon(Icons.hub_outlined),
                                label: const Text('Match suppliers'),
                                onPressed: () => widget.onMatchDemand(sel),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _RouteMapDialog extends StatefulWidget {
  const _RouteMapDialog({
    required this.title,
    required this.initialStops,
    required this.optimize,
    required this.send,
    required this.showDirectionsMenu,
  });
  final String title;
  final List<J> initialStops;
  final bool optimize;
  final Future<J> Function(String, J) send;
  final Future<void> Function(J?, String?) showDirectionsMenu;

  @override
  State<_RouteMapDialog> createState() => _RouteMapDialogState();
}

class _RouteMapDialogState extends State<_RouteMapDialog> {
  final _mapController = MapController();
  late List<J> _stops = widget.initialStops;
  late List<LatLng> _points = [
    for (final s in widget.initialStops)
      LatLng((s['lat'] as num).toDouble(), (s['lng'] as num).toDouble()),
  ];
  bool _loading = true;
  num? _distanceKm;
  int? _durationMin;
  String _distanceType = 'straight_line';
  String _provider = 'Straight-line estimate';
  double _zoom = 12.0;

  @override
  void initState() {
    super.initState();
    _loadRoute();
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitBounds());
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  void _fitBounds() {
    if (_points.length < 2) return;
    try {
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(_points),
          padding: const EdgeInsets.all(42),
        ),
      );
    } catch (_) {}
  }

  Future<void> _loadRoute() async {
    try {
      final res = await widget.send('route', {
        'stops': widget.initialStops,
        'optimize': widget.optimize,
      });
      if (!mounted) return;
      final pts = ((res['points'] as List?) ?? [])
          .map(
            (c) => LatLng((c[0] as num).toDouble(), (c[1] as num).toDouble()),
          )
          .toList();
      setState(() {
        _stops = ((res['stops'] as List?) ?? widget.initialStops).cast<J>();
        if (pts.length >= 2) _points = pts;
        _distanceKm = res['distanceKm'] as num?;
        _durationMin = res['durationMin'] as int?;
        _distanceType = (res['distanceType'] ?? 'straight_line').toString();
        _provider = (res['provider'] ?? 'Haversine estimate').toString();
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitBounds());
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dest = _stops.last;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: SizedBox(
        width: 540,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_loading) const LinearProgressIndicator(),
            if (_distanceKm != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '$_distanceKm km (${_distanceType == 'road' ? 'Road route · $_provider' : 'Straight-line estimate'}) · Est. ${_durationMin ?? '—'} min',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: context.accent,
                  ),
                ),
              ),
            const SizedBox(height: 10),
            SizedBox(
              height: (MediaQuery.sizeOf(context).height * .4).clamp(
                180.0,
                360.0,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(
                  children: [
                    FlutterMap(
                      mapController: _mapController,
                      options: MapOptions(
                        backgroundColor: context.palette.surfaceContainer,
                        initialCenter: _points.first,
                        initialZoom: _zoom,
                        interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                        ),
                        onPositionChanged: (pos, _) => _zoom = pos.zoom,
                      ),
                      children: [
                        _mapTiles(context),
                        if (_points.length >= 2)
                          PolylineLayer(
                            polylines: [
                              Polyline(
                                points: _points,
                                color: context.accent,
                                strokeWidth: 4,
                              ),
                            ],
                          ),
                        MarkerLayer(
                          markers: [
                            for (var i = 0; i < _stops.length; i++)
                              Marker(
                                point: LatLng(
                                  (_stops[i]['lat'] as num).toDouble(),
                                  (_stops[i]['lng'] as num).toDouble(),
                                ),
                                width: 34,
                                height: 34,
                                child: CircleAvatar(
                                  backgroundColor: i == _stops.length - 1
                                      ? mapDestination
                                      : forest,
                                  child: Text(
                                    i == _stops.length - 1 ? 'D' : '${i + 1}',
                                    style: const TextStyle(
                                      color: onBrand,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        _osmAttribution(context),
                      ],
                    ),
                    _mapControls(
                      context,
                      onZoomIn: () => _mapController.move(
                        _mapController.camera.center,
                        (_zoom + 1).clamp(3, 18),
                      ),
                      onZoomOut: () => _mapController.move(
                        _mapController.camera.center,
                        (_zoom - 1).clamp(3, 18),
                      ),
                      onRecenter: _fitBounds,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < _stops.length; i++)
              Text(
                '${i == _stops.length - 1 ? 'D (Delivery)' : '${i + 1} (Pickup)'}: ${_stops[i]['label'] ?? ''}',
                style: const TextStyle(fontSize: 13),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.directions),
          label: const Text('Get Directions'),
          onPressed: () =>
              widget.showDirectionsMenu(dest, dest['label'] as String?),
        ),
      ],
    );
  }
}
