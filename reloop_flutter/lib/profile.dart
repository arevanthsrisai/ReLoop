part of 'main.dart';

extension _ProfileFlow on _ExchangeState {
  void openProfile() {
    if (isTransporter) {
      shell.currentState?.select(3);
      return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => profilePage()));
  }

  Widget profilePage({bool embedded = false}) => ProfilePage(
    key: ValueKey(user['id']),
    initialState: state,
    lotImageUrl: lotImageUrl,
    pickLocation: pickLocationDialog,
    onSaveProfile: (payload) async {
      final next = await send('profile', payload);
      if (mounted) {
        updateState(() => state = next);
      }
      return next;
    },
    onUploadImage: (base64Data, mime) async {
      if (base64Data.length <= 240000) {
        return send('uploadImage', {'image': base64Data, 'mime': mime});
      }
      const chunkSize = 240000;
      final total = (base64Data.length / chunkSize).ceil();
      final uploadId = '${DateTime.now().microsecondsSinceEpoch}';
      for (var i = 0; i < total; i++) {
        final start = i * chunkSize;
        final end = (start + chunkSize).clamp(0, base64Data.length);
        await send('uploadImageChunk', {
          'uploadId': uploadId,
          'index': i,
          'total': total,
          'data': base64Data.substring(start, end),
        });
      }
      return send('uploadImageFinish', {'uploadId': uploadId, 'mime': mime});
    },
    onOpenRecurring: () {
      Navigator.of(context).pop();
      openRecurring();
    },
    onSignOut: () {
      if (!embedded) Navigator.of(context).pop();
      signOut();
    },
    onRestartGuide: (simulation || judging)
        ? () {
            if (!embedded) Navigator.of(context).pop();
            restartDemoGuide();
          }
        : null,
  );
}

class ProfilePage extends StatefulWidget {
  final J initialState;
  final String? Function(String? image, {bool thumb}) lotImageUrl;
  final Future<J?> Function({J? initialGeo, String? initialCity}) pickLocation;
  final Future<J> Function(J payload) onSaveProfile;
  final Future<J> Function(String base64Data, String mime) onUploadImage;
  final VoidCallback onOpenRecurring;
  final VoidCallback onSignOut;
  final VoidCallback? onRestartGuide;

  const ProfilePage({
    super.key,
    required this.initialState,
    required this.lotImageUrl,
    required this.pickLocation,
    required this.onSaveProfile,
    required this.onUploadImage,
    required this.onOpenRecurring,
    required this.onSignOut,
    this.onRestartGuide,
  });

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late J _state = widget.initialState;
  late final fleet = {
    ..._fleet(_u),
    'preferredTransport': _u['preferredTransport'] ?? 'Buyer pickup',
  };
  final fleetForm = GlobalKey<FormState>();
  late final _name = TextEditingController(text: '${_u['name'] ?? ''}');
  late final _location = TextEditingController(text: '${_u['location'] ?? ''}');
  late final _phone = TextEditingController(text: '${_u['phone'] ?? ''}');
  late final _bio = TextEditingController(text: '${_u['bio'] ?? ''}');
  late final _vehicle = TextEditingController(text: '${_u['vehicle'] ?? ''}');
  late final _capacity = TextEditingController(
    text: _u['vehicleCapacity'] != null ? '${_u['vehicleCapacity']}' : '',
  );
  late final _serviceAreas = TextEditingController(
    text: '${_u['serviceAreas'] ?? ''}',
  );

  J? _geo;
  String? _avatar;
  bool _removeAvatar = false;
  bool _notifyOffers = true;
  bool _notifyOrders = true;
  bool _approxPublic = true;
  bool _saving = false;
  bool _uploadingPhoto = false;
  String? _feedback;
  bool _isError = false;

  J get _u => _state['user'] is Map ? J.from(_state['user'] as Map) : const {};
  bool get _locked => _state['locked'] == true;
  String get _role => '${_u['role'] ?? 'Household'}';

  @override
  void initState() {
    super.initState();
    _syncFromUser();
  }

  void _syncFromUser() {
    final u = _u;
    _geo = u['geo'] is Map ? J.from(u['geo'] as Map) : null;
    _avatar = u['avatar'] is String ? u['avatar'] as String : null;
    _removeAvatar = false;
    final prefs = u['prefs'] is Map ? J.from(u['prefs'] as Map) : const {};
    _notifyOffers = prefs['notifyOffers'] != false;
    _notifyOrders = prefs['notifyOrders'] != false;
    _approxPublic = prefs['approxPublicLocation'] != false;
  }

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    _phone.dispose();
    _bio.dispose();
    _vehicle.dispose();
    _capacity.dispose();
    _serviceAreas.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadAvatar() async {
    if (_locked) return;
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 85,
    );
    if (picked == null) return;
    setState(() {
      _uploadingPhoto = true;
      _feedback = null;
    });
    try {
      final raw = await picked.readAsBytes();
      final ext = picked.name.toLowerCase();
      final mime = ext.endsWith('.png')
          ? 'image/png'
          : ext.endsWith('.webp')
          ? 'image/webp'
          : 'image/jpeg';
      final up = await widget.onUploadImage(base64Encode(raw), mime);
      final img = up['image'] as String?;
      if (img != null && mounted) {
        setState(() {
          _avatar = img;
          _removeAvatar = false;
        });
        await _save(silentSuccess: false, customMsg: 'Profile photo updated.');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _feedback = 'Photo upload failed: $e';
          _isError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  Future<void> _chooseLocation() async {
    if (_locked) return;
    final picked = await widget.pickLocation(
      initialGeo: _geo,
      initialCity: _location.text.trim(),
    );
    if (picked != null && mounted) {
      setState(() {
        _geo = picked;
        final city = '${picked['locality'] ?? picked['city'] ?? ''}'.trim();
        if (city.isNotEmpty) {
          _location.text = city;
        }
      });
    }
  }

  Future<void> _save({bool silentSuccess = false, String? customMsg}) async {
    if (_locked) {
      setState(() {
        _feedback = 'Shared demo profiles are read-only. Register or sign in to edit your own profile.';
        _isError = true;
      });
      return;
    }
    final name = _name.text.trim();
    final location = _location.text.trim();
    if (_role == 'Transporter' &&
        (fleetForm.currentState?.validate() != true ||
            _phone.text.trim().isEmpty)) {
      setState(() {
        _feedback = 'Check phone and vehicle details.';
        _isError = true;
      });
      return;
    }
    if (name.isEmpty || location.isEmpty) {
      setState(() {
        _feedback = 'Name and city/locality are required.';
        _isError = true;
      });
      return;
    }
    setState(() {
      _saving = true;
      _feedback = null;
    });
    try {
      final payload = <String, dynamic>{
        'name': name,
        'location': location,
        if (_role == 'Transporter') ...{
          ..._fleet(fleet),
          'rate': fleet['rate'] ?? 0,
        },
        if (_role == 'Industry')
          'preferredTransport': fleet['preferredTransport'],
        'phone': _phone.text.trim(),
        'bio': _bio.text.trim(),
        if (_geo != null) 'geo': _geo,
        if (_removeAvatar)
          'removeAvatar': true
        else if (_avatar != null && _avatar!.isNotEmpty)
          'avatar': _avatar,
        if (_role == 'Collector') ...{
          'vehicle': _vehicle.text.trim(),
          'vehicleCapacity': int.tryParse(_capacity.text.trim()) ?? 0,
          'serviceAreas': _serviceAreas.text.trim(),
        },
        'prefs': {
          'notifyOffers': _notifyOffers,
          'notifyOrders': _notifyOrders,
          'approxPublicLocation': _approxPublic,
        },
      };
      final next = await widget.onSaveProfile(payload);
      if (mounted) {
        setState(() {
          _state = next;
          _syncFromUser();
          if (!silentSuccess) {
            _feedback = customMsg ?? 'Profile saved.';
            _isError = false;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _feedback = '$e'.replaceFirst('FormatException: ', '');
          _isError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'RL';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 620;
    final u = _u;
    final avatarUrl = _removeAvatar
        ? null
        : widget.lotImageUrl(_avatar, thumb: true);
    final roleLabel = _role == 'Household' ? 'Individual / Household' : _role;
    final geoSummary = _geo == null
        ? 'No exact map pin set'
        : [
            if ('${_geo!['locality'] ?? ''}'.isNotEmpty) _geo!['locality'],
            if ('${_geo!['city'] ?? ''}'.isNotEmpty) _geo!['city'],
            if ('${_geo!['state'] ?? ''}'.isNotEmpty) _geo!['state'],
            if ('${_geo!['pinCode'] ?? ''}'.isNotEmpty) _geo!['pinCode'],
          ].join(', ');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile & Settings'),
        actions: [
          if (widget.onRestartGuide != null)
            narrow
                ? IconButton(
                    tooltip: 'Restart guide',
                    onPressed: widget.onRestartGuide,
                    icon: const Icon(Icons.explore_outlined),
                  )
                : TextButton.icon(
                    onPressed: widget.onRestartGuide,
                    icon: const Icon(Icons.explore_outlined),
                    label: const Text('Restart guide'),
                  ),
          narrow
              ? IconButton(
                  tooltip: 'Sign out',
                  onPressed: widget.onSignOut,
                  icon: const Icon(Icons.logout),
                )
              : TextButton.icon(
                  onPressed: widget.onSignOut,
                  icon: const Icon(Icons.logout),
                  label: const Text('Sign out'),
                ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: ListView(
            padding: EdgeInsets.all(narrow ? 12 : 24),
            children: [
              const ThemePicker(settings: true),
              if (widget.onRestartGuide != null && !_locked)
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.explore_outlined),
                  title: Text('Demo guide'),
                  subtitle: Text(
                    'Review your role and activity here. Restart the guide to return to the first marketplace step.',
                  ),
                ),
              if (_locked)
                Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: context.cautionSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.caution),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.lock_outline, color: context.caution),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'You are exploring a shared demo account. Profile editing is disabled here so demo data stays consistent for everyone.',
                        ),
                      ),
                    ],
                  ),
                ),
              if (_feedback != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _isError
                        ? context.palette.errorContainer
                        : context.soft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _isError
                          ? context.palette.error
                          : context.accent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _isError
                            ? Icons.error_outline
                            : Icons.check_circle_outline,
                        color: _isError
                            ? context.palette.onErrorContainer
                            : context.accent,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(_feedback!)),
                    ],
                  ),
                ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Wrap(
                    spacing: 20,
                    runSpacing: 16,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          CircleAvatar(
                            radius: 40,
                            backgroundColor: context.soft,
                            backgroundImage: avatarUrl != null
                                ? NetworkImage(avatarUrl)
                                : null,
                            child: avatarUrl == null
                                ? Text(
                                    _initials('${u['name'] ?? ''}'),
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                      color: context.accent,
                                    ),
                                  )
                                : null,
                          ),
                          if (_uploadingPhoto)
                            const Positioned.fill(
                              child: Center(
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                ),
                              ),
                            ),
                        ],
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 220,
                          maxWidth: 460,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${u['name'] ?? ''}',
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                Chip(
                                  avatar: Icon(
                                    _role == 'Collector' ||
                                            _role == 'Transporter'
                                        ? Icons.local_shipping_outlined
                                        : _role == 'Industry'
                                        ? Icons.factory_outlined
                                        : Icons.home_outlined,
                                    size: 16,
                                  ),
                                  label: Text(roleLabel),
                                ),
                                Chip(
                                  avatar: const Icon(
                                    Icons.place_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    '${u['location'] ?? 'Location not set'}',
                                  ),
                                ),
                              ],
                            ),
                            if ('${u['email'] ?? ''}'.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                '${u['email']}',
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(color: context.subdued),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!_locked)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _uploadingPhoto || _saving
                                  ? null
                                  : _pickAndUploadAvatar,
                              icon: const Icon(
                                Icons.photo_camera_outlined,
                                size: 18,
                              ),
                              label: Text(
                                _avatar == null
                                    ? 'Upload photo'
                                    : 'Change photo',
                              ),
                            ),
                            if (_avatar != null && !_removeAvatar)
                              TextButton(
                                onPressed: () => setState(() {
                                  _removeAvatar = true;
                                  _feedback =
                                      'Save changes to remove your photo.';
                                  _isError = false;
                                }),
                                child: const Text('Remove'),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _buildRoleSummaryCard(context),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Account & Location Details',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _name,
                        enabled: !_locked,
                        decoration: const InputDecoration(
                          labelText: 'Full name / Organization name',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _location,
                              enabled: !_locked,
                              decoration: const InputDecoration(
                                labelText: 'City / Locality',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            onPressed: _locked ? null : _chooseLocation,
                            icon: const Icon(Icons.map_outlined),
                            label: const Text('Pick on map'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Map pin: $geoSummary',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: context.subdued),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _phone,
                        enabled: !_locked,
                        keyboardType: TextInputType.phone,
                        decoration: InputDecoration(
                          labelText: _role == 'Transporter'
                              ? 'Contact phone'
                              : 'Phone number (optional)',
                          hintText: '+91 98XXXXXXXX',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _bio,
                        enabled: !_locked,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'About / Notes (optional)',
                          hintText: 'Preferred pickup times or material focus',
                        ),
                      ),
                      if (_role == 'Transporter')
                        AbsorbPointer(
                          absorbing: _locked,
                          child: Form(
                            key: fleetForm,
                            child: _fleetFields(fleet),
                          ),
                        ),
                      if (_role == 'Industry')
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: _preference(fleet),
                        ),
                      if (_role == 'Collector') ...[
                        const SizedBox(height: 16),
                        Text(
                          'Collector Vehicle & Service Area',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            SizedBox(
                              width: 280,
                              child: TextField(
                                controller: _vehicle,
                                enabled: !_locked,
                                decoration: const InputDecoration(
                                  labelText: 'Vehicle type',
                                  hintText: 'e.g. Tata Ace / 3-Wheeler',
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 180,
                              child: TextField(
                                controller: _capacity,
                                enabled: !_locked,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Carrying capacity (kg)',
                                  hintText: '500',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _serviceAreas,
                          enabled: !_locked,
                          decoration: const InputDecoration(
                            labelText: 'Service areas',
                            hintText: 'e.g. Madhapur, Kondapur, Gachibowli',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Notifications & Privacy',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Proposal & counteroffer alerts'),
                        subtitle: const Text(
                          'Notify when a buyer or seller responds to your listings.',
                        ),
                        value: _notifyOffers,
                        onChanged: _locked
                            ? null
                            : (v) => setState(() => _notifyOffers = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Pickup & delivery updates'),
                        subtitle: const Text(
                          'Notify when a trip or order changes handover stage.',
                        ),
                        value: _notifyOrders,
                        onChanged: _locked
                            ? null
                            : (v) => setState(() => _notifyOrders = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Approximate public location'),
                        subtitle: const Text(
                          'Show only locality publicly and reveal exact address only to confirmed transaction participants.',
                        ),
                        value: _approxPublic,
                        onChanged: _locked
                            ? null
                            : (v) => setState(() => _approxPublic = v),
                      ),
                      const SizedBox(height: 14),
                      if (_feedback != null)
                        Semantics(
                          liveRegion: true,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text(
                              _feedback!,
                              style: TextStyle(
                                color: _isError
                                    ? Theme.of(context).colorScheme.error
                                    : context.accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      Wrap(
                        children: [
                          FilledButton.icon(
                            onPressed: (_locked || _saving || _uploadingPhoto)
                                ? null
                                : () => _save(),
                            icon: _saving
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.save_outlined),
                            label: Text(
                              _saving ? 'Saving...' : 'Save profile changes',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRoleSummaryCard(BuildContext context) {
    if (_role == 'Transporter') {
      return const ListTile(
        leading: Icon(Icons.local_shipping_outlined),
        title: Text('Transporter'),
        subtitle: Text(
          'Review job offers under Opportunities and completed revenue under Earnings.',
        ),
      );
    }
    final uid = _u['id'];
    final listings = (_state['listings'] as List? ?? const [])
        .whereType<Map>()
        .where((e) => e['owner'] == uid)
        .toList();
    final orders = (_state['orders'] as List? ?? const [])
        .whereType<Map>()
        .where(
          (e) => e['buyer'] == uid || e['seller'] == uid || e['carrier'] == uid,
        )
        .toList();
    final personal = _state['personal'] is Map
        ? J.from(_state['personal'] as Map)
        : const <String, dynamic>{};
    final collector = _state['collector'] is Map
        ? J.from(_state['collector'] as Map)
        : const <String, dynamic>{};
    final partners = (_state['partnerships'] as List? ?? const [])
        .whereType<Map>()
        .where(
          (e) =>
              e['buyer'] == uid || e['seller'] == uid || e['collector'] == uid,
        )
        .toList();
    final recurring = (_state['recurringProfiles'] as List? ?? const [])
        .whereType<Map>()
        .where((e) => e['owner'] == uid)
        .toList();

    Widget statChip(String label, String value) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: context.soft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800, color: context.accent),
          ),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );

    if (_role == 'Collector') {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Collector Activity & Partners',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  statChip(
                    'Completed collections',
                    '${collector['completedCollections'] ?? 0}',
                  ),
                  statChip(
                    'Total earnings',
                    'INR ${collector['earnings'] ?? 0}',
                  ),
                  statChip('Expenses', 'INR ${collector['expenses'] ?? 0}'),
                  statChip(
                    'Net earnings',
                    'INR ${collector['netEarnings'] ?? 0}',
                  ),
                  statChip(
                    'Transported',
                    '${collector['transportedKg'] ?? 0} kg',
                  ),
                  statChip(
                    'Recurring partners',
                    '${collector['recurringPartners'] ?? partners.length}',
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (_role == 'Industry') {
      final required = recurring
          .where((e) => e['direction'] == 'require')
          .toList();
      final waste = recurring
          .where((e) => e['direction'] == 'generate')
          .toList();
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Industry Material Streams & Partnerships',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: widget.onOpenRecurring,
                    icon: const Icon(Icons.handshake_outlined, size: 18),
                    label: const Text('Manage recurring'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  statChip('Regularly required', '${required.length} streams'),
                  statChip('Regularly generated', '${waste.length} streams'),
                  statChip('Active partnerships', '${partners.length}'),
                  statChip('Transactions', '${orders.length}'),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final activeSupply = listings
        .where((e) => e['type'] == 'supply' && e['status'] == 'open')
        .length;
    final activeDemand = listings
        .where((e) => e['type'] == 'demand' && e['status'] == 'open')
        .length;
    final completedTx =
        ((personal['completedSales'] as num?) ?? 0).toInt() +
        ((personal['completedPurchases'] as num?) ?? 0).toInt();
    final recoveredKg =
        ((personal['soldKg'] as num?) ?? 0).toInt() +
        ((personal['purchasedKg'] as num?) ?? 0).toInt();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Individual Activity & Impact',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                statChip('Active supply', '$activeSupply'),
                statChip('Active demand', '$activeDemand'),
                statChip('Earnings', 'INR ${personal['salesEarnings'] ?? 0}'),
                statChip('Spending', 'INR ${personal['purchaseSpend'] ?? 0}'),
                statChip('Completed', '$completedTx'),
                statChip('Confirmed recovery', '$recoveredKg kg'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
