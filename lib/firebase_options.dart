import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        return android;
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBF6QrSEtyz61W3_02mQ2K3-1133tWSR8M',
    appId: '1:8931913340:android:40740b62d10f13b3e123f9',
    messagingSenderId: '8931913340',
    projectId: 'ennvo-6c01c',
    databaseURL: 'https://ennvo-6c01c-default-rtdb.firebaseio.com',
    storageBucket: 'ennvo-6c01c.firebasestorage.app',
  );

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyDhDRjiwHb5aeC8YJ6-JQDmxlSAVKZQzd0',
    appId: '1:8931913340:web:7c7506d7c2a1ba87e123f9',
    messagingSenderId: '8931913340',
    projectId: 'ennvo-6c01c',
    authDomain: 'ennvo-6c01c.firebaseapp.com',
    databaseURL: 'https://ennvo-6c01c-default-rtdb.firebaseio.com',
    storageBucket: 'ennvo-6c01c.firebasestorage.app',
    measurementId: 'G-3FZM5D6EDG',
  );
}
