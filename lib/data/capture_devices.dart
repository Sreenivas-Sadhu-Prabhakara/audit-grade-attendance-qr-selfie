import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../domain/geo.dart';

/// What the phone's camera and location service managed to produce.
///
/// Both wrappers below report failure as data rather than throwing, because a
/// refused permission or a switched-off GPS is a normal thing that must end up
/// in the record as an exception with a reason — never as a silent pass and
/// never as a crash.

/// A selfie, or the reason there isn't one.
class SelfieResult {
  const SelfieResult.captured(this.bytes) : failure = null;
  const SelfieResult.failed(this.failure) : bytes = null;

  final List<int>? bytes;

  /// What the device said when it produced no photograph.
  final String? failure;

  bool get isCaptured => bytes != null && bytes!.isNotEmpty;
}

/// A position fix, or the reason there isn't one.
class LocationResult {
  const LocationResult.fixed(this.point, this.accuracyMetres) : failure = null;
  const LocationResult.failed(this.failure)
    : point = null,
      accuracyMetres = null;

  final GeoPoint? point;

  /// The accuracy radius the phone itself reported, in metres.
  final double? accuracyMetres;

  final String? failure;

  bool get isFixed => point != null;
}

/// Takes the selfie. Swappable so the app can be driven in a test without a
/// camera.
abstract interface class SelfieCamera {
  Future<SelfieResult> capture();
}

/// Reads the position. Swappable for the same reason.
abstract interface class LocationSource {
  Future<LocationResult> currentFix();
}

/// The real camera, through the platform's own capture screen.
class PlatformSelfieCamera implements SelfieCamera {
  PlatformSelfieCamera({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<SelfieResult> capture() async {
    try {
      final shot = await _picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        // Enough to recognise a face, small enough that a phone can hold a
        // batch's worth. More pixels would be more surveillance data for no
        // audit benefit.
        maxWidth: 1080,
        imageQuality: 70,
      );
      if (shot == null) {
        return const SelfieResult.failed(
          'the camera was closed without taking a photograph',
        );
      }
      final bytes = await shot.readAsBytes();
      if (bytes.isEmpty) {
        return const SelfieResult.failed('the camera returned an empty file');
      }
      return SelfieResult.captured(bytes);
    } on Exception catch (error) {
      return SelfieResult.failed('the camera failed: $error');
    }
  }
}

/// The real location service.
class PlatformLocationSource implements LocationSource {
  const PlatformLocationSource();

  @override
  Future<LocationResult> currentFix() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationResult.failed(
          'location services are switched off on this phone',
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        return const LocationResult.failed('location permission was refused');
      }
      if (permission == LocationPermission.deniedForever) {
        return const LocationResult.failed(
          'location permission is permanently refused for this app',
        );
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 20),
        ),
      );
      return LocationResult.fixed(
        GeoPoint(position.latitude, position.longitude),
        position.accuracy,
      );
    } on TimeoutException catch (_) {
      return const LocationResult.failed(
        'the phone did not produce a fix within twenty seconds',
      );
    } on Exception catch (error) {
      return LocationResult.failed('the location service failed: $error');
    }
  }
}
