import 'package:flutter/material.dart';

import 'data/attendance_store.dart';
import 'data/capture_devices.dart';
import 'data/local_files.dart';
import 'ui/app_scope.dart';
import 'ui/home_screen.dart';
import 'ui/qr_scanner.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // If the phone will not give the app its own storage, the app still opens
  // and still says so on the first screen, rather than refusing to start or —
  // far worse — recording marks that go nowhere without saying so.
  LocalFiles? files;
  try {
    files = await LocalFiles.open();
  } on Exception {
    files = null;
  }

  final store = AttendanceStore(files);
  await store.load();

  // Deleting selfies past the retention window is done at start-up rather than
  // asked for, because surveillance data nobody remembers to delete is the
  // normal outcome. The records keep their hashes, so the chain still verifies.
  await store.purgeOldSelfies();

  runApp(AttendanceApp(store: store));
}

class AttendanceApp extends StatefulWidget {
  const AttendanceApp({
    required this.store,
    this.scanner,
    this.camera,
    this.location,
    super.key,
  });

  final AttendanceStore store;

  /// Swapped for fakes in tests; the real scanner, camera and location service
  /// on a phone.
  final QrScanner? scanner;
  final SelfieCamera? camera;
  final LocationSource? location;

  @override
  State<AttendanceApp> createState() => _AttendanceAppState();
}

class _AttendanceAppState extends State<AttendanceApp> {
  late final QrScanner _scanner = widget.scanner ?? const PlatformQrScanner();
  late final SelfieCamera _camera = widget.camera ?? PlatformSelfieCamera();
  late final LocationSource _location =
      widget.location ?? const PlatformLocationSource();

  @override
  void dispose() {
    widget.store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StoreScope(
      notifier: widget.store,
      child: DeviceScope(
        scanner: _scanner,
        camera: _camera,
        location: _location,
        child: MaterialApp(
          title: 'Audit-grade attendance',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          home: const HomeScreen(),
        ),
      ),
    );
  }
}
