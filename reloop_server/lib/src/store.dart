part of 'market.dart';

const _collections = [
  'supplies',
  'demands',
  'trips',
  'offers',
  'orders',
  'hubs',
  'recurringProfiles',
  'partnerships',
];
int _scopeFor(J user, J p, J meta) {
  final id = user['id'] as int;
  if (user['judgingOnly'] == true) return -26;
  if (p['cityDemo'] == true) return -1000 - id;
  if (p['demo'] == true) return id;
  if (meta['judging26']?['host'] == id && p['live'] != true) return -26;
  // Operator-provisioned groups occupy the reserved -999..-100 range.
  final group = user['practiceGroup'];
  if (group != null) {
    if (group is! int || group < -999 || group > -100)
      reject('Invalid rehearsal group');
    return group;
  }
  return 0;
}

// Keep authorization and domain logic in apply(). Hydrate only this workspace.
Future<J> _marketRows(String action, J p) => pool.runTx((tx) async {
  final auth = action == 'login' || action == 'register';
  final readonly =
      action == 'match' ||
      action == 'matchBuyers' ||
      action == 'recurringView' ||
      action == 'priceGuide' ||
      action == 'collectorOpportunities' ||
      action == 'snapshot' && p['cityDemo'] != true;
  final account = auth
      ? text(p, 'email').toLowerCase()
      : hash(text(p, 'token'));
  final data = await tx.execute(
    Sql.named('''SELECT c.meta::text,u.body::text,
 ${readonly ? '0' : "nextval('public.rl_block')"} FROM public.rl_control c
 LEFT JOIN public.rl_person u ON u.${auth ? 'email' : 'session_hash'}=@account
 WHERE c.id=1 AND c.enabled'''),
    parameters: {'account': account},
  );
  if (data.isEmpty) reject('Workspace updating. Please retry.');
  final row = data.first;
  final meta = jsonDecode(row[0] as String) as J;
  final user = row[1] == null ? null : jsonDecode(row[1] as String) as J;
  if (!auth &&
      (user == null ||
          user['expires'] <= DateTime.now().millisecondsSinceEpoch))
    reject('Sign in again');
  final first = row[2] as int;
  final state = <String, dynamic>{
    ...initial(),
    ...meta,
    'next': first,
    'users': [?user],
    if (auth)
      'hyderabadV1:-26':
          true, // Shared fixtures are migrated, never recreated on sign-in.
  };
  final scope = auth ? 0 : _scopeFor(user!, p, meta);
  final accountOnly = auth || action == 'logout';
  if (!accountOnly) {
    if (!readonly) {
      await tx.execute(
        Sql.named(
          'INSERT INTO public.rl_workspace(scope) VALUES (@scope) ON CONFLICT DO NOTHING',
        ),
        parameters: {'scope': scope},
      );
      await tx.execute(
        Sql.named(
          'SELECT scope FROM public.rl_workspace WHERE scope=@scope FOR UPDATE',
        ),
        parameters: {'scope': scope},
      );
    }
    if (_transferActions.contains(action)) {
      // The session could have been revoked while waiting on the workspace.
      final stillSignedIn = await tx.execute(
        Sql.named(
          'SELECT id FROM public.rl_person WHERE id=@uid AND session_hash=@session FOR SHARE',
        ),
        parameters: {'uid': user!['id'], 'session': account},
      );
      if (stillSignedIn.isEmpty) reject('Sign in again');
    }
    // Copy the marked catalog once under the private workspace lock. The source
    // stays read-only; local ownership permits single-user demo interactions.
    if (!readonly &&
        action == 'snapshot' &&
        p['cityDemo'] == true &&
        scope == -1000 - user!['id']) {
      await tx.execute(
        Sql.named(
          r'''WITH batch AS MATERIALIZED (SELECT nextval('public.rl_block') start_id
       WHERE EXISTS(SELECT 1 FROM public.rl_workspace WHERE scope=-308 AND meta->>'catalog'='hyderabad14-v1')
       AND NOT EXISTS(SELECT 1 FROM public.rl_record WHERE scope=@scope AND body->>'catalog'='hyderabad14-v1')),
       copies AS (SELECT start_id+row_number() OVER(ORDER BY id)-1 id_new,kind,body FROM batch CROSS JOIN public.rl_record
          WHERE scope=-308 AND body->>'catalog'='hyderabad14-v1' AND NOT body ? 'catalogEdition')
       INSERT INTO public.rl_record(id,scope,kind,body) SELECT id_new,@scope,kind,body||jsonb_build_object('id',id_new,'scope',CAST(@scope AS bigint),'catalogOwner',body->'owner','owner',CAST(@uid AS bigint)) FROM copies''',
        ),
        parameters: {'scope': scope, 'uid': user['id']},
      );
      // Each edition has its own 256-ID block. Translate every local link,
      // including allocation parts; never replenish an existing private copy.
      await tx.execute(
        Sql.named(r'''
WITH chosen AS MATERIALIZED (
 SELECT id, kind, body FROM public.rl_record WHERE scope=-308 AND body->>'catalog'='hyderabad14-v1' AND body->>'catalogEdition'='activity-v1'
 AND NOT EXISTS (SELECT FROM public.rl_record WHERE scope=@scope AND body->>'catalogEdition'='activity-v1')
), shift AS MATERIALIZED (
 SELECT nextval('public.rl_block')-min(id) AS delta FROM chosen HAVING count(*)>0 AND max(id)-min(id)<256
), copied AS (
 INSERT INTO public.rl_record(id,scope,kind,body)
 SELECT id+delta,@scope,kind,body||jsonb_build_object('id',id+delta,'scope',CAST(@scope AS bigint),'catalogOwner',body->'owner','owner',CASE WHEN kind='recurringProfiles' AND body->>'direction'='Generate' THEN (body->>'owner')::bigint ELSE CAST(@uid AS bigint) END)
 || CASE WHEN kind='orders' THEN jsonb_build_object('buyerId',CAST(@uid AS bigint),'carrier',CAST(@uid AS bigint),'sellerId',CAST(@uid AS bigint),'demandId',(body->>'demandId')::bigint+delta,'tripId',(body->>'tripId')::bigint+delta,'parts',(SELECT jsonb_agg(p||jsonb_build_object('id',(p->>'id')::bigint+delta,'owner',CAST(@uid AS bigint))) FROM jsonb_array_elements(body->'parts') p))
 WHEN kind='partnerships' THEN jsonb_build_object('source',(body->>'source')::bigint+delta,'target',(body->>'target')::bigint+delta,'sourceProfile',(body->'sourceProfile')||jsonb_build_object('scope',CAST(@scope AS bigint),'owner',CAST(@uid AS bigint),'id',(body->>'source')::bigint+delta),'targetProfile',(body->'targetProfile')||jsonb_build_object('scope',CAST(@scope AS bigint),'id',(body->>'target')::bigint+delta)) ELSE '{}'::jsonb END FROM chosen CROSS JOIN shift RETURNING id,scope,kind,body
) INSERT INTO public.rl_allocation SELECT scope,id,(p->>'id')::bigint,(p->>'kg')::int FROM copied CROSS JOIN LATERAL jsonb_array_elements(body->'parts') p WHERE kind='orders'
'''),
        parameters: {'scope': scope, 'uid': user['id']},
      );
    }
    final records = await tx.execute(
      Sql.named(
        '''SELECT kind,body::text FROM public.rl_record WHERE scope=@scope
    UNION ALL SELECT 'meta',meta::text FROM public.rl_workspace WHERE scope=@scope''',
      ),
      parameters: {'scope': scope},
    );
    for (final rec in records) {
      final value = jsonDecode(rec[1] as String);
      if (rec[0] == 'meta') {
        state.addAll(value);
      } else {
        (state[rec[0] as String] ??= []).add(value);
      }
    }
    for (final k in _collections) {
      (state[k] ??= []).sort(
        (a, b) => (a['id'] as int).compareTo(b['id'] as int),
      );
    }
  }
  final prior = <int, String>{
    if (!readonly)
      for (final kind in _collections)
        for (final x in state[kind] ?? []) x['id']: jsonEncode(x),
  };
  // Recheck the actual selected vehicle under the workspace lock, not a cached quote.
  if (action == 'freightApprove') {
    final job = (state['offers'] as List)
        .where((j) => j['id'] == p['jobId'] && j['freight'] == true)
        .firstOrNull;
    if (job?['carrier'] != null) {
      final drivers = await tx.execute(
        Sql.named(
          'SELECT body::text FROM public.rl_person WHERE id=@id FOR SHARE',
        ),
        parameters: {'id': job['carrier']},
      );
      if (drivers.isEmpty) reject('Transporter unavailable');
      final driver = jsonDecode(drivers.single.first as String) as J;
      if (driver['id'] == user!['id']) {
        if (driver['session'] != user['session']) reject('Sign in again');
        state['users'][0] = driver;
      } else {
        state['users'].add(driver);
      }
    }
  }
  final output = apply(state, action, p);
  if (action == 'agree' || action == 'requestTransport') {
    for (final J j in state['offers']) {
      if (j['freight'] == true && !prior.containsKey(j['id']))
        output['_newJob'] = j;
    }
  }
  if (readonly) return output;
  if (state['next'] > first + 256) reject('Batch size exceeded');
  final current = state['users'].first as J;
  if (action == 'register') {
    await tx.execute(
      Sql.named(
        'INSERT INTO public.rl_person(id,body) VALUES (@id,CAST(@body AS jsonb))',
      ),
      parameters: {'id': current['id'], 'body': jsonEncode(current)},
    );
  } else if (jsonEncode(current) != jsonEncode(jsonDecode(row[1] as String))) {
    final updated = await tx.execute(
      Sql.named(
        'UPDATE public.rl_person SET body=CAST(@body AS jsonb) WHERE id=@id AND body=CAST(@prior AS jsonb) RETURNING id',
      ),
      parameters: {
        'id': current['id'],
        'body': jsonEncode(current),
        'prior': row[1],
      },
    );
    if (updated.isEmpty) reject('Account changed. Sign in again.');
  }
  if (accountOnly) return output;
  final changes = [
    for (final kind in _collections)
      for (final x in state[kind] ?? [])
        if (jsonEncode(x) != prior[x['id']]) {'kind': kind, 'body': x},
  ];
  if (changes.isEmpty && action == 'snapshot') return output;
  if (changes.isNotEmpty) {
    final args = {'scope': scope, 'changes': jsonEncode(changes)};
    await tx.execute(
      Sql.named(
        r'''INSERT INTO public.rl_record(id,scope,kind,body)
   SELECT (v->'body'->>'id')::bigint,@scope,v->>'kind',v->'body' FROM jsonb_array_elements(CAST(@changes AS jsonb)) v
   ON CONFLICT(id) DO UPDATE SET body=excluded.body WHERE rl_record.scope=excluded.scope AND rl_record.kind=excluded.kind''',
      ),
      parameters: args,
    );
    if (changes.any((x) => x['kind'] == 'orders')) {
      await tx.execute(
        Sql.named(
          r'''INSERT INTO public.rl_allocation(scope,order_id,listing_id,kg)
    SELECT @scope,(v->'body'->>'id')::bigint,(a->>'id')::bigint,(a->>'kg')::int
    FROM jsonb_array_elements(CAST(@changes AS jsonb)) v CROSS JOIN LATERAL jsonb_array_elements(v->'body'->'parts') a
    WHERE v->>'kind'='orders' AND (a->>'id')::bigint>0 ON CONFLICT(order_id,listing_id) DO UPDATE SET kg=excluded.kg''',
        ),
        parameters: args,
      );
      await tx.execute(
        Sql.named(
          r'''INSERT INTO public.reloop_recovery(state_id,order_id,scope,material,method,kg,recorded_at)
    SELECT 1,(x->>'id')::bigint,@scope,x->>'material',x->>'method',(x->>'kg')::int,(x->>'recoveredAt')::timestamptz
    FROM (SELECT v->'body' AS x FROM jsonb_array_elements(CAST(@changes AS jsonb)) v WHERE v->>'kind'='orders') t
    WHERE COALESCE(x->>'unit','kg')='kg' AND x->>'recoveredAt' IS NOT NULL AND x->>'status'='Delivered' ON CONFLICT DO NOTHING''',
        ),
        parameters: args,
      );
    }
  }
  if (action == 'snapshot' && p['cityDemo'] == true) {
    await tx.execute(
      Sql.named(
        'UPDATE public.rl_workspace SET meta=CAST(@m AS jsonb) WHERE scope=@scope',
      ),
      parameters: {
        'm': jsonEncode({'hyderabadV1:$scope': true}),
        'scope': scope,
      },
    );
  }
  await tx.execute(
    Sql.named(
      'INSERT INTO public.rl_audit(scope,actor,action,record_id) VALUES (@scope,@uid,@action,@id)',
    ),
    parameters: {
      'scope': scope,
      'uid': current['id'],
      'action': _transferActions.contains(action) && output['error'] != null
          ? 'invalidTransfer'
          : action,
      'id': p['orderId'] is int
          ? p['orderId']
          : changes.isEmpty
          ? null
          : changes.last['body']['id'],
    },
  );
  return output;
});
