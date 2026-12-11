import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:qless/core/storage/token_storage.dart';
import 'package:qless/data/api/api_service.dart';
import 'package:qless/domain/models/patients.dart';
import 'package:qless/domain/repository/patient_login_repo.dart';

class PatientLoginImpl implements PatientLoginRepository {
  final ApiService apiService;

  PatientLoginImpl(this.apiService);

  @override
  Future<dynamic> addPatient(Patients patient, {File? image, String? loginTicket}) async {
    MultipartFile? multipartImage;
    if (image != null) {
      multipartImage = await MultipartFile.fromFile(
        image.path,
        filename: p.basename(image.path),
      );
    }

    return apiService.addPatientMultipart(
      patient.patientId,
      patient.name ?? "",
      patient.mobileNo ?? "",
      patient.email ?? "",
      patient.address ?? "",
      patient.genderId ?? 0,
      patient.DOB?.toIso8601String().split('T').first ?? "",
      patient.bloodGroupId ?? 0,
      patient.weight ?? "",
      multipartImage,
      loginTicket,
    );
  }

  @override
  Future<List<Patients>> checkPhonePatient(String mobileNo) async {
    final response = await apiService.checkPhonePatient(mobileNo);

    if (response.isNotEmpty) {
      await TokenStorage.saveValue('patient_id', response[0].patientId.toString());
      await TokenStorage.saveValue('name', response[0].name.toString());
      await TokenStorage.saveValue('mobile_no', response[0].mobileNo.toString());
      await TokenStorage.saveValue('email', response[0].email ?? ''); // null.toString() saved the text "null"
      await TokenStorage.saveValue('role_id', response[0].roleId.toString());
    }
    return response;
  }

  @override
  Future<List<Patients>> mobileExistPatient(String mobileNo) {
    return apiService.mobileExistPatient(mobileNo);
  }

}
