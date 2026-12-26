import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';
import '../models/models.dart';
import '../models/v2_models.dart';
import 'session_store.dart';

class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    required this.statusCode,
    this.details,
    this.isNetworkError = false,
  });

  final String code;
  final String message;
  final int statusCode;
  final dynamic details;
  final bool isNetworkError;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({
    required this.sessionStore,
    http.Client? httpClient,
    String? baseUrl,
  })  : _http = httpClient ?? http.Client(),
        _baseUrl =
            (baseUrl ?? AppConfig.apiBaseUrl).replaceAll(RegExp(r'/+$'), '');

  final SessionStore sessionStore;
  final http.Client _http;
  final String _baseUrl;

  /// Durasi cache data GET (15 menit) agar perpindahan halaman tidak request berulang.
  static const Duration cacheTtl = Duration(minutes: 15);
  final Map<String, ({DateTime fetchedAt, Map<String, dynamic> data})> _cache =
      {};

  /// Bertambah setiap kali ada mutasi lokal atau trigger perubahan data dari pengguna lain.
  final ValueNotifier<int> dataRevision = ValueNotifier<int>(0);

  void invalidateCache({bool notify = true, String? prefix}) {
    if (prefix == null) {
      _cache.clear();
    } else {
      _cache.removeWhere((k, _) => k.startsWith(prefix));
    }
    if (notify) {
      dataRevision.value += 1;
    }
  }

  Future<Map<String, dynamic>> _getJsonCached(
    String path, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final hit = _cache[path];
      if (hit != null && DateTime.now().difference(hit.fetchedAt) < cacheTtl) {
        return hit.data;
      }
    }
    final fresh = await _requestJson('GET', path);
    _cache[path] = (fetchedAt: DateTime.now(), data: fresh);
    return fresh;
  }

  Future<
      ({
        String batchesVersion,
        String itemsVersion,
        String usersVersion,
        String v2StockVersion,
        String v2SjVersion,
        String v2PartsVersion,
      })> fetchSyncVersion() async {
    final json = await _requestJson('GET', '/api/sync/version');
    final data = json['data'] as Map<String, dynamic>;
    return (
      batchesVersion: (data['batches_version'] as String?) ?? '0',
      itemsVersion: (data['items_version'] as String?) ?? '0',
      usersVersion: (data['users_version'] as String?) ?? '0',
      v2StockVersion: (data['v2_stock_version'] as String?) ?? '0',
      v2SjVersion: (data['v2_sj_version'] as String?) ?? '0',
      v2PartsVersion: (data['v2_parts_version'] as String?) ?? '0',
    );
  }

  // =========================================================================
  // API METHODS v2.0 — QC Finish Good, QA Labeling, Surat Jalan & Buku Stok
  // =========================================================================

  Future<List<FgPartModel>> listFgParts({
    String? search,
    bool? isActive,
    bool forceRefresh = false,
  }) async {
    final params = <String, String>{'limit': '200'};
    if (isActive != null) params['is_active'] = isActive.toString();
    if (search != null && search.trim().isNotEmpty) {
      params['search'] = search.trim();
    }
    final qs = Uri(queryParameters: params).query;
    final json =
        await _getJsonCached('/api/fg-parts?$qs', forceRefresh: forceRefresh);
    final list = (json['data'] as List<dynamic>?) ?? [];
    return list
        .map((e) => FgPartModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createFgPart(Map<String, dynamic> payload) async {
    await _requestJson('POST', '/api/fg-parts', body: payload);
    invalidateCache();
  }

  Future<void> updateFgPart(String id, Map<String, dynamic> payload) async {
    await _requestJson('PATCH', '/api/fg-parts/$id', body: payload);
    invalidateCache();
  }

  Future<List<DefectCategoryModel>> listDefectCategories({
    bool forceRefresh = false,
  }) async {
    final json = await _getJsonCached(
      '/api/defect-categories',
      forceRefresh: forceRefresh,
    );
    final list = (json['data'] as List<dynamic>?) ?? [];
    return list
        .map((e) => DefectCategoryModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createDefectCategory({
    required String code,
    required String name,
  }) async {
    await _requestJson(
      'POST',
      '/api/defect-categories',
      body: {'code': code.trim().toUpperCase(), 'name': name.trim()},
    );
    invalidateCache();
  }

  Future<({StockSummaryModel summary, List<DailyPartStockModel> rows})>
      getDailyStock({
    String? search,
    bool onlyWithStock = false,
    bool hasPending = false,
    bool lowReady = false,
    bool forceRefresh = false,
  }) async {
    final params = <String, String>{};
    if (search != null && search.trim().isNotEmpty) {
      params['search'] = search.trim();
    }
    if (onlyWithStock) params['only_with_stock'] = 'true';
    if (hasPending) params['has_pending'] = 'true';
    if (lowReady) params['low_ready'] = 'true';
    final qs = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
    final json = await _getJsonCached(
      '/api/stock/daily$qs',
      forceRefresh: forceRefresh,
    );
    final data = json['data'] as Map<String, dynamic>;
    final summary = StockSummaryModel.fromJson(
      data['summary'] as Map<String, dynamic>,
    );
    final rows = ((data['rows'] as List<dynamic>?) ?? [])
        .map((e) => DailyPartStockModel.fromJson(e as Map<String, dynamic>))
        .toList();
    return (summary: summary, rows: rows);
  }

  Future<
      ({
        DailyPartStockModel part,
        List<StockLedgerEntryModel> ledger,
        List<PartDeliveryHistoryModel> deliveryNotes,
      })> getPartStockDetail(
    String partId, {
    bool forceRefresh = false,
  }) async {
    final json = await _getJsonCached(
      '/api/stock/parts/$partId',
      forceRefresh: forceRefresh,
    );
    final data = json['data'] as Map<String, dynamic>;
    final part = DailyPartStockModel.fromJson(
      data['part'] as Map<String, dynamic>,
    );
    final ledger = ((data['ledger'] as List<dynamic>?) ?? [])
        .map((e) => StockLedgerEntryModel.fromJson(e as Map<String, dynamic>))
        .toList();
    final dns = ((data['delivery_notes'] as List<dynamic>?) ?? [])
        .map(
          (e) => PartDeliveryHistoryModel.fromJson(e as Map<String, dynamic>),
        )
        .toList();
    return (part: part, ledger: ledger, deliveryNotes: dns);
  }

  Future<Map<String, dynamic>> getStockDashboard({
    bool forceRefresh = false,
  }) async {
    final json = await _getJsonCached(
      '/api/stock/dashboard',
      forceRefresh: forceRefresh,
    );
    return json['data'] as Map<String, dynamic>;
  }

  Future<List<DeliveryNoteModel>> listDeliveryNotes({
    String? direction,
    String? search,
    bool forceRefresh = false,
  }) async {
    final params = <String, String>{'limit': '50'};
    if (direction != null) params['direction'] = direction;
    if (search != null && search.trim().isNotEmpty) {
      params['search'] = search.trim();
    }
    final qs = Uri(queryParameters: params).query;
    final json = await _getJsonCached(
      '/api/delivery-notes?$qs',
      forceRefresh: forceRefresh,
    );
    final list = (json['data'] as List<dynamic>?) ?? [];
    return list
        .map((e) => DeliveryNoteModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<QaLabelModel>> listQaLabels({
    String? status,
    String? partId,
    bool forceRefresh = false,
  }) async {
    final params = <String, String>{'limit': '50'};
    if (status != null) params['status'] = status;
    if (partId != null) params['part_id'] = partId;
    final qs = Uri(queryParameters: params).query;
    final json = await _getJsonCached(
      '/api/qa-labels?$qs',
      forceRefresh: forceRefresh,
    );
    final list = (json['data'] as List<dynamic>?) ?? [];
    return list
        .map((e) => QaLabelModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<QaLabelModel> lookupQaLabel({
    String? qrToken,
    String? qaLabelNo,
  }) async {
    final params = <String, String>{};
    if (qrToken != null && qrToken.isNotEmpty) params['qr_token'] = qrToken;
    if (qaLabelNo != null && qaLabelNo.isNotEmpty) {
      params['qa_label_no'] = qaLabelNo;
    }
    final qs = Uri(queryParameters: params).query;
    final json = await _requestJson('GET', '/api/qa-labels/lookup?$qs');
    return QaLabelModel.fromJson(json['data'] as Map<String, dynamic>);
  }

  Future<({String objectPath, String signedUploadUrl})> requestV2UploadUrl({
    required String category, // qc-evidence | sj-revision | fg-part
    required String contentType,
    required int fileSizeBytes,
  }) async {
    final json = await _requestJson(
      'POST',
      '/api/storage/v2-upload-url',
      body: {
        'category': category,
        'content_type': contentType,
        'file_size_bytes': fileSizeBytes,
      },
    );
    final data = json['data'] as Map<String, dynamic>;
    return (
      objectPath: data['object_path'] as String,
      signedUploadUrl: data['signed_upload_url'] as String,
    );
  }

  Future<AppVersionModel> fetchAppVersion() async {
    final json = await _requestJson('GET', '/api/app/version?platform=android',
        authenticated: false);
    return AppVersionModel.fromJson(json['data'] as Map<String, dynamic>);
  }

  Future<void> registerDeviceToken(
    String fcmToken, {
    String? deviceName,
  }) async {
    await _requestJson(
      'POST',
      '/api/devices/register',
      body: {
        'fcm_token': fcmToken,
        'platform': 'android',
        if (deviceName != null && deviceName.isNotEmpty)
          'device_name': deviceName,
      },
    );
  }

  Future<void> unregisterDeviceToken(String fcmToken) async {
    try {
      await _requestJson(
        'POST',
        '/api/devices/unregister',
        body: {'fcm_token': fcmToken},
      );
    } catch (_) {
      // Abaikan jika offline saat logout
    }
  }

  Future<({int unreadCount, List<AppNotificationModel> items})>
      listNotifications({
    String status = 'all', // all | unread | read
    int limit = 50,
    bool forceRefresh = false,
  }) async {
    final qs = Uri(
      queryParameters: {'status': status, 'limit': '$limit'},
    ).query;
    final json = await _getJsonCached(
      '/api/notifications?$qs',
      forceRefresh: forceRefresh,
    );
    final data = json['data'] as Map<String, dynamic>;
    final unread = (data['unread_count'] as num?)?.toInt() ?? 0;
    final rawItems = (data['items'] as List<dynamic>?) ?? [];
    final items = rawItems
        .map((e) => AppNotificationModel.fromJson(e as Map<String, dynamic>))
        .toList();
    return (unreadCount: unread, items: items);
  }

  Future<void> markNotificationRead(String id) async {
    await _requestJson('PATCH', '/api/notifications/$id/read');
    invalidateCache(prefix: '/api/notifications');
  }

  Future<void> markAllNotificationsRead() async {
    await _requestJson('POST', '/api/notifications/read-all');
    invalidateCache(prefix: '/api/notifications');
  }

  Future<UserModel> login(String username, String password) async {
    final json = await _requestJson(
      'POST',
      '/api/auth/login',
      authenticated: false,
      body: {'username': username.trim(), 'password': password},
    );
    final data = json['data'] as Map<String, dynamic>;
    final user = UserModel.fromJson(data['user'] as Map<String, dynamic>);
    await sessionStore.saveSession(
      accessToken: data['access_token'] as String,
      refreshToken: data['refresh_token'] as String,
      user: user,
    );
    return user;
  }

  Future<void> logout({bool allDevices = false}) async {
    final refreshToken = await sessionStore.getRefreshToken();
    try {
      await _requestJson(
        'POST',
        '/api/auth/logout',
        body: {
          if (refreshToken != null) 'refresh_token': refreshToken,
          'all_devices': allDevices,
        },
      );
    } catch (_) {
      // Tetap hapus sesi lokal meski server tidak terjangkau
    } finally {
      await sessionStore.clear();
      invalidateCache(notify: false);
    }
  }

  Future<List<ItemModel>> listItems({
    String? tipe,
    bool? isActive,
    bool forceRefresh = false,
  }) async {
    final params = <String, String>{'limit': '100'};
    if (tipe != null) params['tipe'] = tipe;
    if (isActive != null) params['is_active'] = isActive.toString();
    final qs = Uri(queryParameters: params).query;
    final json = await _getJsonCached(
      '/api/items?$qs',
      forceRefresh: forceRefresh,
    );
    final list = (json['data'] as List<dynamic>?) ?? [];
    return list
        .map((e) => ItemModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createItem(Map<String, dynamic> payload) async {
    await _requestJson('POST', '/api/items', body: payload);
    invalidateCache(prefix: '/api/items');
  }

  Future<void> updateItem(String id, Map<String, dynamic> payload) async {
    await _requestJson('PATCH', '/api/items/$id', body: payload);
    invalidateCache(prefix: '/api/items');
  }

  Future<List<UserModel>> listUsers({bool forceRefresh = false}) async {
    final json = await _getJsonCached(
      '/api/users?limit=100',
      forceRefresh: forceRefresh,
    );
    final list = (json['data'] as List<dynamic>?) ?? [];
    return list
        .map((e) => UserModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createUser(Map<String, dynamic> payload) async {
    await _requestJson('POST', '/api/users', body: payload);
    invalidateCache(prefix: '/api/users');
  }

  Future<void> updateUser(String id, Map<String, dynamic> payload) async {
    await _requestJson('PATCH', '/api/users/$id', body: payload);
    invalidateCache(prefix: '/api/users');
  }

  Future<List<BatchModel>> listBatches({
    String? status,
    String? discrepancyStatus,
    bool? overdue,
    String? month,
    String? itemId,
    String? search,
    bool forceRefresh = false,
  }) async {
    final params = <String, String>{'limit': '50'};
    if (status != null) params['status'] = status;
    if (discrepancyStatus != null) {
      params['discrepancy_status'] = discrepancyStatus;
    }
    if (overdue != null) params['overdue'] = overdue.toString();
    if (month != null && month.trim().isNotEmpty) {
      params['month'] = month.trim();
    }
    if (itemId != null && itemId.trim().isNotEmpty) {
      params['item_id'] = itemId.trim();
    }
    if (search != null && search.trim().isNotEmpty) {
      params['search'] = search.trim();
    }
    final qs = Uri(queryParameters: params).query;
    final json = await _getJsonCached(
      '/api/batches?$qs',
      forceRefresh: forceRefresh,
    );
    final list = (json['data'] as List<dynamic>?) ?? [];
    return list
        .map((e) => BatchModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<({BatchModel batch, List<MovementLogModel> logs})> getBatchDetail(
    String id, {
    bool forceRefresh = false,
  }) async {
    final json = await _getJsonCached(
      '/api/batches/$id',
      forceRefresh: forceRefresh,
    );
    final data = json['data'] as Map<String, dynamic>;
    final batch = BatchModel.fromJson(data['batch'] as Map<String, dynamic>);
    final logsRaw = (data['logs'] as List<dynamic>?) ?? [];
    final logs = logsRaw
        .map((e) => MovementLogModel.fromJson(e as Map<String, dynamic>))
        .toList();
    return (batch: batch, logs: logs);
  }

  Future<({BatchModel batch, List<String> allowedActions})> scanLookup({
    String? qrToken,
    String? batchNo,
  }) async {
    final params = <String, String>{};
    if (qrToken != null && qrToken.isNotEmpty) params['qr_token'] = qrToken;
    if (batchNo != null && batchNo.isNotEmpty) params['batch_no'] = batchNo;
    final qs = Uri(queryParameters: params).query;
    final json = await _requestJson('GET', '/api/scan/lookup?$qs');
    final data = json['data'] as Map<String, dynamic>;
    final batch = BatchModel.fromJson(data['batch'] as Map<String, dynamic>);
    final actions = ((data['allowed_next_actions'] as List<dynamic>?) ?? [])
        .map((e) => e.toString())
        .toList();
    return (batch: batch, allowedActions: actions);
  }

  Future<Map<String, dynamic>> postMutation(
    String path,
    Map<String, dynamic> body, {
    required String idempotencyKey,
  }) async {
    final json = await _requestJson(
      'POST',
      path,
      body: body,
      idempotencyKey: idempotencyKey,
    );
    invalidateCache();
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<({String objectPath, String signedUploadUrl})> requestUploadUrl({
    required String batchId,
    required String stage,
    required String contentType,
    required int fileSizeBytes,
  }) async {
    final json = await _requestJson(
      'POST',
      '/api/storage/upload-url',
      body: {
        'batch_id': batchId,
        'stage': stage,
        'content_type': contentType,
        'file_size_bytes': fileSizeBytes,
      },
    );
    final data = json['data'] as Map<String, dynamic>;
    return (
      objectPath: data['object_path'] as String,
      signedUploadUrl: data['signed_upload_url'] as String,
    );
  }

  Future<({String objectPath, String signedUploadUrl})> requestItemUploadUrl({
    required String contentType,
    required int fileSizeBytes,
  }) async {
    final json = await _requestJson(
      'POST',
      '/api/storage/item-upload-url',
      body: {
        'content_type': contentType,
        'file_size_bytes': fileSizeBytes,
      },
    );
    final data = json['data'] as Map<String, dynamic>;
    return (
      objectPath: data['object_path'] as String,
      signedUploadUrl: data['signed_upload_url'] as String,
    );
  }

  Future<String> requestDownloadUrl(String objectPath) async {
    final qs = Uri(queryParameters: {'path': objectPath}).query;
    final json = await _requestJson('GET', '/api/storage/download-url?$qs');
    final data = json['data'] as Map<String, dynamic>;
    return data['signed_url'] as String;
  }

  Future<DashboardSummaryModel> getDashboardSummary({
    String? from,
    String? to,
    bool forceRefresh = false,
  }) async {
    final params = <String, String>{};
    if (from != null) params['from'] = from;
    if (to != null) params['to'] = to;
    final qs = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
    final json = await _getJsonCached(
      '/api/dashboard/summary$qs',
      forceRefresh: forceRefresh,
    );
    return DashboardSummaryModel.fromJson(json['data'] as Map<String, dynamic>);
  }

  Future<Uint8List> downloadBytes(String path) async {
    final response = await _sendRaw('GET', path, authenticated: true);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes;
    }
    _throwFromResponse(response);
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    bool authenticated = true,
    Map<String, dynamic>? body,
    String? idempotencyKey,
  }) async {
    final response = await _sendRaw(
      method,
      path,
      authenticated: authenticated,
      body: body,
      idempotencyKey: idempotencyKey,
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    _throwFromResponse(response);
  }

  Future<http.Response> _sendRaw(
    String method,
    String path, {
    required bool authenticated,
    Map<String, dynamic>? body,
    String? idempotencyKey,
    bool isRetry = false,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
    };

    if (authenticated) {
      final token = await sessionStore.getAccessToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }

    http.Response response;
    try {
      final future = switch (method) {
        'GET' => _http.get(uri, headers: headers),
        'POST' => _http.post(
            uri,
            headers: headers,
            body: body != null ? jsonEncode(body) : null,
          ),
        'PATCH' => _http.patch(
            uri,
            headers: headers,
            body: body != null ? jsonEncode(body) : null,
          ),
        _ => throw UnsupportedError('Method $method tidak didukung'),
      };
      response = await future.timeout(const Duration(seconds: 20));
    } on SocketException {
      throw const ApiException(
        code: 'NETWORK_ERROR',
        message: 'Koneksi terputus. Periksa sinyal Wi-Fi/seluler Anda.',
        statusCode: 0,
        isNetworkError: true,
      );
    } on TimeoutException {
      throw const ApiException(
        code: 'NETWORK_TIMEOUT',
        message: 'Waktu koneksi habis. Coba lagi saat sinyal stabil.',
        statusCode: 0,
        isNetworkError: true,
      );
    }

    // Auto-refresh saat 401 TOKEN_EXPIRED (sekali saja)
    if (authenticated && !isRetry && response.statusCode == 401) {
      final refreshed = await _tryRefreshToken();
      if (refreshed) {
        return _sendRaw(
          method,
          path,
          authenticated: true,
          body: body,
          idempotencyKey: idempotencyKey,
          isRetry: true,
        );
      }
    }

    return response;
  }

  Future<bool>? _refreshFuture;

  /// Single-flight refresh lock: mencegah race condition saat beberapa request
  /// paralel menerima 401 secara bersamaan (yang sebelumnya memicu rotasi ganda
  /// dan menghapus sesi login).
  Future<bool> _tryRefreshToken() {
    if (_refreshFuture != null) return _refreshFuture!;
    _refreshFuture = _doRefreshToken().whenComplete(() {
      _refreshFuture = null;
    });
    return _refreshFuture!;
  }

  Future<bool> _doRefreshToken() async {
    final refreshToken = await sessionStore.getRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) return false;
    try {
      final uri = Uri.parse('$_baseUrl/api/auth/refresh');
      final res = await _http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': refreshToken}),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 401 || res.statusCode == 403) {
        await sessionStore.clear();
        return false;
      }
      if (res.statusCode != 200) {
        return false;
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final data = json['data'] as Map<String, dynamic>;
      final user = UserModel.fromJson(data['user'] as Map<String, dynamic>);
      await sessionStore.saveSession(
        accessToken: data['access_token'] as String,
        refreshToken: data['refresh_token'] as String,
        user: user,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Never _throwFromResponse(http.Response response) {
    try {
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final err = json['error'] as Map<String, dynamic>?;
      throw ApiException(
        code: (err?['code'] as String?) ?? 'HTTP_${response.statusCode}',
        message: (err?['message'] as String?) ??
            'Permintaan gagal (${response.statusCode}).',
        statusCode: response.statusCode,
        details: err?['details'],
      );
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException(
        code: 'HTTP_${response.statusCode}',
        message: 'Terjadi kesalahan server (${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
  }
}
