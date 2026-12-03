import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:iwms_private_app/core/network/permission_error.dart';
import 'package:iwms_private_app/core/ui/app_flash.dart';

/// Turns any error into one sentence a supervisor can act on — never the raw
/// `SupervisorException(code): …` / `DioException [...]` text.
String friendlyError(Object error, {String fallback = 'Something went wrong.'}) {
  // Error text already stored as a string (bloc state, older screens): strip
  // wrapper prefixes like "SupervisorException(...)" / "Exception: ", and
  // fall back when what's left is a technical dump.
  if (error is String) {
    var text = error.trim();
    final wrapped = RegExp(r'^[A-Za-z]*Exception\((.*)\)$', dotAll: true)
        .firstMatch(text);
    if (wrapped != null) text = wrapped.group(1)!.trim();
    text = text.replaceFirst(RegExp(r'^[A-Za-z]*Exception:\s*'), '');
    if (text.length >= 2 &&
        ((text.startsWith("'") && text.endsWith("'")) ||
            (text.startsWith('"') && text.endsWith('"')))) {
      text = text.substring(1, text.length - 1).trim();
    }
    final technical = text.isEmpty ||
        text.contains('DioException') ||
        text.contains('SocketException') ||
        text.contains('Stack') ||
        text.contains('<html') ||
        text.length > 240;
    return technical ? fallback : text;
  }
  // Repository exceptions across the app all carry a human `message`.
  try {
    final dynamic e = error;
    final message = e.message;
    if (message is String && message.trim().isNotEmpty) {
      final text = message.trim();
      // Dio's own message is technical; let describeRequestFailure word it.
      if (error is! DioException) return text;
    }
  } catch (_) {
    // No `message` getter — fall through.
  }
  if (error is SocketException) {
    return 'Cannot reach the server. Check your connection and try again.';
  }
  return describeRequestFailure(error, fallback: fallback);
}

/// Opens the phone dialer for [number]. Shows a flash when there is no
/// number or no dialer.
Future<void> callPhone(BuildContext context, String? number) async {
  final cleaned = (number ?? '').replaceAll(RegExp(r'[^0-9+]'), '');
  if (cleaned.isEmpty) {
    AppFlash.info(context, 'No phone number on file.');
    return;
  }
  final uri = Uri(scheme: 'tel', path: cleaned);
  try {
    final ok = await launchUrl(uri);
    if (!ok && context.mounted) {
      AppFlash.error(context, 'Could not open the dialer.');
    }
  } catch (_) {
    if (context.mounted) AppFlash.error(context, 'Could not open the dialer.');
  }
}

/// Downloads the image at [url] and opens the system share sheet with it
/// (WhatsApp, Drive, Files/"Save to device", printers…).
Future<void> shareImageFromUrl(
  BuildContext context, {
  required String url,
  required String fileName,
  String? text,
}) async {
  if (url.trim().isEmpty) {
    AppFlash.info(context, 'No QR image to share.');
    return;
  }
  try {
    final response = await Dio().get<List<int>>(
      url,
      options: Options(responseType: ResponseType.bytes),
    );
    final bytes = response.data;
    if (bytes == null || bytes.isEmpty) throw StateError('empty');
    final dir = await getTemporaryDirectory();
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
    final ext = url.toLowerCase().contains('.jpg') ||
            url.toLowerCase().contains('.jpeg')
        ? 'jpg'
        : 'png';
    final file = File('${dir.path}/$safeName.$ext');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([XFile(file.path)], text: text);
  } catch (_) {
    if (context.mounted) {
      AppFlash.error(context, 'Could not prepare the QR image. Try again.');
    }
  }
}

/// Shares already-rendered PNG [bytes] (e.g. a captured QR sticker widget).
Future<void> shareImageBytes(
  BuildContext context, {
  required List<int> bytes,
  required String fileName,
  String? text,
}) async {
  try {
    final dir = await getTemporaryDirectory();
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
    final file = File('${dir.path}/$safeName.png');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([XFile(file.path)], text: text);
  } catch (_) {
    if (context.mounted) {
      AppFlash.error(context, 'Could not share the image. Try again.');
    }
  }
}
