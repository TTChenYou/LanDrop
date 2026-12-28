import 'package:flutter/services.dart';

import 'transfer_server.dart';

const _contentTypes = {
  'html': 'text/html; charset=utf-8',
  'css': 'text/css; charset=utf-8',
  'js': 'text/javascript; charset=utf-8',
  'svg': 'image/svg+xml; charset=utf-8',
};

/// Loads the browser page that is bundled under `assets/web/`.
Future<WebAssets> loadWebAssets(AssetBundle bundle) async => {
  for (final (route, file) in const [
    ('/', 'index.html'),
    ('/web/style.css', 'style.css'),
    ('/web/messages.js', 'messages.js'),
    ('/web/page.js', 'page.js'),
    ('/web/app.js', 'app.js'),
    ('/web/logo.svg', 'logo.svg'),
  ])
    route: WebAsset(
      _contentTypes[file.split('.').last]!,
      await bundle.loadString('assets/web/$file'),
    ),
};
