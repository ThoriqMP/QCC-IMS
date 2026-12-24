import 'package:flutter/material.dart';
import 'config/app_config.dart';
import 'models/models.dart';
import 'screens/force_update_screen.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'services/api_client.dart';
import 'services/draft_store.dart';
import 'services/session_store.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
    setState(() {
      _versionInfo = version;
      _versionCheckOffline = offline;
      _currentUser =
          (savedUser != null && savedToken != null && savedToken.isNotEmpty)
              ? savedUser
              : null;
      _loading = false;
    });
  }

  void _onLoginSuccess(UserModel user) {
    setState(() => _currentUser = user);
  }

  Future<void> _onLogout({bool allDevices = false}) async {
    await _api.logout(allDevices: allDevices);
    if (!mounted) return;
    setState(() => _currentUser = null);
  }

  @override
  Widget build(BuildContext context) {
    Widget home;
    if (_loading) {
      home = const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppColors.emerald),
              SizedBox(height: 16),
              Text('Memuat QCC IMS...'),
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
      title: 'QCC IMS — PT Progress Diecast',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: home,
    );
  }
}
