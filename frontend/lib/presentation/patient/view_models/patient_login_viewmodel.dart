import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qless/core/database/offline_queue_store.dart';
import 'package:qless/core/storage/token_storage.dart';
import 'package:qless/domain/models/patients.dart';
import 'package:qless/domain/usecase/patient_login_usecase.dart';

class PatientLoginState {
  final bool isLoading;
  final String? error;
  final bool isSuccess;
  final int? patientId;
  final String? name;
  final String? mobileNo;
  final String? email;
  final String? roleId;
  final String? token;
  final AsyncValue<List<Patients>> patientPhoneCheck;

  const PatientLoginState({
    this.isLoading = false,
    this.error,
    this.isSuccess = false,
    this.name,
    this.mobileNo,
    this.email,
    this.roleId,
    this.token,
    this.patientId,
    this.patientPhoneCheck = const AsyncValue.data([]),
  });

  PatientLoginState copyWith({
    bool? isLoading,
    String? error,
    bool? isSuccess,
    bool clearError = false,
    String? name,
    String? mobileNo,
    String? email,
    String? roleId,
    String? token,
    int? patientId,

    AsyncValue<List<Patients>>? patientPhoneCheck,
  }) {
    return PatientLoginState(
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      isSuccess: isSuccess ?? this.isSuccess,
      patientId: patientId ?? this.patientId,
      name: name ?? this.name,
      mobileNo: mobileNo ?? this.mobileNo,
      email: email ?? this.email,
      roleId: roleId ?? this.roleId,
      token: token ?? this.token,
      patientPhoneCheck: patientPhoneCheck ?? this.patientPhoneCheck,
    );
  }
}

class PatientLoginViewmodel extends StateNotifier<PatientLoginState> {
  final PatientLoginUsecase usecase;
  final OfflineQueueStore offlineStore;

  PatientLoginViewmodel(this.usecase, this.offlineStore)
      : super(const PatientLoginState()) {
    loadFromStoragePatient();
  }

  Future<void> addPatient(Patients patient, {File? image, String? loginTicket}) async {
    state = state.copyWith(isLoading: true, clearError: true, isSuccess: false);
    try {
      await usecase.addPatient(patient, image: image, loginTicket: loginTicket);
      state = state.copyWith(isLoading: false, isSuccess: true);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  Future<void> loadFromStoragePatient() async {
    final name = await TokenStorage.getValue('name');
    final mobileNo = await TokenStorage.getValue('mobile_no');
    final storedEmail = await TokenStorage.getValue('email');
    // Older builds stored the literal text "null" for a missing email.
    final email = storedEmail == 'null' ? '' : storedEmail;
    final roleId = await TokenStorage.getValue('role_id');

    final token = await TokenStorage.getValue('token');
    final patientIdStr = await TokenStorage.getValue('patient_id');

    debugPrint("STORED patient_id: $patientIdStr");

    final patientId = int.tryParse(patientIdStr ?? '0') ?? 0;

    debugPrint("PARSED patient_id: $patientId");

    state = state.copyWith(
      patientId: patientId,
      name: name,
      mobileNo: mobileNo,
      email: email,
      roleId: roleId,
      token: token,

      patientPhoneCheck: AsyncValue.data([
        Patients(
          patientId: patientId,
          name: name,
          mobileNo: mobileNo,
          email: email,
          roleId: roleId != null ? int.tryParse(roleId) : null,
          Token: token,
        ),
      ]),
    );
  }

  Future<void> checkPhonePatient(String mobileNo) async {
    state = state.copyWith(
      patientPhoneCheck: const AsyncValue.loading(),
      error: null,
    );
    try {
      final result = await usecase.checkPhonePatient(mobileNo);
      if (result.isNotEmpty) {
        final p = result.first;
        // Cache the full profile so the edit screen prefills offline.
        try {
          await offlineStore.cachePatientProfile(mobileNo, result);
        } catch (_) {}
        state = state.copyWith(
          patientPhoneCheck: AsyncValue.data(result),
          patientId: p.patientId ?? state.patientId,
          name:     p.name     ?? state.name,
          mobileNo: p.mobileNo ?? state.mobileNo,
          email:    p.email    ?? state.email,
        );
        if (p.patientId != null) await TokenStorage.saveValue('patient_id', p.patientId!.toString());
        if (p.name     != null) await TokenStorage.saveValue('name',      p.name!);
        if (p.mobileNo != null) await TokenStorage.saveValue('mobile_no', p.mobileNo!);
        if (p.email    != null) await TokenStorage.saveValue('email',     p.email!);
      } else {
        state = state.copyWith(patientPhoneCheck: AsyncValue.data(result));
      }
    } catch (e) {
      // Network down — serve the cached profile instead of an error state so
      // the edit/profile screen still prefills.
      try {
        final cached = await offlineStore.getCachedPatientProfile(mobileNo);
        if (cached.isNotEmpty) {
          final p = cached.first;
          state = state.copyWith(
            patientPhoneCheck: AsyncValue.data(cached),
            patientId: p.patientId ?? state.patientId,
            name:     p.name     ?? state.name,
            mobileNo: p.mobileNo ?? state.mobileNo,
            email:    p.email    ?? state.email,
          );
          return;
        }
      } catch (cacheErr) {
        debugPrint('[PatientLoginVM] profile cache load failed: $cacheErr');
      }
      state = state.copyWith(
        patientPhoneCheck: AsyncValue.error(e, StackTrace.current),
        error: e.toString(),
      );
    }
  }


  


  Future<List<Patients>> mobileExistPatient(String mobileNo) async {
    try {
      return await usecase.mobileExistPatient(mobileNo);
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return [];
    }
  }

  void clearError() => state = state.copyWith(clearError: true);

  Future<void> logout() async {
    await TokenStorage.clear();
    state = const PatientLoginState();
  }
}
