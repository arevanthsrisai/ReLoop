import 'dart:typed_data';
import 'package:postgres/postgres.dart' as pg;
import 'package:serverpod/serverpod.dart';
import '../../market.dart';

class LotImageRoute extends Route {
  LotImageRoute() : super(methods: {Method.get});

  @override
  Future<Result> handleCall(Session session, Request request) async {
    final id = int.tryParse(request.url.queryParameters['id'] ?? '');
    if (id == null || id <= 0) return Response.notFound();
    final thumb = request.url.queryParameters['thumb'] == '1';
    final rows = await pool.execute(
      pg.Sql.named(
        'SELECT ${thumb ? 'thumb' : 'full_data'} FROM public.rl_image WHERE id=@id',
      ),
      parameters: {'id': id},
    );
    if (rows.isEmpty) return Response.notFound();
    final bytes = rows.first.first as Uint8List;
    return Response.ok(
      body: Body.fromData(bytes, mimeType: MimeType('image', 'jpeg')),
      headers: Headers.fromMap({
        'cache-control': ['public, max-age=31536000, immutable'],
      }),
    );
  }
}
