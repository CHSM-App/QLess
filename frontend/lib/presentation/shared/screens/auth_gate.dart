import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qless/core/network/token_provider.dart';
import 'package:qless/core/storage/token_storage.dart';
import 'package:qless/core/update/update_dialog.dart';
import 'package:qless/presentation/doctor/providers/doctor_view_model_provider.dart';
import 'package:qless/presentation/doctor/screens/doctor_bottom_nav.dart';
import 'package:qless/presentation/patient/providers/patient_view_model_provider.dart';
import 'package:qless/presentation/patient/screens/patient_bottom_nav.dart';
import 'package:qless/presentation/shared/screens/continue_as.dart';
import 'package:qless/presentation/shared/widgets/skeleton.dart';

/// Startup gate — no splash. Checks stored tokens and routes directly:
/// logged-in doctor/patient land on their dashboard, everyone else on the
/// role-select (login) screen. Replaces the old QlessSplashScreen.
class AuthGate extends ConsumerStatefulWidget {
  const AuthGate({super.key});

  @override
  ConsumerState<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends ConsumerState<AuthGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _route());
  }

  Future<void> _route() async {
    await ref.read(tokenProvider.notifier).loadTokens();
    final tokenState = ref.read(tokenProvider);
    if (!mounted) return;

    Widget target;
    if (tokenState.isLoggedIn &&
        (tokenState.roleId == 1 || tokenState.roleId == 3)) {
      await ref.read(doctorLoginViewModelProvider.notifier).loadFromStorage();
      if (tokenState.roleId == 1) {
        final currentDoctorId =
            ref.read(doctorLoginViewModelProvider).doctorId ?? 0;
        if (currentDoctorId <= 0) {
          final mobile = await TokenStorage.getValue('mobile') ??
              await TokenStorage.getValue('login_mobile');
          if (mobile != null && mobile.trim().isNotEmpty) {
            await ref
                .read(doctorLoginViewModelProvider.notifier)
                .checkPhoneDoctor(mobile.trim());
          }
        }
        final doctorState = ref.read(doctorLoginViewModelProvider);
        final doctorId = doctorState.doctorId ?? 0;
        // Only force logout when the lookup actually succeeded and found no
        // doctor — a network/server error must not wipe a valid session.
        if (doctorId <= 0 && !doctorState.phoneCheckResult.hasError) {
          await ref.read(tokenProvider.notifier).clearTokens();
          target = const ContinueAsScreen();
          if (!mounted) return;
          _go(target);
          return;
        }
      }
      if (tokenState.roleId == 3) {
        // Receptionist restart: if doctor mobile isn't in storage yet fall back.
        final doctorMobile = ref.read(doctorLoginViewModelProvider).mobile;
        if (doctorMobile == null || doctorMobile.trim().isEmpty) {
          final clinicId = await TokenStorage.getValue('recep_clinic_id');
          final doctorIdStr = await TokenStorage.getValue('recep_doctor_id');
          final doctorId = int.tryParse(doctorIdStr ?? '');
          await ref
              .read(doctorLoginViewModelProvider.notifier)
              .loadDoctorProfileForReceptionist(
                clinicId: clinicId,
                doctorId: doctorId,
              );
        }
        // Ensure receptionist's own name is in state (not doctor's name).
        final recepName = await TokenStorage.getValue('recep_name');
        if (recepName != null) {
          ref
              .read(receptionistLoginViewModelProvider.notifier)
              .setName(recepName);
        }
      }
      // Populate clinicsList for the header dropdown (both doctor and receptionist).
      // doctorId is set in state by loadFromStorage (reads 'doctor_id' key).
      // Receptionist fallback: recep_doctor_id saved by setProfileFromCheck.
      final stateDocId = ref.read(doctorLoginViewModelProvider).doctorId ?? 0;
      final fallbackId = tokenState.roleId == 3
          ? (int.tryParse(
                  await TokenStorage.getValue('recep_doctor_id') ?? '') ??
              0)
          : 0;
      final effectiveDoctorId = stateDocId > 0 ? stateDocId : fallbackId;
      if (effectiveDoctorId > 0) {
        // Not awaited: it only fills the header's clinic dropdown, and waiting
        // on the network here held the whole app on a blank screen.
        ref
            .read(doctorLoginViewModelProvider.notifier)
            .getDoctorClinics(effectiveDoctorId)
            .catchError((Object _) {});
      }
      target = const DoctorBottomNav();
    } else if (tokenState.isLoggedIn && tokenState.roleId == 2) {
      await ref
          .read(patientLoginViewModelProvider.notifier)
          .loadFromStoragePatient();
      var patientId = ref.read(patientLoginViewModelProvider).patientId ?? 0;
      if (patientId <= 0) {
        final mobile = await TokenStorage.getValue('mobile_no') ??
            await TokenStorage.getValue('login_mobile');
        if (mobile != null && mobile.trim().isNotEmpty) {
          await ref
              .read(patientLoginViewModelProvider.notifier)
              .checkPhonePatient(mobile.trim());
          patientId = ref.read(patientLoginViewModelProvider).patientId ?? 0;
        }
      }
      final patientCheckHasError =
          ref.read(patientLoginViewModelProvider).patientPhoneCheck.hasError;
      // Only force logout when the lookup actually succeeded and found no
      // patient — a network/server error must not wipe a valid session.
      if (patientId <= 0 && !patientCheckHasError) {
        await ref.read(tokenProvider.notifier).clearTokens();
        target = const ContinueAsScreen();
        if (!mounted) return;
        _go(target);
        return;
      }
      patientShellKey = GlobalKey<PatientBottomNavState>();
      target = PatientBottomNav(
        key: patientShellKey,
        onToggleTheme: () {},
        themeMode: ThemeMode.light,
      );
    } else {
      target = const ContinueAsScreen();
    }

    if (!mounted) return;
    _go(target);
  }

  // Update dialog must open AFTER this route is replaced: pushReplacement
  // replaces the top route, so a dialog already open would be removed.
  void _go(Widget target) {
    final container = ProviderScope.containerOf(context);
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => target),
    );
    showUpdateDialogOnStart(container);
  }

  @override
  Widget build(BuildContext context) {
    // App-shell placeholder instead of a blank white screen with a spinner.
    return const Scaffold(
      backgroundColor: Color(0xFFF7F8FA),
      body: SafeArea(child: SkeletonBlocks(heights: [56, 120, 72, 72, 72])),
    );
  }
}
