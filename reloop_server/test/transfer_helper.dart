import 'package:reloop_server/src/market.dart';
import 'package:test/test.dart';

J handover(
  J Function(String, String, J) call,
  String issuer,
  String scanner,
  int orderId, {
  int? quantity,
}) {
  final order = (call(issuer, 'snapshot', {})['orders'] as List).singleWhere(
    (o) => o['id'] == orderId,
  );
  final step = (order['handoverSteps'] as List).firstWhere(
    (x) => x['canShow'] == true,
  );
  final ref = {
    'orderId': orderId,
    'leg': step['leg'],
    'quantity': quantity ?? step['remaining'],
  };
  final ticket = call(issuer, 'issueTransfer', ref);
  final input = {...ref, 'code': ticket['qr']};
  final review = call(scanner, 'reviewTransfer', input);
  expect(review['quantity'], ref['quantity']);
  return call(scanner, 'confirmTransfer', {
    ...input,
    'reference': review['reference'],
  });
}
