import 'dart:io';
import 'src/generated/serverpod.dart';
import 'src/web/routes/app_config_route.dart';
import 'src/web/routes/lot_image_route.dart';
void run(List<String> args) async {
 final pod=Serverpod(args);
 pod.webServer.addRoute(AppConfigRoute(apiConfig:pod.config.apiServer),'/config.json');
 pod.webServer.addRoute(LotImageRoute(),'/lot-image');
 final dir=Directory('web/app');
 if(dir.existsSync()) pod.webServer.addRoute(FlutterRoute(dir,enableWasmHeaders:false),'/');
 await pod.start();
}
