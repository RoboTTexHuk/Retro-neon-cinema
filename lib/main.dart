import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, HttpHeaders, HttpClient;
import 'dart:math' as _math;
import 'package:appsflyer_sdk/appsflyer_sdk.dart' as af_core;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel, SystemChrome, SystemUiOverlayStyle;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import 'package:neonretro/pupuffpupuff.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz_zone;



// ============================================================================
// Константы
// ============================================================================
const String kNeonCinemaLoadedOnceKey = 'roulette_loaded_once';
const String kNeonCinemaStatEndpoint = 'https://getgame.portalroullete.bar/stat';
const String kNeonCinemaCachedFcmKey = 'roulette_cached_fcm';

// ============================================================================
// Лёгкие сервисы (без provider/riverpod/secure_storage/logger)
// ============================================================================
class NeonCinemaBarrel {
  static final NeonCinemaBarrel _glowInstance = NeonCinemaBarrel._();
  NeonCinemaBarrel._();
  factory NeonCinemaBarrel() => _glowInstance;

  final Connectivity glowNet = Connectivity();

  void glowLogInfo(Object glowMsg) => debugPrint('[I] $glowMsg');
  void glowLogWarn(Object glowMsg) => debugPrint('[W] $glowMsg');
  void glowLogError(Object glowMsg) => debugPrint('[E] $glowMsg');
}

// ============================================================================
// Сеть/данные: NeonCinemaWire
// ============================================================================
class NeonCinemaWire {
  final NeonCinemaBarrel _neonBarrel = NeonCinemaBarrel();

  Future<bool> isGlowOnline() async {
    final glowConn = await _neonBarrel.glowNet.checkConnectivity();
    return glowConn != ConnectivityResult.none;
  }

  Future<void> postGlowJson(String glowUrl, Map<String, dynamic> glowData) async {
    try {
      await http.post(
        Uri.parse(glowUrl),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(glowData),
      );
    } catch (glowErr) {
      _neonBarrel.glowLogError('postGlowJson error: $glowErr');
    }
  }
}

// ============================================================================
// Досье устройства: NeonCinemaDeck
// ============================================================================
class NeonCinemaDeck {
  String? glowDeviceId;
  String? glowSessionId = 'roulette-one-off';
  String? glowPlatformName; // android/ios
  String? glowOsVersion;
  String? glowAppVersion;
  String? glowLang;
  String? glowTzName;
  bool glowPushEnabled = true;

  Future<void> initGlowDeck() async {
    final glowDeviceInfo = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final glowAndroidInfo = await glowDeviceInfo.androidInfo;
      glowDeviceId = glowAndroidInfo.id;
      glowPlatformName = 'android';
      glowOsVersion = glowAndroidInfo.version.release;
    } else if (Platform.isIOS) {
      final glowIosInfo = await glowDeviceInfo.iosInfo;
      glowDeviceId = glowIosInfo.identifierForVendor;
      glowPlatformName = 'ios';
      glowOsVersion = glowIosInfo.systemVersion;
    }
    final glowPackageInfo = await PackageInfo.fromPlatform();
    glowAppVersion = glowPackageInfo.version;
    glowLang = Platform.localeName.split('_').first;
    glowTzName = tz_zone.local.name;
    glowSessionId = 'roulette-${DateTime.now().millisecondsSinceEpoch}';
  }

  Map<String, dynamic> asGlowMap({String? glowFcm}) => {
    'fcm_token': glowFcm ?? 'missing_token',
    'device_id': glowDeviceId ?? 'missing_id',
    'app_name': 'retroneonquiz',
    'instance_id': glowSessionId ?? 'missing_session',
    'platform': glowPlatformName ?? 'missing_system',
    'os_version': glowOsVersion ?? 'missing_build',
    'app_version': glowAppVersion ?? 'missing_app',
    'language': glowLang ?? 'en',
    'timezone': glowTzName ?? 'UTC',
    'push_enabled': glowPushEnabled,
  };
}

// ============================================================================
// AppsFlyer: NeonCinemaSpy
// ============================================================================
class NeonCinemaSpy {
  af_core.AppsFlyerOptions? _glowOpts;
  af_core.AppsflyerSdk? _glowSdk;

  String glowAfUid = '';
  String glowAfData = '';

  void startGlowSpy({VoidCallback? onGlowUpdate}) {
    final glowCfg = af_core.AppsFlyerOptions(
      afDevKey: 'qsBLmy7dAXDQhowM8V3ca4',
      appId: '6755681349',
      showDebug: true,
      timeToWaitForATTUserAuthorization: 0,
    );
    _glowOpts = glowCfg;
    _glowSdk = af_core.AppsflyerSdk(glowCfg);

    _glowSdk?.initSdk(
      registerConversionDataCallback: true,
      registerOnAppOpenAttributionCallback: true,
      registerOnDeepLinkingCallback: true,
    );
    _glowSdk?.startSDK(
      onSuccess: () => NeonCinemaBarrel().glowLogInfo('NeonCinemaSpy started'),
      onError: (glowCode, glowMsg) => NeonCinemaBarrel().glowLogError('NeonCinemaSpy error $glowCode: $glowMsg'),
    );

    _glowSdk?.onInstallConversionData((glowValue) {
      glowAfData = glowValue.toString();
      onGlowUpdate?.call();
    });

    _glowSdk?.getAppsFlyerUID().then((glowValue) {
      glowAfUid = glowValue.toString();
      onGlowUpdate?.call();
    });
  }
}

// ============================================================================
// Новый неоновый лоадер: NeonDiscoBallLoader (диско-шар спускается на нити сверху и крутится)
// ============================================================================
class NeonDiscoBallLoader extends StatefulWidget {
  const NeonDiscoBallLoader({Key? key}) : super(key: key);

  @override
  State<NeonDiscoBallLoader> createState() => _NeonDiscoBallLoaderState();
}

class _NeonDiscoBallLoaderState extends State<NeonDiscoBallLoader>
    with SingleTickerProviderStateMixin {
  late AnimationController _glowController;
  late Animation<double> _spinAnimation;
  late Animation<double> _descendAnimation;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat();

    _spinAnimation = Tween<double>(begin: 0, end: 2 * 3.141592653589793).animate(
      CurvedAnimation(parent: _glowController, curve: Curves.linear),
    );

    _descendAnimation = Tween<double>(begin: -100, end: 0).animate(
      CurvedAnimation(parent: _glowController, curve: Curves.easeOut),
    );

    _pulseAnimation = Tween<double>(begin: 0.8, end: 1.2).animate(
      CurvedAnimation(parent: _glowController, curve: Curves.easeInOutSine),
    );
  }

  @override
  void dispose() {
    _glowController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _glowController,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                // Нить (линия сверху)
                Positioned(
                  top: 0,
                  child: Container(
                    width: 2,
                    height: MediaQuery.of(context).size.height / 2 + _descendAnimation.value,
                    color: const Color(0xFF00FFC6).withOpacity(0.5),
                  ),
                ),
                // Диско-шар, спускающийся и крутящийся
                Positioned(
                  top: MediaQuery.of(context).size.height / 2 + _descendAnimation.value,
                  child: Transform.rotate(
                    angle: _spinAnimation.value,
                    child: Transform.scale(
                      scale: _pulseAnimation.value,
                      child: Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              const Color(0xFF00FFC6),
                              const Color(0xFF8338EC),
                              const Color(0xFFFF006E),
                            ],
                            stops: const [0.2, 0.6, 1.0],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF00FFC6).withOpacity(0.8),
                              blurRadius: 24,
                              spreadRadius: 8,
                            ),
                            BoxShadow(
                              color: const Color(0xFFFF006E).withOpacity(0.6),
                              blurRadius: 48,
                              spreadRadius: 12,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ============================================================================
// FCM фоновые крики
// ============================================================================
@pragma('vm:entry-point')
Future<void> neonCinemaFcmBg(RemoteMessage glowMsg) async {
  NeonCinemaBarrel().glowLogInfo('bg-fcm: ${glowMsg.messageId}');
  NeonCinemaBarrel().glowLogInfo('bg-data: ${glowMsg.data}');
}

// ============================================================================
// Мост для получения токена через нативный канал: NeonCinemaFcmBridge
// ============================================================================
class NeonCinemaFcmBridge {
  final NeonCinemaBarrel _neonBarrel = NeonCinemaBarrel();
  String? _glowToken;
  final List<void Function(String)> _glowWaiters = [];

  String? get glowToken => _glowToken;

  NeonCinemaFcmBridge() {
    const MethodChannel('com.example.fcm/token').setMethodCallHandler((glowCall) async {
      if (glowCall.method == 'setToken') {
        final String glowStr = glowCall.arguments as String;
        if (glowStr.isNotEmpty) {
          _setGlowToken(glowStr);
        }
      }
    });
    _restoreGlow();
  }

  Future<void> _restoreGlow() async {
    try {
      final glowPrefs = await SharedPreferences.getInstance();
      final glowCached = glowPrefs.getString(kNeonCinemaCachedFcmKey);
      if (glowCached != null && glowCached.isNotEmpty) {
        _setGlowToken(glowCached, notify: false);
      }
    } catch (_) {}
  }

  Future<void> _persistGlow(String glowT) async {
    try {
      final glowPrefs = await SharedPreferences.getInstance();
      await glowPrefs.setString(kNeonCinemaCachedFcmKey, glowT);
    } catch (_) {}
  }

  void _setGlowToken(String glowT, {bool notify = true}) {
    _glowToken = glowT;
    _persistGlow(glowT);
    if (notify) {
      for (final glowCb in List.of(_glowWaiters)) {
        try {
          glowCb(glowT);
        } catch (glowErr) {
          _neonBarrel.glowLogWarn('fcm waiter error: $glowErr');
        }
      }
      _glowWaiters.clear();
    }
  }

  Future<void> waitGlowToken(Function(String glowT) onGlowToken) async {
    try {
      await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true);
      if ((_glowToken ?? '').isNotEmpty) {
        onGlowToken(_glowToken!);
        return;
      }
      _glowWaiters.add(onGlowToken);
    } catch (glowErr) {
      _neonBarrel.glowLogError('waitGlowToken error: $glowErr');
    }
  }
}

// ============================================================================
// Вестибюль (Splash) с неоновым диско-шаром: NeonCinemaHall
// ============================================================================
class NeonCinemaHall extends StatefulWidget {
  const NeonCinemaHall({Key? key}) : super(key: key);

  @override
  State<NeonCinemaHall> createState() => _NeonCinemaHallState();
}

class _NeonCinemaHallState extends State<NeonCinemaHall> {
  final NeonCinemaFcmBridge _glowBridge = NeonCinemaFcmBridge();
  bool _glowOnce = false;
  Timer? _glowFallback;

  @override
  void initState() {
    super.initState();

    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.black,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ));

    _glowBridge.waitGlowToken((glowT) => _goGlow(glowT));
    _glowFallback = Timer(const Duration(seconds: 8), () => _goGlow(''));
  }

  void _goGlow(String glowSig) {
    if (_glowOnce) return;
    _glowOnce = true;
    _glowFallback?.cancel();
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => NeonCinemaHarbor(glowSignal: glowSig)),
    );
  }

  @override
  void dispose() {
    _glowFallback?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Colors.black,
      body: Center(child: NeonDiscoBallLoader()),
    );
  }
}

// ============================================================================
// ViewModel + Courier: NeonCinemaBosun + NeonCinemaCourier
// ============================================================================
class NeonCinemaBosun {
  final NeonCinemaDeck glowDeck;
  final NeonCinemaSpy glowSpy;

  NeonCinemaBosun({required this.glowDeck, required this.glowSpy});

  Map<String, dynamic> glowDeviceMap(String? glowToken) => glowDeck.asGlowMap(glowFcm: glowToken);

  Map<String, dynamic> glowAfMap(String? glowToken) => {
    'content': {
      'af_data': glowSpy.glowAfData,
      'af_id': glowSpy.glowAfUid,
      'fb_app_name': 'retroneonquiz',
      'app_name': 'retroneonquiz',
      'deep': null,
      'bundle_identifier': 'com.neonretro.aolpjg.neonretro',
      'app_version': '1.0.0',
      'apple_id': '6755681349',
      'fcm_token': glowToken ?? 'no_token',
      'device_id': glowDeck.glowDeviceId ?? 'no_device',
      'instance_id': glowDeck.glowSessionId ?? 'no_instance',
      'platform': glowDeck.glowPlatformName ?? 'no_type',
      'os_version': glowDeck.glowOsVersion ?? 'no_os',
      'app_version': glowDeck.glowAppVersion ?? 'no_app',
      'language': glowDeck.glowLang ?? 'en',
      'timezone': glowDeck.glowTzName ?? 'UTC',
      'push_enabled': glowDeck.glowPushEnabled,
      'useruid': glowSpy.glowAfUid,
    },
  };
}

class NeonCinemaCourier {
  final NeonCinemaBosun glowModel;
  final InAppWebViewController Function() getGlowWeb;

  NeonCinemaCourier({required this.glowModel, required this.getGlowWeb});

  Future<void> putGlowDeviceToLocalStorage(String? glowToken) async {
    final glowMap = glowModel.glowDeviceMap(glowToken);
    await getGlowWeb().evaluateJavascript(source: '''
localStorage.setItem('app_data', JSON.stringify(${jsonEncode(glowMap)}));
''');
  }

  Future<void> sendGlowRawToPage(String? glowToken) async {
    final glowPayload = glowModel.glowAfMap(glowToken);
    final glowJsonString = jsonEncode(glowPayload);

    print('load stry' + glowJsonString.toString());
    NeonCinemaBarrel().glowLogInfo('SendGlowRawData: $glowJsonString');
    await getGlowWeb().evaluateJavascript(source: 'sendRawData(${jsonEncode(glowJsonString)});');
  }
}

// ============================================================================
// Переходы/статистика
// ============================================================================
Future<String> neonCinemaFinalUrl(String glowStartUrl, {int maxGlowHops = 10}) async {
  final glowClient = HttpClient();

  try {
    var glowCurrent = Uri.parse(glowStartUrl);
    for (int glowI = 0; glowI < maxGlowHops; glowI++) {
      final glowReq = await glowClient.getUrl(glowCurrent);
      glowReq.followRedirects = false;
      final glowRes = await glowReq.close();
      if (glowRes.isRedirect) {
        final glowLoc = glowRes.headers.value(HttpHeaders.locationHeader);
        if (glowLoc == null || glowLoc.isEmpty) break;
        final glowNext = Uri.parse(glowLoc);
        glowCurrent = glowNext.hasScheme ? glowNext : glowCurrent.resolveUri(glowNext);
        continue;
      }
      return glowCurrent.toString();
    }
    return glowCurrent.toString();
  } catch (glowErr) {
    debugPrint('neonCinemaFinalUrl error: $glowErr');
    return glowStartUrl;
  } finally {
    glowClient.close(force: true);
  }
}

Future<void> neonCinemaPostStat({
  required String glowEvent,
  required int glowTimeStart,
  required String glowUrl,
  required int glowTimeFinish,
  required String glowAppSid,
  int? glowFirstPageLoadTs,
}) async {
  try {
    final glowFinalUrl = await neonCinemaFinalUrl(glowUrl);
    final glowPayload = {
      'event': glowEvent,
      'timestart': glowTimeStart,
      'timefinsh': glowTimeFinish,
      'url': glowFinalUrl,
      'appleID': '6755681349',
      'open_count': '$glowAppSid/$glowTimeStart',
    };

    debugPrint('neonCinemaStat $glowPayload');
    final glowRes = await http.post(
      Uri.parse('$kNeonCinemaStatEndpoint/$glowAppSid'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(glowPayload),
    );
    debugPrint('neonCinemaStat resp=${glowRes.statusCode} body=${glowRes.body}');
  } catch (glowErr) {
    debugPrint('neonCinemaPostStat error: $glowErr');
  }
}

// ============================================================================
// Главный WebView — NeonCinemaHarbor
// ============================================================================
class NeonCinemaHarbor extends StatefulWidget {
  final String? glowSignal;
  const NeonCinemaHarbor({super.key, required this.glowSignal});

  @override
  State<NeonCinemaHarbor> createState() => _NeonCinemaHarborState();
}

class _NeonCinemaHarborState extends State<NeonCinemaHarbor> with WidgetsBindingObserver {
  late InAppWebViewController _glowWeb;
  final String _glowHome = 'https://q.retroneonquiz.online/';

  int _glowHatch = 0;
  DateTime? _glowSleepAt;
  bool _glowVeil = false;
  double _glowWarmProgress = 0.0;
  late Timer _glowWarmTimer;
  final int _glowWarmSecs = 6;
  bool _glowCover = true;

  bool _glowLoadedOnceSent = false;
  int? _glowFirstPageTs;

  NeonCinemaCourier? _glowCourier;
  NeonCinemaBosun? _glowBosun;

  String _glowCurrentUrl = '';
  var _glowStartLoadTs = 0;

  final NeonCinemaDeck _glowDeck = NeonCinemaDeck();
  final NeonCinemaSpy _glowSpy = NeonCinemaSpy();

  final Set<String> _glowSchemes = {
    'tg', 'telegram',
    'whatsapp',
    'viber',
    'skype',
    'fb-messenger',
    'sgnl',
    'tel',
    'mailto',
    'bnl',
  };

  final Set<String> _glowExtHosts = {
    't.me', 'telegram.me', 'telegram.dog',
    'wa.me', 'api.whatsapp.com', 'chat.whatsapp.com',
    'm.me',
    'signal.me',
    'bnl.com', 'www.bnl.com',
    // Новые соцсети
    'facebook.com', 'www.facebook.com', 'm.facebook.com',
    'instagram.com', 'www.instagram.com',
    'twitter.com', 'www.twitter.com',
    'x.com', 'www.x.com',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _glowFirstPageTs = DateTime.now().millisecondsSinceEpoch;

    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _glowCover = false);
    });

    Future.delayed(const Duration(seconds: 7), () {
      if (!mounted) return;
      setState(() => _glowVeil = true);
    });

    _bootGlow();
  }

  Future<void> _loadGlowLoadedFlag() async {
    final glowPrefs = await SharedPreferences.getInstance();
    _glowLoadedOnceSent = glowPrefs.getBool(kNeonCinemaLoadedOnceKey) ?? false;
  }

  Future<void> _saveGlowLoadedFlag() async {
    final glowPrefs = await SharedPreferences.getInstance();
    await glowPrefs.setBool(kNeonCinemaLoadedOnceKey, true);
    _glowLoadedOnceSent = true;
  }

  Future<void> sendGlowLoadedOnce({required String glowUrl, required int glowTimestart}) async {
    if (_glowLoadedOnceSent) {
      debugPrint('Loaded already sent, skip');
      return;
    }
    final glowNow = DateTime.now().millisecondsSinceEpoch;
    await neonCinemaPostStat(
      glowEvent: 'Loaded',
      glowTimeStart: glowTimestart,
      glowTimeFinish: glowNow,
      glowUrl: glowUrl,
      glowAppSid: _glowSpy.glowAfUid,
      glowFirstPageLoadTs: _glowFirstPageTs,
    );
    await _saveGlowLoadedFlag();
  }

  void _bootGlow() {
    _startGlowWarm();
    _wireGlowFcm();
    _glowSpy.startGlowSpy(onGlowUpdate: () => setState(() {}));
    _bindGlowNotificationTap();
    _prepareGlowDeck();

    Future.delayed(const Duration(seconds: 6), () async {
      await _pushGlowDevice();
      await _pushGlowAf();
    });
  }

  void _wireGlowFcm() {
    FirebaseMessaging.onMessage.listen((glowMsg) {
      final glowLink = glowMsg.data['uri'];
      if (glowLink != null) {
        _navigateGlow(glowLink.toString());
      } else {
        _resetGlowHome();
      }
    });
    FirebaseMessaging.onMessageOpenedApp.listen((glowMsg) {
      final glowLink = glowMsg.data['uri'];
      if (glowLink != null) {
        _navigateGlow(glowLink.toString());
      } else {
        _resetGlowHome();
      }
    });
  }

  void _bindGlowNotificationTap() {
    MethodChannel('com.example.fcm/notification').setMethodCallHandler((glowCall) async {
      if (glowCall.method == 'onNotificationTap') {
        final Map<String, dynamic> glowPayload = Map<String, dynamic>.from(glowCall.arguments);
        if (glowPayload['uri'] != null && !glowPayload['uri'].toString().contains('Нет URI')) {
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (context) => WheelTableView(glowPayload['uri'].toString())),
                (route) => false,
          );
        }
      }
    });
  }

  Future<void> _prepareGlowDeck() async {
    try {
      await _glowDeck.initGlowDeck();
      await _askGlowPushPerms();
      _glowBosun = NeonCinemaBosun(glowDeck: _glowDeck, glowSpy: _glowSpy);
      _glowCourier = NeonCinemaCourier(glowModel: _glowBosun!, getGlowWeb: () => _glowWeb);
      await _loadGlowLoadedFlag();
    } catch (glowErr) {
      NeonCinemaBarrel().glowLogError('prepare fail: $glowErr');
    }
  }

  Future<void> _askGlowPushPerms() async {
    FirebaseMessaging glowM = FirebaseMessaging.instance;
    await glowM.requestPermission(alert: true, badge: true, sound: true);
  }

  void _navigateGlow(String glowLink) async {
    try {
      await _glowWeb.loadUrl(urlRequest: URLRequest(url: WebUri(glowLink)));
    } catch (glowErr) {
      NeonCinemaBarrel().glowLogError('navigate error: $glowErr');
    }
  }

  void _resetGlowHome() async {
    Future.delayed(const Duration(seconds: 3), () {
      try {
        _glowWeb.loadUrl(urlRequest: URLRequest(url: WebUri(_glowHome)));
      } catch (_) {}
    });
  }

  Future<void> _pushGlowDevice() async {
    NeonCinemaBarrel().glowLogInfo('TOKEN ship ${widget.glowSignal}');
    try {
      await _glowCourier?.putGlowDeviceToLocalStorage(widget.glowSignal);
    } catch (glowErr) {
      NeonCinemaBarrel().glowLogError('pushGlowDevice error: $glowErr');
    }
  }

  Future<void> _pushGlowAf() async {
    try {
      await _glowCourier?.sendGlowRawToPage(widget.glowSignal);
    } catch (glowErr) {
      NeonCinemaBarrel().glowLogError('pushGlowAf error: $glowErr');
    }
  }

  void _startGlowWarm() {
    int glowN = 0;
    _glowWarmProgress = 0.0;
    _glowWarmTimer = Timer.periodic(const Duration(milliseconds: 100), (glowT) {
      if (!mounted) return;
      setState(() {
        glowN++;
        _glowWarmProgress = glowN / (_glowWarmSecs * 10);
        if (_glowWarmProgress >= 1.0) {
          _glowWarmProgress = 1.0;
          _glowWarmTimer.cancel();
        }
      });
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState glowS) {
    if (glowS == AppLifecycleState.paused) {
      _glowSleepAt = DateTime.now();
    }
    if (glowS == AppLifecycleState.resumed) {
      if (Platform.isIOS && _glowSleepAt != null) {
        final glowNow = DateTime.now();
        final glowDrift = glowNow.difference(_glowSleepAt!);
        if (glowDrift > const Duration(minutes: 25)) {
          _reboardGlow();
        }
      }
      _glowSleepAt = null;
    }
  }

  void _reboardGlow() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => NeonCinemaHarbor(glowSignal: widget.glowSignal)),
            (route) => false,
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _glowWarmTimer.cancel();
    super.dispose();
  }

  // ================== URL helpers ==================
  bool _isGlowBareEmail(Uri glowU) {
    final glowS = glowU.scheme;
    if (glowS.isNotEmpty) return false;
    final glowRaw = glowU.toString();
    return glowRaw.contains('@') && !glowRaw.contains(' ');
  }

  Uri _toGlowMailto(Uri glowU) {
    final glowFull = glowU.toString();
    final glowParts = glowFull.split('?');
    final glowEmail = glowParts.first;
    final glowQp = glowParts.length > 1 ? Uri.splitQueryString(glowParts[1]) : <String, String>{};
    return Uri(scheme: 'mailto', path: glowEmail, queryParameters: glowQp.isEmpty ? null : glowQp);
  }

  bool _isGlowPlatformish(Uri glowU) {
    final glowS = glowU.scheme.toLowerCase();
    if (_glowSchemes.contains(glowS)) return true;

    if (glowS == 'http' || glowS == 'https') {
      final glowH = glowU.host.toLowerCase();
      if (_glowExtHosts.contains(glowH)) return true;
      if (glowH.endsWith('t.me')) return true;
      if (glowH.endsWith('wa.me')) return true;
      if (glowH.endsWith('m.me')) return true;
      if (glowH.endsWith('signal.me')) return true;
      if (glowH.endsWith('facebook.com')) return true;
      if (glowH.endsWith('instagram.com')) return true;
      if (glowH.endsWith('twitter.com')) return true;
      if (glowH.endsWith('x.com')) return true;
    }
    return false;
  }

  String _glowDigits(String glowS) => glowS.replaceAll(RegExp(r'[^0-9+]'), '');

  Uri _glowHttpize(Uri glowU) {
    final glowS = glowU.scheme.toLowerCase();

    if (glowS == 'tg' || glowS == 'telegram') {
      final glowQp = glowU.queryParameters;
      final glowDomain = glowQp['domain'];
      if (glowDomain != null && glowDomain.isNotEmpty) {
        return Uri.https('t.me', '/$glowDomain', {if (glowQp['start'] != null) 'start': glowQp['start']!});
      }
      final glowPath = glowU.path.isNotEmpty ? glowU.path : '';
      return Uri.https('t.me', '/$glowPath', glowU.queryParameters.isEmpty ? null : glowU.queryParameters);
    }

    if ((glowS == 'http' || glowS == 'https') && glowU.host.toLowerCase().endsWith('t.me')) {
      return glowU;
    }

    if (glowS == 'viber') return glowU;

    if (glowS == 'whatsapp') {
      final glowQp = glowU.queryParameters;
      final glowPhone = glowQp['phone'];
      final glowText = glowQp['text'];
      if (glowPhone != null && glowPhone.isNotEmpty) {
        return Uri.https('wa.me', '/${_glowDigits(glowPhone)}', {if (glowText != null && glowText.isNotEmpty) 'text': glowText});
      }
      return Uri.https('wa.me', '/', {if (glowText != null && glowText.isNotEmpty) 'text': glowText});
    }

    if ((glowS == 'http' || glowS == 'https') &&
        (glowU.host.toLowerCase().endsWith('wa.me') || glowU.host.toLowerCase().endsWith('whatsapp.com'))) {
      return glowU;
    }

    if (glowS == 'skype') return glowU;

    if (glowS == 'fb-messenger') {
      final glowPath = glowU.pathSegments.isNotEmpty ? glowU.pathSegments.join('/') : '';
      final glowQp = glowU.queryParameters;
      final glowId = glowQp['id'] ?? glowQp['user'] ?? glowPath;
      if (glowId.isNotEmpty) {
        return Uri.https('m.me', '/$glowId', glowU.queryParameters.isEmpty ? null : glowU.queryParameters);
      }
      return Uri.https('m.me', '/', glowU.queryParameters.isEmpty ? null : glowU.queryParameters);
    }

    if (glowS == 'sgnl') {
      final glowQp = glowU.queryParameters;
      final glowPh = glowQp['phone'];
      final glowUn = glowU.queryParameters['username'];
      if (glowPh != null && glowPh.isNotEmpty) return Uri.https('signal.me', '/#p/${_glowDigits(glowPh)}');
      if (glowUn != null && glowUn.isNotEmpty) return Uri.https('signal.me', '/#u/$glowUn');
      final glowPath = glowU.pathSegments.join('/');
      if (glowPath.isNotEmpty) return Uri.https('signal.me', '/$glowPath', glowU.queryParameters.isEmpty ? null : glowU.queryParameters);
      return glowU;
    }

    if (glowS == 'tel') {
      return Uri.parse('tel:${_glowDigits(glowU.path)}');
    }

    if (glowS == 'mailto') return glowU;

    if (glowS == 'bnl') {
      final glowNewPath = glowU.path.isNotEmpty ? glowU.path : '';
      return Uri.https('bnl.com', '/$glowNewPath', glowU.queryParameters.isEmpty ? null : glowU.queryParameters);
    }

    return glowU;
  }

  Future<bool> _openGlowMailWeb(Uri glowMailto) async {
    final glowU = _glowGmailize(glowMailto);
    return await _openGlowWeb(glowU);
  }

  Uri _glowGmailize(Uri glowM) {
    final glowQp = glowM.queryParameters;
    final glowParams = <String, String>{
      'view': 'cm',
      'fs': '1',
      if (glowM.path.isNotEmpty) 'to': glowM.path,
      if ((glowQp['subject'] ?? '').isNotEmpty) 'su': glowQp['subject']!,
      if ((glowQp['body'] ?? '').isNotEmpty) 'body': glowQp['body']!,
      if ((glowQp['cc'] ?? '').isNotEmpty) 'cc': glowQp['cc']!,
      if ((glowQp['bcc'] ?? '').isNotEmpty) 'bcc': glowQp['bcc']!,
    };
    return Uri.https('mail.google.com', '/mail/', glowParams);
  }

  Future<bool> _openGlowWeb(Uri glowU) async {
    try {
      if (await launchUrl(glowU, mode: LaunchMode.inAppBrowserView)) return true;
      return await launchUrl(glowU, mode: LaunchMode.externalApplication);
    } catch (glowErr) {
      debugPrint('openInAppBrowser error: $glowErr; url=$glowU');
      try {
        return await launchUrl(glowU, mode: LaunchMode.externalApplication);
      } catch (_) {
        return false;
      }
    }
  }

  Future<bool> _openGlowExternal(Uri glowU) async {
    try {
      return await launchUrl(glowU, mode: LaunchMode.externalApplication);
    } catch (glowErr) {
      debugPrint('openExternal error: $glowErr; url=$glowU');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    _bindGlowNotificationTap(); // повторная привязка

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            if (_glowCover)
              const NeonDiscoBallLoader()
            else
              Container(
                color: Colors.black,
                child: Stack(
                  children: [
                    InAppWebView(
                      key: ValueKey(_glowHatch),
                      initialSettings: InAppWebViewSettings(
                        javaScriptEnabled: true,
                        disableDefaultErrorPage: true,
                        mediaPlaybackRequiresUserGesture: false,
                        allowsInlineMediaPlayback: true,
                        allowsPictureInPictureMediaPlayback: true,
                        useOnDownloadStart: true,
                        javaScriptCanOpenWindowsAutomatically: true,
                        useShouldOverrideUrlLoading: true,
                        supportMultipleWindows: true,
                        transparentBackground: true,
                      ),
                      initialUrlRequest: URLRequest(url: WebUri(_glowHome)),
                      onWebViewCreated: (glowC) {
                        _glowWeb = glowC;

                        _glowBosun ??= NeonCinemaBosun(glowDeck: _glowDeck, glowSpy: _glowSpy);
                        _glowCourier ??= NeonCinemaCourier(glowModel: _glowBosun!, getGlowWeb: () => _glowWeb);

                        _glowWeb.addJavaScriptHandler(
                          handlerName: 'onServerResponse',
                          callback: (glowArgs) {
                            try {
                              final glowSaved = glowArgs.isNotEmpty &&
                                  glowArgs[0] is Map &&
                                  glowArgs[0]['savedata'].toString() == 'true';
                            print("Growload "+glowArgs[0]['savedata'].toString());
                              if (glowSaved) {
                                // Placeholder for savedata flag
                              }
                            } catch (_) {}
                            if (glowArgs.isEmpty) return null;
                            try {
                              return glowArgs.reduce((curr, next) => curr + next);
                            } catch (_) {
                              return glowArgs.first;
                            }
                          },
                        );
                      },
                      onLoadStart: (glowC, glowU) async {
                        setState(() {
                          _glowStartLoadTs = DateTime.now().millisecondsSinceEpoch;
                        });
                        final glowV = glowU;
                        if (glowV != null) {
                          if (_isGlowBareEmail(glowV)) {
                            try {
                              await glowC.stopLoading();
                            } catch (_) {}
                            final glowMailto = _toGlowMailto(glowV);
                            await _openGlowMailWeb(glowMailto);
                            return;
                          }
                          final glowSch = glowV.scheme.toLowerCase();
                          if (glowSch != 'http' && glowSch != 'https') {
                            try {
                              await glowC.stopLoading();
                            } catch (_) {}
                          }
                        }
                      },
                      onLoadError: (glowController, glowUrl, glowCode, glowMessage) async {
                        final glowNow = DateTime.now().millisecondsSinceEpoch;
                        final glowEv = 'InAppWebViewError(code=$glowCode, message=$glowMessage)';
                        await neonCinemaPostStat(
                          glowEvent: glowEv,
                          glowTimeStart: glowNow,
                          glowTimeFinish: glowNow,
                          glowUrl: glowUrl?.toString() ?? '',
                          glowAppSid: _glowSpy.glowAfUid,
                          glowFirstPageLoadTs: _glowFirstPageTs,
                        );
                      },
                      onReceivedHttpError: (glowController, glowRequest, glowErrorResponse) async {
                        final glowNow = DateTime.now().millisecondsSinceEpoch;
                        final glowEv = 'HTTPError(status=${glowErrorResponse.statusCode}, reason=${glowErrorResponse.reasonPhrase})';
                        await neonCinemaPostStat(
                          glowEvent: glowEv,
                          glowTimeStart: glowNow,
                          glowTimeFinish: glowNow,
                          glowUrl: glowRequest.url?.toString() ?? '',
                          glowAppSid: _glowSpy.glowAfUid,
                          glowFirstPageLoadTs: _glowFirstPageTs,
                        );
                      },
                      onReceivedError: (glowController, glowRequest, glowError) async {
                        final glowNow = DateTime.now().millisecondsSinceEpoch;
                        final glowDesc = (glowError.description ?? '').toString();
                        final glowEv = 'WebResourceError(code=${glowError}, message=$glowDesc)';
                        await neonCinemaPostStat(
                          glowEvent: glowEv,
                          glowTimeStart: glowNow,
                          glowTimeFinish: glowNow,
                          glowUrl: glowRequest.url?.toString() ?? '',
                          glowAppSid: _glowSpy.glowAfUid,
                          glowFirstPageLoadTs: _glowFirstPageTs,
                        );
                      },
                      onLoadStop: (glowC, glowU) async {
                        await glowC.evaluateJavascript(source: 'console.log(\'NeonCinema harbor up!\');');
                        await _pushGlowDevice();
                        await _pushGlowAf();

                        setState(() => _glowCurrentUrl = glowU.toString());

                        Future.delayed(const Duration(seconds: 20), () {
                          sendGlowLoadedOnce(glowUrl: _glowCurrentUrl.toString(), glowTimestart: _glowStartLoadTs);
                        });
                      },
                      shouldOverrideUrlLoading: (glowC, glowAction) async {
                        final glowUri = glowAction.request.url;
                        if (glowUri == null) return NavigationActionPolicy.ALLOW;

                        if (_isGlowBareEmail(glowUri)) {
                          final glowMailto = _toGlowMailto(glowUri);
                          await _openGlowMailWeb(glowMailto);
                          return NavigationActionPolicy.CANCEL;
                        }

                        final glowSch = glowUri.scheme.toLowerCase();

                        if (glowSch == 'mailto') {
                          await _openGlowMailWeb(glowUri);
                          return NavigationActionPolicy.CANCEL;
                        }

                        if (glowSch == 'tel') {
                          await launchUrl(glowUri, mode: LaunchMode.externalApplication);
                          return NavigationActionPolicy.CANCEL;
                        }

                        // Соцсети — всегда наружу
                        final glowHost = glowUri.host.toLowerCase();
                        final glowIsSoc =
                            glowHost.endsWith('facebook.com') ||
                                glowHost.endsWith('instagram.com') ||
                                glowHost.endsWith('twitter.com') ||
                                glowHost.endsWith('x.com');

                        if (glowIsSoc) {
                          await _openGlowExternal(glowUri);
                          return NavigationActionPolicy.CANCEL;
                        }

                        // Прочие платформенные — наружу (включая tg/wa и их web-версии)
                        if (_isGlowPlatformish(glowUri)) {
                          final glowWeb = _glowHttpize(glowUri);
                          await _openGlowExternal(glowWeb);
                          return NavigationActionPolicy.CANCEL;
                        }

                        if (glowSch != 'http' && glowSch != 'https') {
                          return NavigationActionPolicy.CANCEL;
                        }

                        return NavigationActionPolicy.ALLOW;
                      },
                      onCreateWindow: (glowC, glowReq) async {
                        final glowUri = glowReq.request.url;
                        if (glowUri == null) return false;

                        if (_isGlowBareEmail(glowUri)) {
                          final glowMailto = _toGlowMailto(glowUri);
                          await _openGlowMailWeb(glowMailto);
                          return false;
                        }

                        final glowSch = glowUri.scheme.toLowerCase();

                        if (glowSch == 'mailto') {
                          await _openGlowMailWeb(glowUri);
                          return false;
                        }

                        if (glowSch == 'tel') {
                          await launchUrl(glowUri, mode: LaunchMode.externalApplication);
                          return false;
                        }

                        // Соцсети — наружу
                        final glowHost = glowUri.host.toLowerCase();
                        final glowIsSoc =
                            glowHost.endsWith('facebook.com') ||
                                glowHost.endsWith('instagram.com') ||
                                glowHost.endsWith('twitter.com') ||
                                glowHost.endsWith('x.com');

                        if (glowIsSoc) {
                          await _openGlowExternal(glowUri);
                          return false;
                        }

                        if (_isGlowPlatformish(glowUri)) {
                          final glowWeb = _glowHttpize(glowUri);
                          await _openGlowExternal(glowWeb);
                          return false;
                        }

                        if (glowSch == 'http' || glowSch == 'https') {
                          glowC.loadUrl(urlRequest: URLRequest(url: glowUri));
                        }
                        return false;
                      },
                      onDownloadStartRequest: (glowC, glowReq) async {
                        await _openGlowExternal(glowReq.url);
                      },
                    ),
                    Visibility(
                      visible: !_glowVeil,
                      child: const NeonDiscoBallLoader(),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// Отдельный WebView для внешней ссылки (из уведомлений): NeonCinemaDeckScreen
// ============================================================================
class NeonCinemaDeckScreen extends StatefulWidget with WidgetsBindingObserver {
  final String glowLane;
  const NeonCinemaDeckScreen(this.glowLane, {super.key});

  @override
  State<NeonCinemaDeckScreen> createState() => _NeonCinemaDeckScreenState();
}

class _NeonCinemaDeckScreenState extends State<NeonCinemaDeckScreen> with WidgetsBindingObserver {
  late InAppWebViewController _glowDeck;

  @override
  Widget build(BuildContext context) {
    final glowNight = MediaQuery.of(context).platformBrightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: glowNight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: InAppWebView(
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            disableDefaultErrorPage: true,
            mediaPlaybackRequiresUserGesture: false,
            allowsInlineMediaPlayback: true,
            allowsPictureInPictureMediaPlayback: true,
            useOnDownloadStart: true,
            javaScriptCanOpenWindowsAutomatically: true,
            useShouldOverrideUrlLoading: true,
            supportMultipleWindows: true,
          ),
          initialUrlRequest: URLRequest(url: WebUri(widget.glowLane)),
          onWebViewCreated: (glowC) => _glowDeck = glowC,
        ),
      ),
    );
  }
}

// ============================================================================
// Help экраны: NeonCinemaHelp
// ============================================================================
class NeonCinemaHelp extends StatefulWidget {
  const NeonCinemaHelp({super.key});

  @override
  State<NeonCinemaHelp> createState() => _NeonCinemaHelpState();
}

class _NeonCinemaHelpState extends State<NeonCinemaHelp> with WidgetsBindingObserver {
  InAppWebViewController? _glowCtrl;
  bool _glowSpin = true;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            InAppWebView(
              initialFile: 'assets/index.html',
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                supportZoom: false,
                disableHorizontalScroll: false,
                disableVerticalScroll: false,
              ),
              onWebViewCreated: (glowC) => _glowCtrl = glowC,
              onLoadStart: (glowC, glowU) => setState(() => _glowSpin = true),
              onLoadStop: (glowC, glowU) async => setState(() => _glowSpin = false),
              onLoadError: (glowC, glowU, glowCode, glowMsg) => setState(() => _glowSpin = false),
            ),
            if (_glowSpin) const NeonDiscoBallLoader(),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// main()
// ============================================================================
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(neonCinemaFcmBg);

  if (Platform.isAndroid) {
    await InAppWebViewController.setWebContentsDebuggingEnabled(true);
  }
  tz_data.initializeTimeZones();

  runApp(
    const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: NeonCinemaHall(),
    ),
  );
}