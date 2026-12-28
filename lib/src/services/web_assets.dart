import 'package:flutter/services.dart';

import 'transfer_server.dart';

/// Loads the browser page that is bundled under `assets/web/`.
Future<WebAssets> loadWebAssets(AssetBundle bundle) async => {
  '/': WebAsset(
    'text/html; charset=utf-8',
    await bundle.loadString('assets/web/index.html'),
  ),
  '/web/app.js': WebAsset(
    'text/javascript; charset=utf-8',
    await bundle.loadString('assets/web/app.js'),
  ),
  '/web/style.css': WebAsset(
    'text/css; charset=utf-8',
    await bundle.loadString('assets/web/style.css'),
  ),
};
