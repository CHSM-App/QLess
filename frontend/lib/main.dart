import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:qless/core/database/local_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import 'package:qless/core/network/token_provider.dart';
import 'package:qless/core/storage/token_storage.dart';
import 'package:qless/domain/models/token_response.dart';
import 'package:qless/presentation/shared/providers/view_model_provider.dart';
import 'package:qless/firebase_options.dart';
import 'package:qless/core/services/remote_config_service.dart';
import 'package:qless/presentation/patient/providers/notification_provider.dart';
import 'package:qless/presentation/patient/screens/appintment_screen.dart';
import 'package:qless/presentation/patient/screens/patient_bottom_nav.dart';
import 'package:qless/presentation/patient/screens/patient_notification.dart';
import 'package:qless/presentation/patient/screens/patient_prescription_list.dart';
import 'package:qless/presentation/shared/controllers/sync_controller.dart';
import 'package:qless/presentation/shared/screens/continue_as.dart';
import 'package:qless/presentation/shared/screens/auth_gate.dart';
import 'package:qless/core/navigation/navigator_key.dart';
export 'package:qless/core/navigation/navigator_key.dart';

// Step 1 — Background / terminated message handler (must be top-level)
@pragma('vm:entry-point')
Future<void> _firebaseBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.options);
}

// Step 2 — Notification tap router (FCM tray tap, foreground or background)
//
// Architecture: appointment / queue / rating taps drive the patient shell
// via `requestAppointmentsDeepLink` so the bottom bar stays visible and
// the in-shell AppointmentScreen handles the deep link (filter + id). The
// helper queues the link if the shell isn't mounted yet (cold-start case
// where getInitialMessage fires before runApp).
//
// Prescription has no shell tab, so it stays a standalone push — but we
// pop down to the shell root first so back from the prescription detail
// lands on the home tab rather than a deeply-nested route.
void _handleNotificationTap(Map<String, dynamic> data) {
  final type   = data['type']?.toString();
  final action = data['action']?.toString();
  final nav    = navigatorKey.currentState;

  // Cancel and reschedule land on DIFFERENT tabs: cancellation goes to
  // Cancelled (where status='cancelled' shows), but reschedule keeps
  // status='reschedule' which the Cancelled filter excludes — so route
  // reschedule to 'all' where it's actually visible.
  final isCancel     = action == 'cancelled';
  final isReschedule = action == 'rebook';

  void popToRoot() {
    nav?.popUntil((r) => r.isFirst);
  }

  switch (type) {
    case 'appointment':
    case 'queue': {
      final apptId = int.tryParse(data['appointment_id']?.toString() ?? '');
      popToRoot();
      requestAppointmentsDeepLink(
        filter: isCancel
            ? 'cancelled'
            : isReschedule
                ? 'all'
                : null,
        appointmentId: (apptId != null && apptId > 0) ? apptId : null,
      );
      break;
    }
    case 'rating': {
      // 'Appointment Complete — review it' (fires immediately from
      // /insertPrescription) and the next-day rating cron both use this
      // path: open the review dialog directly rather than the detail
      // sheet, so the patient can rate in one tap.
      final apptId = int.tryParse(data['appointment_id']?.toString() ?? '');
      popToRoot();
      if (apptId != null && apptId > 0) {
        requestAppointmentsRatingDialog(apptId);
      }
      break;
    }
    case 'prescription': {
      // Practo-style deep link: open the specific prescription detail when
      // the push carries prescription_id. Fall back to the list if missing.
      final pidRaw = data['prescription_id']?.toString();
      final pid    = int.tryParse(pidRaw ?? '');
      if (kDebugMode) {
        debugPrint(
          '[FCMTap] prescription tap → prescription_id="$pidRaw" parsed=$pid',
        );
      }
      if (nav == null) return;
      popToRoot();
      if (pid != null && pid > 0) {
        nav.pushNamed('/prescription-detail', arguments: pid);
      } else {
        nav.pushNamed('/prescription');
      }
      break;
    }
    default:
      nav?.pushNamed('/notifications');
  }
}

const AndroidNotificationChannel _androidChannel = AndroidNotificationChannel(
  'high_importance_channel',
  'High Importance Notifications',
  description: 'Used for important notifications.',
  importance: Importance.high,
);

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.options,
    );
  } catch (e) {
    debugPrint('Firebase init failed: $e');
  }

  // Remote Config: never block startup for long; falls back to defaults.
  unawaited(RemoteConfigService.instance.init());

  // Step 1 — register background handler before any other FCM setup
  FirebaseMessaging.onBackgroundMessage(_firebaseBackgroundHandler);

  await _setupNotifications();

  // On web (Chrome) the default sqflite factory is unavailable — use the
  // ffi-web factory so getDatabasesPath()/openDatabase() work in the browser.
  if (kIsWeb) {
    databaseFactory = databaseFactoryFfiWeb;
  } else if (Platform.isWindows || Platform.isLinux) {
    // Desktop targets have no native sqflite plugin — use sqflite_common_ffi.
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  // Warm up the SQLite database so the first offline read is instant.
  // Never let an offline-cache failure (e.g. the web wasm worker not loading)
  // block app startup — degrade to online-only instead of a white screen.
  try {
    await LocalDatabase.instance.database;
  } catch (e) {
    debugPrint('LocalDatabase warm-up failed (continuing online-only): $e');
  }

  final container = ProviderContainer();
  _appContainer = container;
  await container.read(tokenProvider.notifier).loadTokens();
  // Grab the notifier so foreground FCM messages can be appended to it
  _notificationNotifier = container.read(notificationProvider.notifier);
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, _) {
          ref.read(syncControllerProvider);
          return const HealthcareApp();
        },
      ),
    ),
  );
}

class HealthcareApp extends StatelessWidget {
  const HealthcareApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'QLess',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      scaffoldMessengerKey: rootScaffoldMessengerKey,
      builder: (context, child) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: Stack(
            children: [
              child!,
            Padding(
              padding: const EdgeInsets.only(
                bottom: kBottomNavigationBarHeight,
              ),
              child: const Align(
                alignment: Alignment.bottomCenter,
                // child: NetworkBanner(),
              ),
            ),
          ],
          ),
        );
      },
      theme: ThemeData(
        fontFamily: 'Roboto',
        textTheme: const TextTheme(
          displayLarge:   TextStyle(fontSize: 29,   fontWeight: FontWeight.w800),
          headlineMedium: TextStyle(fontSize: 22,   fontWeight: FontWeight.w800),
          titleLarge:     TextStyle(fontSize: 16,   fontWeight: FontWeight.w800),
          titleMedium:    TextStyle(fontSize: 14,   fontWeight: FontWeight.w700),
          labelLarge:     TextStyle(fontSize: 14,   fontWeight: FontWeight.w600),
          bodyLarge:      TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          bodyMedium:     TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
          bodySmall:      TextStyle(fontSize: 12,   fontWeight: FontWeight.w500),
          labelSmall:     TextStyle(fontSize: 11,   fontWeight: FontWeight.w700),
        ),
        colorScheme: const ColorScheme.light(primary: Color(0xFF26C6B0)),
        // one look for every date picker (single date and date range): white rounded card, QLess green
        datePickerTheme: DatePickerThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          dayStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          weekdayStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
          dayForegroundColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected)
              ? Colors.white
              : st.contains(WidgetState.disabled) ? const Color(0xFFCBD5E1) : const Color(0xFF1A202C)),
          dayBackgroundColor: WidgetStateProperty.resolveWith(
              (st) => st.contains(WidgetState.selected) ? const Color(0xFF26C6B0) : null),
          todayForegroundColor: WidgetStateProperty.resolveWith(
              (st) => st.contains(WidgetState.selected) ? Colors.white : const Color(0xFF26C6B0)),
          todayBorder: const BorderSide(color: Color(0xFF26C6B0)),
          rangeSelectionBackgroundColor: const Color(0x3326C6B0),
          cancelButtonStyle: TextButton.styleFrom(foregroundColor: const Color(0xFF64748B)),
          confirmButtonStyle: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF26C6B0),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        ),
      ),
      themeMode: ThemeMode.light,
      routes: {
        '/notifications': (_) => const NotificationsScreen(),
        '/appointment':   (_) => const AppointmentScreen(),
        '/prescription':  (_) => const PatientPrescriptionListScreen(),
        // Deep link from notification tap → specific prescription detail.
        // The prescription_id arrives via Navigator arguments (int).
        '/prescription-detail': (ctx) {
          final args = ModalRoute.of(ctx)?.settings.arguments;
          final pid  = args is int ? args : int.tryParse('$args') ?? 0;
          return pid > 0
              ? PrescriptionDetailEntry(prescriptionId: pid)
              : const PatientPrescriptionListScreen();
        },
        // Auth landing — used by TokenInterceptor when refresh fails and we
        // must drop the user back to a clean state. ContinueAsScreen (role
        // picker) is the right target rather than LoginScreen directly,
        // because after a forced logout we no longer know which role the
        // returning user will choose.
        '/auth':          (_) => const ContinueAsScreen(),
      },
      home: const AuthGate(), // ✅ Direct auto-login, no splash
    );
  }
}

// Global reference to the notification notifier set after ProviderScope mounts
NotificationNotifier? _notificationNotifier;

// Set once the app's ProviderContainer exists, so the FCM token-refresh
// callback (registered before the container is created) can reach providers.
ProviderContainer? _appContainer;

/// Re-saves a rotated FCM token to the backend for the logged-in user.
/// Does nothing when nobody is logged in; the OTP login flow saves the
/// token itself in that case.
Future<void> _saveRefreshedFcmToken(String newToken) async {
  try {
    final container = _appContainer;
    if (container == null) return;
    final tokens = await TokenStorage.getTokens();
    final mobile = await TokenStorage.getValue('login_mobile');
    if (tokens == null || mobile == null || mobile.isEmpty) return;
    final role = switch (int.tryParse(tokens['roleId'] ?? '')) {
      1 => 'doctor',
      2 => 'patient',
      3 => 'receptionist',
      _ => null,
    };
    if (role == null) return;
    await container.read(authViewModelProvider.notifier).saveFirebaseToken(
          TokenResponse(firebaseToken: newToken, role: role, mobile: mobile),
        );
  } catch (e) {
    debugPrint('FCM token refresh save failed: $e');
  }
}

Future<void> _setupNotifications() async {
  if (kIsWeb) return;
  if (defaultTargetPlatform != TargetPlatform.android &&
      defaultTargetPlatform != TargetPlatform.iOS) {
    return;
  }

  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  // iOS permission is requested via FirebaseMessaging below, not here.
  const iosInit = DarwinInitializationSettings(
    requestAlertPermission: false,
    requestBadgePermission: false,
    requestSoundPermission: false,
  );
  const initSettings =
      InitializationSettings(android: androidInit, iOS: iosInit);

  // Step 2a — local notification tap handler (foreground)
  await _localNotifications.initialize(
    initSettings,
    onDidReceiveNotificationResponse: (details) {
      _handleNotificationTap(
        jsonDecode(details.payload ?? '{}') as Map<String, dynamic>,
      );
    },
  );

  final androidPlugin = _localNotifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
  await androidPlugin?.createNotificationChannel(_androidChannel);

  if (defaultTargetPlatform == TargetPlatform.android) {
    final status = await Permission.notification.request();
    debugPrint('Notification permission status: $status');
  } else if (defaultTargetPlatform == TargetPlatform.iOS) {
    final settings = await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    debugPrint('iOS notification permission: ${settings.authorizationStatus}');
    // We show our own local notification in the foreground; stop iOS from
    // also showing the system banner (otherwise the user sees two).
    await FirebaseMessaging.instance
        .setForegroundNotificationPresentationOptions(
      alert: false,
      badge: false,
      sound: false,
    );
  }

  // Step 2b — app was terminated, user tapped the notification to open it
  final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
  if (initialMessage != null) {
    _handleNotificationTap(initialMessage.data);
  }
  // Step 2c — app was in background, user tapped the notification
  FirebaseMessaging.onMessageOpenedApp.listen((message) {
    _handleNotificationTap(message.data);
  });

  // Step 4 — token refresh: re-save to backend when FCM rotates the token
  FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
    debugPrint('FCM token refreshed: $newToken');
    _saveRefreshedFcmToken(newToken);
  });

  // Foreground messages — show banner + add to in-app list
  FirebaseMessaging.onMessage.listen((RemoteMessage message) {
    final notification = message.notification;
    final data         = message.data;
    final title = notification?.title ?? data['title']?.toString();
    final body  = notification?.body  ?? data['body']?.toString();

    if (title == null && body == null) return;

    // Step 3 — pass data as payload so tap handler can route correctly
    _localNotifications.show(
      notification?.hashCode ?? DateTime.now().millisecondsSinceEpoch,
      title ?? 'Notification',
      body  ?? '',
      NotificationDetails(
        android: AndroidNotificationDetails(
          _androidChannel.id,
          _androidChannel.name,
          channelDescription: _androidChannel.description,
          importance: Importance.high,
          priority: Priority.high,
          icon: notification?.android?.smallIcon ?? '@mipmap/ic_launcher',
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: jsonEncode(data),
    );

    // Step 5 — optimistic local insert so the row shows up instantly,
    // then refresh from server to pick up the canonical row (with id/is_read)
    // that the backend wrote alongside the FCM push.
    _notificationNotifier?.add(NotificationItem(
      title:      title ?? 'Notification',
      body:       body  ?? '',
      type:       data['type']?.toString() ?? 'general',
      refId:      data['id']?.toString(),
      receivedAt: DateTime.now(),
    ));
    _notificationNotifier?.loadFromServer();
  });
}
