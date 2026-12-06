import 'package:camera/camera.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'app/app.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Connect to Firebase when real keys are configured in firebase_options.dart.
  // Without them the app still runs, in demo mode (OTP 123456, local storage).
  if (DefaultFirebaseOptions.isConfigured) {
    try {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    } catch (e) {
      debugPrint('Firebase init failed — running in demo mode: $e');
    }
  }

  // Initialize available cameras gracefully
  List<CameraDescription> cameras = [];
  try {
    cameras = await availableCameras();
  } catch (e) {
    debugPrint('Camera Initialization Error: $e');
  }

  runApp(MunicipalApp(cameras: cameras));
}
