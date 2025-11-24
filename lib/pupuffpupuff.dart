// -----------------------------------------------------------------------------
// Roulette-flavored refactor of the original Caribbean-themed code
// -----------------------------------------------------------------------------

import 'dart:convert';
import 'dart:io';

import 'package:appsflyer_sdk/appsflyer_sdk.dart' show AppsFlyerOptions, AppsflyerSdk;
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodCall, MethodChannel, SystemUiOverlayStyle;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

// Предполагается, что в main.dart эти названия экспортируются.
// Если у вас другие — замените здесь и в местах использования.
import 'main.dart' show MafiaHarbor, CaptainHarbor;

// ============================================================================
// Рулеточная инфраструктура и паттерны
// ============================================================================

class WheelLogger {
  const WheelLogger();
  void wheelLog(Object wheelMsg) => debugPrint('[WheelLogger] $wheelMsg');
  void wheelWarn(Object wheelMsg) => debugPrint('[WheelLogger/WARN] $wheelMsg');
  void wheelErr(Object wheelMsg) => debugPrint('[WheelLogger/ERR] $wheelMsg');
}

class WheelVault {
  static final WheelVault _wheelSingle = WheelVault._();
  WheelVault._();
  factory WheelVault() => _wheelSingle;

  final WheelLogger wheelWheel = const WheelLogger();
}

/// Набор рулеточных утилит для маршрутов/почты (WheelKit)
class WheelKit {
  // Похоже ли на "голый" e-mail без схемы
  static bool wheelLooksLikeBareMail(Uri wheelU) {
    final wheelS = wheelU.scheme;
    if (wheelS.isNotEmpty) return false;
    final wheelRaw = wheelU.toString();
    return wheelRaw.contains('@') && !wheelRaw.contains(' ');
  }

  // Превращает "bare" или обычный URL в mailto:
  static Uri wheelToMailto(Uri wheelU) {
    final wheelFull = wheelU.toString();
    final wheelBits = wheelFull.split('?');
    final wheelWho = wheelBits.first;
    final wheelQp = wheelBits.length > 1 ? Uri.splitQueryString(wheelBits[1]) : <String, String>{};
    return Uri(
      scheme: 'mailto',
      path: wheelWho,
      queryParameters: wheelQp.isEmpty ? null : wheelQp,
    );
  }

  // Делает Gmail compose-ссылку
  static Uri wheelGmailize(Uri wheelM) {
    final wheelQp = wheelM.queryParameters;
    final wheelParams = <String, String>{
      'view': 'cm',
      'fs': '1',
      if (wheelM.path.isNotEmpty) 'to': wheelM.path,
      if ((wheelQp['subject'] ?? '').isNotEmpty) 'su': wheelQp['subject']!,
      if ((wheelQp['body'] ?? '').isNotEmpty) 'body': wheelQp['body']!,
      if ((wheelQp['cc'] ?? '').isNotEmpty) 'cc': wheelQp['cc']!,
      if ((wheelQp['bcc'] ?? '').isNotEmpty) 'bcc': wheelQp['bcc']!,
    };
    return Uri.https('mail.google.com', '/mail/', wheelParams);
  }

  static String wheelJustDigits(String wheelS) => wheelS.replaceAll(RegExp(r'[^0-9+]'), '');
}

/// Сервис открытия внешних ссылок/протоколов (WheelLinker)
class WheelLinker {
  static Future<bool> wheelOpen(Uri wheelU) async {
    try {
      if (await launchUrl(wheelU, mode: LaunchMode.inAppBrowserView)) return true;
      return await launchUrl(wheelU, mode: LaunchMode.externalApplication);
    } catch (wheelE) {
      debugPrint('WheelLinker error: $wheelE; url=$wheelU');
      try {
        return await launchUrl(wheelU, mode: LaunchMode.externalApplication);
      } catch (_) {
        return false;
      }
    }
  }
}

// ============================================================================
// FCM Background Handler — рулеточный крупье в бэкграунде
// ============================================================================
@pragma('vm:entry-point')
Future<void> wheelBgDealer(RemoteMessage wheelSpinMsg) async {
  debugPrint("Spin ID: ${wheelSpinMsg.messageId}");
  debugPrint("Spin Data: ${wheelSpinMsg.data}");
}

// ============================================================================
// Виджет-стол с webview — WheelTableView
// ============================================================================
class WheelTableView extends StatefulWidget with WidgetsBindingObserver {
  String wheelStartingLane;
  WheelTableView(this.wheelStartingLane, {super.key});

  @override
  State<WheelTableView> createState() => _WheelTableViewState(wheelStartingLane);
}

class _WheelTableViewState extends State<WheelTableView> with WidgetsBindingObserver {
  _WheelTableViewState(this._wheelCurrentLane);

  final WheelVault _wheelVault = WheelVault();

  late InAppWebViewController _wheelWheelController; // штурвал — рулевое колесо :)
  String? _wheelPushToken; // FCM token
  String? _wheelDeviceId; // device id
  String? _wheelOsBuild; // os build
  String? _wheelPlatformKind; // android/ios
  String? _wheelUserLocale; // locale/lang
  String? _wheelTzName; // timezone
  bool _wheelPushEnabled = true; // push enabled
  bool _wheelOverlayBusy = false;
  var _wheelGateOpen = true;
  String _wheelCurrentLane;
  DateTime? _wheelLastPausedAt;

  // Внешние “столы” (tg/wa/bnl)
  final Set<String> _wheelExternalHosts = {
    't.me', 'telegram.me', 'telegram.dog',
    'wa.me', 'api.whatsapp.com', 'chat.whatsapp.com',
    'bnl.com', 'www.bnl.com',
  };
  final Set<String> _wheelExternalSchemes = {'tg', 'telegram', 'whatsapp', 'bnl'};

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
    FirebaseMessaging.onBackgroundMessage(wheelBgDealer);

    _wheelInitPushAndGetToken();
    _wheelScanDeviceDeck();
    _wheelWireForegroundPushHandlers();
    _wheelBindPlatformNotificationTap();

    // Плейсхолдерные таймеры
    Future.delayed(const Duration(seconds: 2), () {});
    Future.delayed(const Duration(seconds: 6), () {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState wheelState) {
    if (wheelState == AppLifecycleState.paused) {
      _wheelLastPausedAt = DateTime.now();
    }
    if (wheelState == AppLifecycleState.resumed) {
      if (Platform.isIOS && _wheelLastPausedAt != null) {
        final wheelNow = DateTime.now();
        final wheelDrift = wheelNow.difference(_wheelLastPausedAt!);
        if (wheelDrift > const Duration(minutes: 25)) {
          _wheelForceReloadToLobby();
        }
      }
      _wheelLastPausedAt = null;
    }
  }

  void _wheelForceReloadToLobby() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

    });
  }

  // --------------------------------------------------------------------------
  // Каналы связи: FCM, подписи
  // --------------------------------------------------------------------------
  void _wheelWireForegroundPushHandlers() {
    FirebaseMessaging.onMessage.listen((RemoteMessage wheelMsg) {
      if (wheelMsg.data['uri'] != null) {
        _wheelNavigateTo(wheelMsg.data['uri'].toString());
      } else {
        _wheelReturnToCurrentLane();
      }
    });

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage wheelMsg) {
      if (wheelMsg.data['uri'] != null) {
        _wheelNavigateTo(wheelMsg.data['uri'].toString());
      } else {
        _wheelReturnToCurrentLane();
      }
    });
  }

  void _wheelNavigateTo(String wheelNewLane) async {
    await _wheelWheelController.loadUrl(urlRequest: URLRequest(url: WebUri(wheelNewLane)));
  }

  void _wheelReturnToCurrentLane() async {
    Future.delayed(const Duration(seconds: 3), () {
      _wheelWheelController.loadUrl(urlRequest: URLRequest(url: WebUri(_wheelCurrentLane)));
    });
  }

  Future<void> _wheelInitPushAndGetToken() async {
    FirebaseMessaging wheelFm = FirebaseMessaging.instance;
    await wheelFm.requestPermission(alert: true, badge: true, sound: true);
    _wheelPushToken = await wheelFm.getToken();
  }

  // --------------------------------------------------------------------------
  // Сканер “стола” — устройство и окружение
  // --------------------------------------------------------------------------
  Future<void> _wheelScanDeviceDeck() async {
    try {
      final wheelInfo = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final wheelA = await wheelInfo.androidInfo;
        _wheelDeviceId = wheelA.id;
        _wheelPlatformKind = "android";
        _wheelOsBuild = wheelA.version.release;
      } else if (Platform.isIOS) {
        final wheelI = await wheelInfo.iosInfo;
        _wheelDeviceId = wheelI.identifierForVendor;
        _wheelPlatformKind = "ios";
        _wheelOsBuild = wheelI.systemVersion;
      }
      final wheelPkg = await PackageInfo.fromPlatform();
      _wheelUserLocale = Platform.localeName.split('_')[0];
      _wheelTzName = timezone.local.name;
    } catch (wheelE) {
      debugPrint("Device Scan Error: $wheelE");
    }
  }

  /// Привязка метода от платформы: тап по уведомлению
  void _wheelBindPlatformNotificationTap() {
    MethodChannel('com.example.fcm/notification').setMethodCallHandler((MethodCall wheelCall) async {
      if (wheelCall.method == "onNotificationTap") {
        final Map<String, dynamic> wheelPayload = Map<String, dynamic>.from(wheelCall.arguments);
        debugPrint("URI from platform tap: ${wheelPayload['uri']}");
        final wheelUri = wheelPayload["uri"]?.toString();
        if (wheelUri != null && !wheelUri.contains("Нет URI")) {
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (context) => WheelTableView(wheelUri)),
                (route) => false,
          );
        }
      }
    });
  }

  // --------------------------------------------------------------------------
  // Построение UI
  // --------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    // Повторная привязка — как в оригинале
    _wheelBindPlatformNotificationTap();

    final wheelIsDark = MediaQuery.of(context).platformBrightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: wheelIsDark ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            InAppWebView(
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
              initialUrlRequest: URLRequest(url: WebUri(_wheelCurrentLane)),
              onWebViewCreated: (wheelController) {
                _wheelWheelController = wheelController;

                _wheelWheelController.addJavaScriptHandler(
                  handlerName: 'onServerResponse',
                  callback: (wheelArgs) {
                    _wheelVault.wheelWheel.wheelLog("JS Args: $wheelArgs");
                    try {
                      return wheelArgs.reduce((wheelV, wheelE) => wheelV + wheelE);
                    } catch (_) {
                      return wheelArgs.toString();
                    }
                  },
                );
              },
              onLoadStart: (wheelController, wheelUri) async {
                if (wheelUri != null) {
                  if (WheelKit.wheelLooksLikeBareMail(wheelUri)) {
                    try {
                      await wheelController.stopLoading();
                    } catch (_) {}
                    final wheelMailto = WheelKit.wheelToMailto(wheelUri);
                    await WheelLinker.wheelOpen(WheelKit.wheelGmailize(wheelMailto));
                    return;
                  }
                  final wheelS = wheelUri.scheme.toLowerCase();
                  if (wheelS != 'http' && wheelS != 'https') {
                    try {
                      await wheelController.stopLoading();
                    } catch (_) {}
                  }
                }
              },
              onLoadStop: (wheelController, wheelUri) async {
                await wheelController.evaluateJavascript(source: "console.log('Hello from Roulette JS!');");
              },
              shouldOverrideUrlLoading: (wheelController, wheelNav) async {
                final wheelUri = wheelNav.request.url;
                if (wheelUri == null) return NavigationActionPolicy.ALLOW;

                if (WheelKit.wheelLooksLikeBareMail(wheelUri)) {
                  final wheelMailto = WheelKit.wheelToMailto(wheelUri);
                  await WheelLinker.wheelOpen(WheelKit.wheelGmailize(wheelMailto));
                  return NavigationActionPolicy.CANCEL;
                }

                final wheelSch = wheelUri.scheme.toLowerCase();
                if (wheelSch == 'mailto') {
                  await WheelLinker.wheelOpen(WheelKit.wheelGmailize(wheelUri));
                  return NavigationActionPolicy.CANCEL;
                }

                if (_wheelIsExternalTable(wheelUri)) {
                  await WheelLinker.wheelOpen(_wheelMapExternalToHttp(wheelUri));
                  return NavigationActionPolicy.CANCEL;
                }

                if (wheelSch != 'http' && wheelSch != 'https') {
                  return NavigationActionPolicy.CANCEL;
                }
                return NavigationActionPolicy.ALLOW;
              },
              onCreateWindow: (wheelController, wheelReq) async {
                final wheelU = wheelReq.request.url;
                if (wheelU == null) return false;

                if (WheelKit.wheelLooksLikeBareMail(wheelU)) {
                  final wheelM = WheelKit.wheelToMailto(wheelU);
                  await WheelLinker.wheelOpen(WheelKit.wheelGmailize(wheelM));
                  return false;
                }

                final wheelSch = wheelU.scheme.toLowerCase();
                if (wheelSch == 'mailto') {
                  await WheelLinker.wheelOpen(WheelKit.wheelGmailize(wheelU));
                  return false;
                }

                if (_wheelIsExternalTable(wheelU)) {
                  await WheelLinker.wheelOpen(_wheelMapExternalToHttp(wheelU));
                  return false;
                }

                if (wheelSch == 'http' || wheelSch == 'https') {
                  wheelController.loadUrl(urlRequest: URLRequest(url: wheelU));
                }
                return false;
              },
            ),

            if (_wheelOverlayBusy)
              Positioned.fill(
                child: Container(
                  color: Colors.black87,
                  child: Center(
                    child: CircularProgressIndicator(
                      backgroundColor: Colors.grey.shade800,
                      valueColor: const AlwaysStoppedAnimation<Color>(Colors.amber),
                      strokeWidth: 6,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ========================================================================
  // Рулеточные утилиты маршрутов (протоколы/внешние “столы”)
  // ========================================================================
  bool _wheelIsExternalTable(Uri wheelU) {
    final wheelSch = wheelU.scheme.toLowerCase();
    if (_wheelExternalSchemes.contains(wheelSch)) return true;

    if (wheelSch == 'http' || wheelSch == 'https') {
      final wheelH = wheelU.host.toLowerCase();
      if (_wheelExternalHosts.contains(wheelH)) return true;
    }
    return false;
  }

  Uri _wheelMapExternalToHttp(Uri wheelU) {
    final wheelSch = wheelU.scheme.toLowerCase();

    if (wheelSch == 'tg' || wheelSch == 'telegram') {
      final wheelQp = wheelU.queryParameters;
      final wheelDomain = wheelQp['domain'];
      if (wheelDomain != null && wheelDomain.isNotEmpty) {
        return Uri.https('t.me', '/$wheelDomain', {
          if (wheelQp['start'] != null) 'start': wheelQp['start']!,
        });
      }
      final wheelPath = wheelU.path.isNotEmpty ? wheelU.path : '';
      return Uri.https('t.me', '/$wheelPath', wheelU.queryParameters.isEmpty ? null : wheelU.queryParameters);
    }

    if (wheelSch == 'whatsapp') {
      final wheelQp = wheelU.queryParameters;
      final wheelPhone = wheelQp['phone'];
      final wheelText = wheelQp['text'];
      if (wheelPhone != null && wheelPhone.isNotEmpty) {
        return Uri.https('wa.me', '/${WheelKit.wheelJustDigits(wheelPhone)}', {
          if (wheelText != null && wheelText.isNotEmpty) 'text': wheelText,
        });
      }
      return Uri.https('wa.me', '/', {if (wheelText != null && wheelText.isNotEmpty) 'text': wheelText});
    }

    if (wheelSch == 'bnl') {
      final wheelNewPath = wheelU.path.isNotEmpty ? wheelU.path : '';
      return Uri.https('bnl.com', '/$wheelNewPath', wheelU.queryParameters.isEmpty ? null : wheelU.queryParameters);
    }

    return wheelU;
  }
}