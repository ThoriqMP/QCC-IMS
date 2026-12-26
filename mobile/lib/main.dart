import 'dart:async';
import 'package:flutter/material.dart';
import 'config/app_config.dart';
import 'models/models.dart';
import 'screens/force_update_screen.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'services/api_client.dart';
import 'services/draft_store.dart';
import 'services/push_notification_service.dart';
import 'services/session_store.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await PushNotificationService.initializeApp();
  runApp(const QccImsApp());
}

class QccImsApp extends StatefulWidget {
  const QccImsApp({super.key, this.apiClient, this.sessionStore});

  final ApiClient? apiClient;
  final SessionStore? sessionStore;

  @override
  State<QccImsApp> createState() => _QccImsAppState();
}

class _QccImsAppState extends State<QccImsApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final SessionStore _sessionStore;
  late final ApiClient _api;
  final DraftStore _draftStore = DraftStore();

  bool _loading = true;
  AppVersionModel? _versionInfo;
  bool _versionCheckOffline = false;
  UserModel? _currentUser;

  @override
  void initState() {
    super.initState();
    _sessionStore = widget.sessionStore ?? SessionStore();
    _api = widget.apiClient ?? ApiClient(sessionStore: _sessionStore);
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    AppVersionModel? version;
    bool offline = false;
    try {
      version = await _api.fetchAppVersion();
    } catch (_) {
      offline = true;
    }

    final savedUser = await _sessionStore.getUser();
    final savedToken = await _sessionStore.getAccessToken();

    if (!mounted) return;
    final loggedInUser =
        (savedUser != null && savedToken != null && savedToken.isNotEmpty)
            ? savedUser
            : null;
    setState(() {
      _versionInfo = version;
      _versionCheckOffline = offline;
      _currentUser = loggedInUser;
      _loading = false;
    });
    if (loggedInUser != null) {
      unawaited(
        PushNotificationService.instance.bindAndRegister(
          _api,
          user: loggedInUser,
          navigatorKey: _navigatorKey,
        ),
      );
    }
  }

  void _onLoginSuccess(UserModel user) {
    setState(() => _currentUser = user);
    unawaited(
      PushNotificationService.instance.bindAndRegister(
        _api,
        user: user,
        navigatorKey: _navigatorKey,
      ),
    );
  }

  Future<void> _onLogout({bool allDevices = false}) async {
    await PushNotificationService.instance.unregister();
    await _api.logout(allDevices: allDevices);
    if (!mounted) return;
    setState(() => _currentUser = null);
  }

  @override
  Widget build(BuildContext context) {
    Widget home;
    if (_loading) {
      home = Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/images/logo_ims.png',
                width: 92,
                height: 92,
              ),
              const SizedBox(height: 18),
              const CircularProgressIndicator(color: AppColors.emerald),
              const SizedBox(height: 14),
              const Text(
                'Memuat QCC IMS...',
                style: TextStyle(color: AppColors.textMuted),
              ),
            ],
          ),
        ),
      );
    } else if (_versionInfo != null &&
        _versionInfo!.needsForceUpdate(AppConfig.appVersionCode)) {
      home = ForceUpdateScreen(version: _versionInfo!);
    } else if (_currentUser == null) {
      home = LoginScreen(api: _api, onLoginSuccess: _onLoginSuccess);
    } else {
      home = HomeShell(
        api: _api,
        draftStore: _draftStore,
        user: _currentUser!,
        softUpdateVersion: (_versionInfo != null &&
                _versionInfo!.hasSoftUpdate(AppConfig.appVersionCode))
            ? _versionInfo
            : null,
        offlineVersionWarning: _versionCheckOffline,
        onLogout: _onLogout,
      );
    }

    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'QCC IMS — PT Progress Diecast',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: home,
    );
  }
}
