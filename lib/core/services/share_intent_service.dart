import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Raw payload delivered from Android's `ACTION_SEND` share intent.
class SharedPayload extends Equatable {
  const SharedPayload({
    required this.type,
    this.text,
    this.subject,
  });

  final String type;
  final String? text;
  final String? subject;

  bool get hasContent =>
      (text != null && text!.trim().isNotEmpty) ||
      (subject != null && subject!.trim().isNotEmpty);

  static SharedPayload? fromChannelMap(dynamic raw) {
    if (raw is! Map) return null;
    final type = (raw['type'] as String? ?? 'text').trim();
    final text = (raw['text'] as String?)?.trim();
    final subject = (raw['subject'] as String?)?.trim();
    final payload = SharedPayload(
      type: type.isEmpty ? 'text' : type,
      text: (text == null || text.isEmpty) ? null : text,
      subject: (subject == null || subject.isEmpty) ? null : subject,
    );
    return payload.hasContent ? payload : null;
  }

  @override
  List<Object?> get props => [type, text, subject];
}

/// Bridges Android `MainActivity` share channels (`MethodChannel` + `EventChannel`)
/// into Dart, failing safely as a no-op on unsupported platforms and tests.
class ShareIntentService {
  ShareIntentService._();

  static final ShareIntentService instance = ShareIntentService._();

  static const MethodChannel _methodChannel =
      MethodChannel('com.lamarlog.lamarlog/share');
  static const EventChannel _eventChannel =
      EventChannel('com.lamarlog.lamarlog/share_events');

  bool get _isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Returns the initial share payload if the app was cold-started via Share.
  Future<SharedPayload?> getInitialShare() async {
    if (!_isSupportedPlatform) return null;
    try {
      final raw = await _methodChannel.invokeMethod<dynamic>('getInitialShare');
      return SharedPayload.fromChannelMap(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Sends LamarLog back to the caller app when a share flow is cancelled.
  Future<void> returnToCallerApp() async {
    if (!_isSupportedPlatform) return;
    try {
      await _methodChannel.invokeMethod<bool>('returnToCallerApp');
    } on MissingPluginException {
      // No-op in tests or non-Android environments.
    } on PlatformException {
      // No-op if platform call fails.
    } catch (_) {}
  }

  /// Broadcasts subsequent share intents received while the app is running.
  Stream<SharedPayload> get shareStream {
    if (!_isSupportedPlatform) return const Stream.empty();
    return _eventChannel
        .receiveBroadcastStream()
        .map(SharedPayload.fromChannelMap)
        .where((p) => p != null)
        .cast<SharedPayload>()
        .handleError((_) {});
  }
}
