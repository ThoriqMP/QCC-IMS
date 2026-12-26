import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../models/models.dart';
import '../screens/v2/part_stock_detail_screen.dart';
import 'api_client.dart';

const AndroidNotificationChannel _highPriorityChannel =
    AndroidNotificationChannel(
  'qcc_ims_high_priority',
  'Notifikasi QCC IMS',
  description:
      'Notifikasi real-time Surat Jalan, Inspeksi QC, dan Arahan SPV/Leader.',
  importance: Importance.high,
);

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } catch (_) {}
}

/// Layanan Push Notification Firebase Cloud Messaging (FCM) untuk QCC-IMS.
/// - Mendaftarkan token perangkat ke `POST /api/devices/register` saat login
/// - Mencabut token saat logout (`POST /api/devices/unregister`)
/// - Menampilkan banner notifikasi lokal saat aplikasi terbuka (*foreground*)
/// - Memicu `api.invalidateCache()` agar layar langsung segar secara real-time
/// - Deep-link langsung ke halaman detail part (`PartStockDetailScreen`) saat notifikasi diketuk
class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _firebaseReady = false;
  bool _listenersBound = false;
  ApiClient? _api;
  UserModel? _user;
  GlobalKey<NavigatorState>? _navigatorKey;
  String? _lastRegisteredToken;
  Map<String, dynamic>? _pendingTapData;
  bool _navigating = false;

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;

  /// Inisialisasi Firebase & channel notifikasi lokal di `main()`.
  /// Aman terhadap kegagalan (mis. di lingkungan widget test).
  static Future<void> initializeApp() async {
    try {
      if (kIsWeb || !Platform.isAndroid) return;
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      FirebaseMessaging.onBackgroundMessage(
        firebaseMessagingBackgroundHandler,
      );
      await instance._initLocalNotifications();
      instance._firebaseReady = true;
    } catch (e) {
      debugPrint('[PushNotificationService] Init dilewati: $e');
    }
  }

  Future<void> _initLocalNotifications() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: androidInit);
    await _localNotifications.initialize(
      settings,
      onDidReceiveNotificationResponse: (resp) {
        final raw = resp.payload;
        if (raw == null || raw.isEmpty) return;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            unawaited(_handleNotificationTap(decoded));
          }
        } catch (_) {}
      },
    );

    final androidPlugin =
        _localNotifications.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(_highPriorityChannel);
  }

  /// Panggil saat pengguna sudah login / sesi dipulihkan.
  Future<void> bindAndRegister(
    ApiClient api, {
    required UserModel user,
    required GlobalKey<NavigatorState> navigatorKey,
  }) async {
    _api = api;
    _user = user;
    _navigatorKey = navigatorKey;
    if (!_firebaseReady) return;

    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _sendTokenToServer(token);
      }

      if (!_listenersBound) {
        _listenersBound = true;

        _tokenRefreshSub = messaging.onTokenRefresh.listen((newToken) {
          unawaited(_sendTokenToServer(newToken));
        });

        _foregroundSub = FirebaseMessaging.onMessage.listen((message) {
          _api?.invalidateCache();
          unawaited(_showForegroundBanner(message));
        });

        _openedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
          unawaited(_handleNotificationTap(message.data));
        });

        final initialMsg = await messaging.getInitialMessage();
        if (initialMsg != null) {
          _pendingTapData = Map<String, dynamic>.from(initialMsg.data);
        }
      }

      if (_pendingTapData != null) {
        final data = _pendingTapData!;
        _pendingTapData = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          unawaited(_handleNotificationTap(data));
        });
      }
    } catch (e) {
      debugPrint('[PushNotificationService] Gagal daftar token: $e');
    }
  }

  Future<void> _sendTokenToServer(String token) async {
    final api = _api;
    if (api == null) return;
    try {
      await api.registerDeviceToken(token);
      _lastRegisteredToken = token;
    } catch (e) {
      debugPrint('[PushNotificationService] Register token gagal: $e');
    }
  }

  Future<void> _showForegroundBanner(RemoteMessage message) async {
    final notif = message.notification;
    final title = notif?.title ?? (message.data['title'] as String?);
    final body = notif?.body ?? (message.data['body'] as String?);
    if (title == null && body == null) return;

    try {
      await _localNotifications.show(
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
        title ?? 'QCC IMS',
        body ?? '',
        NotificationDetails(
          android: AndroidNotificationDetails(
            _highPriorityChannel.id,
            _highPriorityChannel.name,
            channelDescription: _highPriorityChannel.description,
            importance: Importance.high,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
          ),
        ),
        payload: jsonEncode(message.data),
      );
    } catch (e) {
      debugPrint('[PushNotificationService] Local notif gagal: $e');
    }
  }

  /// Menangani tap pada notifikasi (foreground, background, maupun terminated)
  /// dan langsung mengarahkan pengguna ke halaman data part terkait.
  Future<void> _handleNotificationTap(Map<String, dynamic> data) async {
    final api = _api;
    final user = _user;
    final nav = _navigatorKey?.currentState;
    if (api == null || user == null || nav == null) {
      _pendingTapData = data;
      return;
    }

    api.invalidateCache();

    final partId = (data['part_id'] as String?)?.trim();
    if (partId == null || partId.isEmpty || _navigating) return;

    _navigating = true;
    try {
      final results = await Future.wait([
        api.getPartStockDetail(partId, forceRefresh: true),
        api.getDailyStock(forceRefresh: true),
      ]);
      final detail = results[0] as ({
        dynamic part,
        dynamic ledger,
        dynamic deliveryNotes,
      });
      final daily = results[1] as ({dynamic summary, dynamic rows});

      final currentNav = _navigatorKey?.currentState;
      if (currentNav == null) return;

      await currentNav.push(
        MaterialPageRoute(
          builder: (_) => PartStockDetailScreen(
            api: api,
            user: user,
            initialPart: detail.part,
            allStockRows: daily.rows,
          ),
        ),
      );
    } catch (e) {
      debugPrint('[PushNotificationService] Deep-link part gagal: $e');
    } finally {
      _navigating = false;
    }
  }

  /// Panggil sebelum logout agar HP ini tidak lagi menerima push untuk akun lama.
  Future<void> unregister() async {
    if (!_firebaseReady) return;
    final api = _api;
    final token = _lastRegisteredToken ??
        await FirebaseMessaging.instance.getToken().catchError((_) => null);
    if (api != null && token != null && token.isNotEmpty) {
      await api.unregisterDeviceToken(token);
    }
    _lastRegisteredToken = null;
    _user = null;
  }

  void dispose() {
    _tokenRefreshSub?.cancel();
    _foregroundSub?.cancel();
    _openedAppSub?.cancel();
  }
}
