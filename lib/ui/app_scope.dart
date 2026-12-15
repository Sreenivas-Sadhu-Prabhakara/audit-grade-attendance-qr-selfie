import 'package:flutter/widgets.dart';

import '../data/attendance_store.dart';
import '../data/capture_devices.dart';
import 'qr_scanner.dart';

/// Hands the attendance document down the widget tree and rebuilds the screens
/// above it when it changes.
///
/// One small [InheritedNotifier] instead of a state-management package: the app
/// has exactly one piece of shared state.
class StoreScope extends InheritedNotifier<AttendanceStore> {
  const StoreScope({
    required AttendanceStore super.notifier,
    required super.child,
    super.key,
  });

  static AttendanceStore of(BuildContext context) {
    final store = context
        .dependOnInheritedWidgetOfExactType<StoreScope>()
        ?.notifier;
    assert(store != null, 'No StoreScope above this widget');
    return store!;
  }

  /// For callbacks that only need to act, not rebuild.
  static AttendanceStore read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<StoreScope>();
    assert(scope?.notifier != null, 'No StoreScope above this widget');
    return scope!.notifier!;
  }
}

/// The scanner, the camera and the location service, handed down so that the
/// app can be driven in a test — and on a desk — without any of the three.
class DeviceScope extends InheritedWidget {
  const DeviceScope({
    required this.scanner,
    required this.camera,
    required this.location,
    required super.child,
    super.key,
  });

  final QrScanner scanner;
  final SelfieCamera camera;
  final LocationSource location;

  static DeviceScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<DeviceScope>();
    assert(scope != null, 'No DeviceScope above this widget');
    return scope!;
  }

  @override
  bool updateShouldNotify(DeviceScope oldWidget) =>
      scanner != oldWidget.scanner ||
      camera != oldWidget.camera ||
      location != oldWidget.location;
}
