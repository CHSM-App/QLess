import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:qless/core/storage/token_storage.dart';
import 'package:qless/data/api/api_service.dart';
import 'package:qless/domain/models/doctor_details.dart';
import 'package:qless/domain/models/medicine.dart';
import 'package:qless/domain/models/otp_response.dart';
import 'package:qless/domain/repository/doctor_login_repo.dart';

class DoctorLoginImpl implements DoctorLoginRepository {
  final ApiService apiService;

  DoctorLoginImpl(this.apiService);

  @override
  Future<dynamic> addDoctorDetails(
    DoctorDetails doctorLogin, {
    File? doctorImage,
    List<File>? clinicImages,
    String? loginTicket,
  }) async {
    MultipartFile? multipartDoctorImage;
    List<MultipartFile>? multipartClinicImages;

    if (doctorImage != null) {
      multipartDoctorImage = await MultipartFile.fromFile(
        doctorImage.path,
        filename: p.basename(doctorImage.path),
      );
    }

    if (clinicImages != null && clinicImages.isNotEmpty) {
      multipartClinicImages = await Future.wait(
        clinicImages.map((f) => MultipartFile.fromFile(
              f.path,
              filename: p.basename(f.path),
            )),
      );
    }

    return apiService.addDoctorMultipart(
      doctorLogin.doctorId,
      doctorLogin.name ?? "",
      doctorLogin.email ?? "",
      doctorLogin.mobile ?? "",
      doctorLogin.qualification ?? "",
      doctorLogin.licenseNo ?? "",
      doctorLogin.experience?.toString() ?? "0",
      doctorLogin.specialization ?? "",
      doctorLogin.roleId ?? 0,
      doctorLogin.clinicName ?? "",
      doctorLogin.clinicAddress ?? "",
      // No location → empty (server stores NULL); "0" pinned the clinic at 0°,0°.
      doctorLogin.latitude?.toString() ?? "",
      doctorLogin.longitude?.toString() ?? "",
      doctorLogin.consultationFee != null
          ? doctorLogin.consultationFee.toString()
          : "0",
      doctorLogin.websiteName ?? "",
      doctorLogin.clinicEmail ?? "",
      doctorLogin.clinicContact ?? "",
      doctorLogin.genderId ?? 0,
      multipartDoctorImage,
      multipartClinicImages,
      loginTicket,
    );
  }

  @override
  Future<List<DoctorDetails>> checkPhoneDoctor(
    String mobile, {
    bool saveIdentity = true,
  }) async {
    final response = await apiService.checkPhoneDoctor(mobile);

    if (response.isNotEmpty) {
      await TokenStorage.saveValue('doctor_id', response[0].doctorId.toString());
      await TokenStorage.saveValue('doctor_name', response[0].name.toString());
      // A receptionist session calls this with the LINKED DOCTOR's mobile, so
      // the generic identity keys must stay untouched — writing them there
      // replaced the receptionist's own name/mobile/role_id with the doctor's,
      // and after a restart the app came back up wearing the doctor's profile.
      if (saveIdentity) {
        await TokenStorage.saveValue('name', response[0].name.toString());
        await TokenStorage.saveValue('mobile', response[0].mobile.toString());
        await TokenStorage.saveValue('email', response[0].email.toString());
        await TokenStorage.saveValue('role_id', response[0].roleId.toString());
      }
      await TokenStorage.saveValue('clinic_name', response[0].clinicName.toString());
      await TokenStorage.saveValue('clinic_address', response[0].clinicAddress ?? '');
      await TokenStorage.saveValue('token', response[0].Token.toString());
      final clinicId = response[0].clinicId;
      if (clinicId != null &&
          clinicId.trim().isNotEmpty &&
          clinicId.trim().toLowerCase() != 'null') {
        await TokenStorage.saveValue('clinic_id', clinicId);
      }
    }
    return response;
  }

  @override
  Future<dynamic> addMedicine(Medicine mediciene) {
    return apiService.addMedicine(mediciene);
  }

  @override
  Future<dynamic> updateMedicine(Medicine medicine) {
    return apiService.updateMedicine(medicine.doctorId ?? 0, medicine.medicineId ?? 0, medicine);
  }

  @override
  Future<List<Medicine>> fetchMedicineTypes() {
    return apiService.fetchMedicineTypes();
  }

  @override
  Future<List<Medicine>> fetchAllMedicines(int doctorId) {
    return apiService.fetchAllMedicines(doctorId);
  }

  @override
  Future<List<Medicine>> getMedicineSuggestions(String query) {
    return apiService.getMedicineSuggestions(query);
  }

   @override
  Future<dynamic> updateLeadTime(DoctorDetails doctor ) {
    return apiService.updateLeadTime(doctor);
  }

  @override
  Future<List<DoctorDetails>> mobileExistDoctor(String mobile) {
    return apiService.mobileExistDoctor(mobile);
  }

  @override
  Future<List<String>> fetchClinicGallery(String clinicId) async {
    final result = await apiService.fetchClinicGallery(clinicId);
    return result.map((e) => e.imageUrl ?? '').where((url) => url.isNotEmpty).toList();
  }

  @override
  Future<dynamic> deleteClinicGallery(String clinicId, List<String> imageUrls) {
    return apiService.deleteClinicGallery({
      "clinic_id": clinicId,
      "image_urls": imageUrls,
    });
  }

  @override
  Future<List<DoctorDetails>> fetchDoctorsByClinic(String clinicId) {
    return apiService.getDoctorsByClinic(clinicId);
  }

  @override
  Future<List<DoctorDetails>> getDoctorProfileByClinic({String? clinicId, int? doctorId}) {
    return apiService.getDoctorProfileByClinic(clinicId, doctorId);
  }

  
  @override
  Future<List<DoctorDetails>> getClinicsForDoctor(int doctorId) {
    return apiService.getClinicsForDoctor(doctorId);
  }

  @override
  Future<dynamic> addClinic(DoctorDetails clinic, {List<File>? clinicImages}) async {
    List<MultipartFile>? multipartImages;
    if (clinicImages != null && clinicImages.isNotEmpty) {
      multipartImages = await Future.wait(
        clinicImages.map((f) => MultipartFile.fromFile(f.path, filename: p.basename(f.path))),
      );
    }
    return apiService.addClinicMultipart(
      clinic.doctorId ?? 0,
      clinic.clinicName ?? '',
      clinic.clinicAddress ?? '',
      clinic.latitude?.toString() ?? '',
      clinic.longitude?.toString() ?? '',
      clinic.consultationFee?.toString() ?? '0',
      clinic.websiteName ?? '',
      clinic.clinicEmail ?? '',
      clinic.clinicContact ?? '',
      multipartImages,
    );
  }

  @override
  Future<dynamic> updateClinic(DoctorDetails clinic, {List<File>? clinicImages}) async {
    List<MultipartFile>? multipartImages;
    if (clinicImages != null && clinicImages.isNotEmpty) {
      multipartImages = await Future.wait(
        clinicImages.map((f) => MultipartFile.fromFile(f.path, filename: p.basename(f.path))),
      );
    }
    return apiService.updateClinicMultipart(
      clinic.clinicId ?? '',
      clinic.doctorId ?? 0,
      clinic.clinicName ?? '',
      clinic.clinicAddress ?? '',
      clinic.latitude?.toString() ?? '',
      clinic.longitude?.toString() ?? '',
      clinic.consultationFee?.toString() ?? '0',
      clinic.websiteName ?? '',
      clinic.clinicEmail ?? '',
      clinic.clinicContact ?? '',
      multipartImages,
    );
  }

  @override
  Future<dynamic> deleteClinic(String clinicId, int doctorId) {
    return apiService.deleteClinic(clinicId, doctorId);
  }

  @override
  Future<OtpResponse> sendOtp(OtpResponse payload) {
    return apiService.sendOtp(payload);
  }

  @override
  Future<OtpResponse> verifyOtp(OtpResponse payload) {
    return apiService.verifyOtp(payload);
  }

}
