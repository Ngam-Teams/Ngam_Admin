// =============================================================================
// pwa_reloader_web.dart
// Web/WASM implementation — invokes window.ngamReloadPwa via dart:js_interop
// so `flutter build web --release --wasm` compiles cleanly without `dart:js`.
// =============================================================================

import 'dart:js_interop';

@JS('ngamReloadPwa')
external void _ngamReloadPwa(JSString versionTag);

void reloadWebPwaImpl([String? versionTag]) {
  try {
    _ngamReloadPwa((versionTag ?? '').toJS);
  } catch (_) {}
}
