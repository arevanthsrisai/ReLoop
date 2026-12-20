import 'package:serverpod/serverpod.dart';
import 'market.dart';

class MarketEndpoint extends Endpoint {
  Future<String> exchange(Session session, String action, String payload) =>
      exchangeMarket(
        action,
        payload,
        localKey: action == 'scan'
            ? session.serverpod.getPassword('groqApiKey')
            : null,
        orsKey:
            (action == 'route' ||
                action == 'agree' ||
                action == 'requestTransport')
            ? session.serverpod.getPassword('orsApiKey')
            : null,
      );
}
