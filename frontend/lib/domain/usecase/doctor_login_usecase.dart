import 'dart:io';

import 'package:qless/domain/models/doctor_details.dart';
import 'package:qless/domain/models/medicine.dart';
import 'package:qless/domain/models/otp_response.dart';
import 'package:qless/domain/repository/doctor_login_repo.dart';

class DoctorLoginUsecase {
  final DoctorLoginRepository doctorLoginRepository;

  DoctorLoginUsecase(this.doctorLoginRepository);

  Future<dynamic> addDoctorDetails(
    DoctorDetails doctorLogin, {
    File? doctorImage,
    List<File>? clinicImages,
    String? loginTicket,
  }) {
    return doctorLoginRepository.addDoctorDetails(
      doctorLogin,
      doctorImage: doctorImage,
      clinicImages: clinicImages,
      loginTicket: loginTicket,
    );
  }

  Future<List<DoctorDetails>> checkPhoneDoctor(
    String mobile, {
    bool saveIdentity = true,
  }) {
    return doctorLoginRepository.checkPhoneDoctor(
      mobile,
      saveIdentity: saveIdentity,
    );
  }

    Future<dynamic> addMedicine(Medicine medicine) {
    return doctorLoginRepository.addMedicine(medicine);
  }

  Future<dynamic> updateMedicine(Medicine medicine) {
    return doctorLoginRepository.updateMedicine(medicine);
  }

    Future<List<Medicine>> fetchMedicineTypes() {
    return doctorLoginRepository.fetchMedicineTypes();
  }

     Future<List<Medicine>> fetchAllMedicines(int doctorId) {
    return doctorLoginRepository.fetchAllMedicines(doctorId);
  }

    Future<List<Medicine>> getMedicineSuggestions(String query) {
    return doctorLoginRepository.getMedicineSuggestions(query);
  }

  Future<dynamic> updateLeadTime(DoctorDetails doctor) {
    return doctorLoginRepository.updateLeadTime(doctor);
  }

  Future<List<DoctorDetails>> mobileExistDoctor(String mobile) {
    return doctorLoginRepository.mobileExistDoctor(mobile);
  }

  Future<List<String>> fetchClinicGallery(String clinicId) {
    return doctorLoginRepository.fetchClinicGallery(clinicId);
  }

  Future<dynamic> deleteClinicGallery(String clinicId, List<String> imageUrls) {
    return doctorLoginRepository.deleteClinicGallery(clinicId, imageUrls);
  }
  
  Future<OtpResponse> sendOtp(OtpResponse payload) {
    return doctorLoginRepository.sendOtp(payload);
  }

  Future<OtpResponse> verifyOtp(OtpResponse payload) {
    return doctorLoginRepository.verifyOtp(payload);
  }

  Future<List<DoctorDetails>> fetchDoctorsByClinic(String clinicId) {
    return doctorLoginRepository.fetchDoctorsByClinic(clinicId);
  }

  Future<List<DoctorDetails>> getDoctorProfileByClinic({String? clinicId, int? doctorId}) {
    return doctorLoginRepository.getDoctorProfileByClinic(clinicId: clinicId, doctorId: doctorId);
  }

  Future<List<DoctorDetails>> getClinicsForDoctor(int doctorId) {
    return doctorLoginRepository.getClinicsForDoctor(doctorId);
  }

  Future<dynamic> addClinic(DoctorDetails clinic, {List<File>? clinicImages}) {
    return doctorLoginRepository.addClinic(clinic, clinicImages: clinicImages);
  }

  Future<dynamic> updateClinic(DoctorDetails clinic, {List<File>? clinicImages}) {
    return doctorLoginRepository.updateClinic(clinic, clinicImages: clinicImages);
  }

  Future<dynamic> deleteClinic(String clinicId, int doctorId) {
    return doctorLoginRepository.deleteClinic(clinicId, doctorId);
  }
}
