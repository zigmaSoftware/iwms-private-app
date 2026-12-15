import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:iwms_private_app/core/api_config.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_self_store.dart';
import 'package:iwms_private_app/core/di.dart';
import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/data/repositories/auth_repository.dart';
import 'package:iwms_private_app/data/repositories/face_config_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// Face enrollment for the supervisor. Captures a front-camera selfie and
/// uploads it to the shared, role-agnostic enrollment endpoint:
///   POST {base}register/  (multipart: emp_id, name, source_image)
///
/// The backend stores it as the reference face against which future
/// `recognize/` punches are matched. Returns `true` on a successful (or
/// already-existing) registration.
///
/// Flow: live camera with an oval guide → Capture → full-screen preview with
/// Retake / Use photo → upload. Nothing is sent until the supervisor accepts
/// the photo.
class SupervisorFaceRegisterScreen extends StatefulWidget {
  const SupervisorFaceRegisterScreen({
    super.key,
    required this.employeeId,
    required this.employeeName,
    this.replaceExisting = false,
  });

  final String employeeId;
  final String employeeName;
  final bool replaceExisting;

  @override
  State<SupervisorFaceRegisterScreen> createState() =>
      _SupervisorFaceRegisterScreenState();
}

class _SupervisorFaceRegisterScreenState
    extends State<SupervisorFaceRegisterScreen> with WidgetsBindingObserver {
  CameraController? _controller;
  bool _initializing = true;
  bool _busy = false;
  bool _needsSettings = false;

  /// Compressed photo awaiting Retake / Use photo.
  XFile? _captured;
  String? _error;
  // Face setup as declared by the server. The backend picks its engine in its
  // own .env, so the capture hint and the "is it usable right now" check come
  // from there rather than being hard-coded per engine in the app.
  FaceConfig _faceConfig = FaceConfig.fallback;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadFaceConfig();
    _initCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _needsSettings) {
      _initCamera();
    }
  }

  Future<void> _loadFaceConfig() async {
    // Never throws (see FaceConfigRepository.load) and never blocks the
    // camera: a backend that can't be reached just leaves the permissive
    // fallback in place, exactly as attendance behaved before this existed.
    final config = await FaceConfigRepository().load(refresh: true);
    if (mounted) setState(() => _faceConfig = config);
  }

  Future<void> _initCamera() async {
    if (mounted) {
      setState(() {
        _initializing = true;
        _error = null;
        _needsSettings = false;
      });
    }

    var status = await Permission.camera.status;
    if (status.isDenied) status = await Permission.camera.request();
    if (!mounted) return;

    if (!status.isGranted) {
      final needsSettings = status.isPermanentlyDenied || status.isRestricted;
      setState(() {
        _initializing = false;
        _needsSettings = needsSettings;
        _error = needsSettings
            ? 'Camera permission is blocked. Enable camera access from app settings to register your face.'
            : 'Camera permission is required to register your face.';
      });
      return;
    }

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('no_camera', 'No camera found on this device.');
      }
      final selected = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        selected,
        ResolutionPreset.high,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _initializing = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = 'Unable to open camera. Please try again.';
        });
      }
    }
  }

  Future<void> _retry() async {
    if (_needsSettings) {
      await openAppSettings();
    } else {
      await _initCamera();
    }
  }

  Future<XFile> _compress(XFile image) async {
    final bytes = await image.readAsBytes();
    final compressed = await FlutterImageCompress.compressWithList(
      bytes,
      minWidth: 960,
      minHeight: 720,
      quality: 88,
    );
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/register_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await file.writeAsBytes(Uint8List.fromList(compressed), flush: true);
    return XFile(file.path);
  }

  Future<String?> _authToken() async {
    final user = await getIt<AuthRepository>().getAuthenticatedUser();
    final token = user?.authToken?.trim();
    return (token == null || token.isEmpty) ? null : token;
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (_busy || controller == null || !controller.value.isInitialized) return;

    setState(() => _busy = true);
    try {
      // Re-check an earlier unavailable result. The backend may have been
      // repaired while this camera screen stayed open, and the repository's
      // normal cached value must not keep registration blocked afterwards.
      if (!_faceConfig.ready) {
        final refreshed = await FaceConfigRepository().load(refresh: true);
        if (!mounted) return;
        setState(() => _faceConfig = refreshed);
        if (!refreshed.ready) {
          _snack(refreshed.reason?.trim().isNotEmpty == true
              ? refreshed.reason!
              : 'Face registration is unavailable right now. Please try again later.');
          return;
        }
      }

      final shot = await controller.takePicture();
      final image = await _compress(shot);
      if (mounted) setState(() => _captured = image);
    } catch (_) {
      _snack('Could not take the photo. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _retake() => setState(() => _captured = null);

  Future<void> _upload() async {
    final image = _captured;
    if (_busy || image == null) return;
    setState(() => _busy = true);
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${ApiConfig.attendanceBase}register/'),
      );
      final token = await _authToken();
      if (token != null) request.headers['Authorization'] = 'Bearer $token';

      if (widget.replaceExisting) request.fields['replace'] = 'true';
      request.fields['emp_id'] = widget.employeeId;
      request.fields['name'] = widget.employeeName;
      request.files
          .add(await http.MultipartFile.fromPath('source_image', image.path));

      final response =
          await request.send().timeout(const Duration(seconds: 45));
      final body = await response.stream
          .bytesToString()
          .timeout(const Duration(seconds: 45));

      if (response.statusCode == 200 || response.statusCode == 201) {
        final result = json.decode(body);
        if (widget.replaceExisting &&
            (result is! Map || result['updated'] != true)) {
          _snack(
              'The server kept your existing face. Face updates require the updated attendance backend.');
          return;
        }
        if (result is Map && result['image'] is String) {
          SupervisorSelfStore.instance
              .acceptRegistration(widget.employeeId, result['image'] as String);
        }
        final message = _message(body) ?? 'Face registered successfully';
        _snack(message, ok: true);
        if (mounted) Navigator.of(context).pop(true);
        return;
      }

      _snack(_message(body) ?? 'Registration failed. Please try again.');
    } catch (_) {
      _snack('Registration failed. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _message(String body) {
    try {
      final data = json.decode(body);
      if (data is Map) {
        for (final key in ['message', 'detail', 'error']) {
          final v = data[key]?.toString().trim();
          if (v != null && v.isNotEmpty) return v;
        }
      }
    } catch (_) {}
    return null;
  }

  void _snack(String msg, {bool ok = false}) {
    if (!mounted) return;
    ok ? AppFlash.success(context, msg) : AppFlash.error(context, msg);
  }

  Widget _preview() {
    if (_error != null) {
      return _AccessView(
        message: _error!,
        actionLabel: _needsSettings ? 'Open Settings' : 'Try Again',
        onAction: _retry,
      );
    }
    if (_initializing) {
      return const Center(
          child: CircularProgressIndicator(color: Colors.white));
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return _AccessView(
        message: 'Camera is not ready. Please try again.',
        actionLabel: 'Try Again',
        onAction: _initCamera,
      );
    }
    final previewSize = controller.value.previewSize;
    final screen = MediaQuery.of(context).size;
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: previewSize?.height ?? screen.width,
        height: previewSize?.width ?? screen.height,
        child: CameraPreview(controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = _controller?.value.isInitialized == true;
    final captured = _captured;
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: captured != null
                ? Image.file(File(captured.path), fit: BoxFit.cover)
                : _preview(),
          ),
          if (captured == null && ready && _error == null)
            const Positioned.fill(
              child: IgnorePointer(child: CustomPaint(painter: _OvalGuide())),
            ),
          // Top bar: close + title + guidance.
          Positioned(
            top: pad.top + 8,
            left: 8,
            right: 8,
            child: Column(
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: SupervisorTheme.minTap,
                      height: SupervisorTheme.minTap,
                      child: IconButton(
                        tooltip: 'Close',
                        icon: const Icon(Icons.close_rounded,
                            color: Colors.white, size: 26),
                        onPressed: _busy
                            ? null
                            : () => Navigator.of(context).pop(false),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        captured == null
                            ? (widget.replaceExisting
                                ? 'Update your face'
                                : 'Register your face')
                            : 'Check your photo',
                        textAlign: TextAlign.center,
                        style: SupervisorText.heading
                            .copyWith(color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: SupervisorTheme.minTap),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    captured == null
                        ? (_faceConfig.guidance ??
                            'Fit only your face inside the oval, in good light')
                        : 'Is your whole face clear, sharp and well lit?',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Bottom actions.
          Positioned(
            left: 16,
            right: 16,
            bottom: pad.bottom + 20,
            child: captured == null
                ? SPrimaryButton(
                    label: 'Capture',
                    icon: Icons.camera_alt_rounded,
                    height: 56,
                    expand: true,
                    onPressed: (!ready || _busy) ? null : _capture,
                  )
                : Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 56,
                          child: OutlinedButton.icon(
                            onPressed: _busy ? null : _retake,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Retake'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(
                                  color: Colors.white70, width: 1.5),
                              textStyle: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700),
                              shape: const RoundedRectangleBorder(
                                borderRadius: SupervisorTheme.controlRadius,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SPrimaryButton(
                          label: 'Use photo',
                          icon: Icons.check_rounded,
                          height: 56,
                          expand: true,
                          busy: _busy,
                          onPressed: _busy ? null : _upload,
                        ),
                      ),
                    ],
                  ),
          ),
          if (_busy && captured != null)
            Positioned.fill(
              child: Container(
                color: Colors.black54,
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: Colors.white),
                      SizedBox(height: 12),
                      Text(
                        'Registering your face…',
                        style: TextStyle(color: Colors.white, fontSize: 16),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Dims the camera outside a centred face oval.
class _OvalGuide extends CustomPainter {
  const _OvalGuide();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * 0.68;
    final h = w * 1.3;
    final oval = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.44),
      width: w,
      height: h,
    );
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(oval);
    canvas.drawPath(
        shade, Paint()..color = Colors.black.withValues(alpha: 0.45));
    canvas.drawOval(
      oval,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Colors.white.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(covariant _OvalGuide oldDelegate) => false;
}

class _AccessView extends StatelessWidget {
  const _AccessView({
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.camera_alt_outlined,
                color: Colors.white, size: 52),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white, fontSize: 16, height: 1.4),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.refresh),
              label: Text(actionLabel),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(180, 48),
                backgroundColor: SupervisorTheme.accent,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
