import 'package:dio/dio.dart';
import 'package:qless/core/constant.dart';
import 'package:qless/domain/models/appointment_list.dart';
import 'package:qless/domain/models/appointment_request_model.dart';
import 'package:qless/domain/models/appointment_response_model.dart';
import 'package:qless/domain/models/available_slots.dart';
import 'package:qless/domain/models/doctor_availability_model.dart';
import 'package:qless/domain/models/doctor_details.dart';
import 'package:qless/domain/models/doctor_schedule_model.dart';
import 'package:qless/domain/models/master_data.dart';
import 'package:qless/domain/models/family_member.dart';
import 'package:qless/domain/models/medicine.dart';
import 'package:qless/domain/models/otp_response.dart';
import 'package:qless/domain/models/patients.dart';
import 'package:qless/domain/models/prescription.dart';
import 'package:qless/domain/models/queue_preview_model.dart';
import 'package:qless/domain/models/review_model.dart';
import 'package:qless/domain/models/today_queue_model.dart';
import 'package:qless/domain/models/review_request_model.dart';
import 'package:qless/domain/models/receptionist_model.dart';

import 'package:qless/domain/models/token_response.dart';
import 'package:retrofit/retrofit.dart';
part 'api_service.g.dart';

@RestApi(baseUrl: baseUrl) // <-- replace with your base URL
abstract class ApiService {
  factory ApiService(Dio dio, {String baseUrl}) = _ApiService;
  @GET("/")
  Future<HttpResponse<dynamic>> checkHealth();

  //----------------------------------------//LOGIN API //---------------------------------
  @POST("login/CreateLogin")
  Future<TokenResponse> createLogin(@Body() TokenResponse tokenResponse);

  @POST("login/refreshAccessToken")
  Future<TokenResponse> refreshAccessToken(@Body() TokenResponse tokenResponse);

  @POST("login/saveFirebaseToken")
  Future<dynamic> saveFcmToken(@Body() TokenResponse token);

  @POST("login/logout")
  Future<dynamic> logOut(@Body() TokenResponse tokenResponse);

  
  @POST("login/send-otp")
  Future<OtpResponse> sendOtp(@Body() OtpResponse otpRequest);

  @POST("login/verify-otp")
  Future<OtpResponse> verifyOtp(@Body() OtpResponse otpRequest);

  //---------------------------------------------------------------------------------------------------------------------------------------//
  //------------------------------------------//DOCTOR API//---------------------------------------
  // GET API
  @GET("login/checkPhoneDoctor")
  Future<List<DoctorDetails>> checkPhoneDoctor(@Query("mobile") String mobile);

  @GET("login/getDoctorProfileByClinic")
  Future<List<DoctorDetails>> getDoctorProfileByClinic(
    @Query("clinic_id") String? clinicId,
    @Query("doctor_id") int? doctorId,
  );

  @GET("login/mobileExistDoctor")
  Future<List<DoctorDetails>> mobileExistDoctor(@Query("mobile") String mobile);

  @GET("doctor/users/getMedicineTypes")
  Future<List<Medicine>> fetchMedicineTypes();

  @GET("doctor/users/getAllMedicines/{doctor_id}")
  Future<List<Medicine>> fetchAllMedicines(@Path("doctor_id") int doctorId);

  @GET("doctor/users/getMedicineSuggestions")
  Future<List<Medicine>> getMedicineSuggestions(@Query("q") String query);

  @GET("doctor/users/getDoctorSchedule/{doctor_id}")
  Future<DoctorScheduleModel> getDoctorSchedule(
    @Path("doctor_id") int doctorId, {
    @Query("clinic_id") String? clinicId,
  });

  @GET("doctor/users/appointmentWisePrescription/{appointment_id}")
  Future<List<PrescriptionModel>> appointmentWisePrescription(
    @Path("appointment_id") int appointmentId,
  );

  @GET("doctor/users/patientAppointmentList/{doctor_id}")
  Future<List<AppointmentList>> fetchPatientAppointments(
    @Path("doctor_id") int doctorId, {
    @Query("clinic_id") String? clinicId,
  });

  @GET("doctor/users/appointment/getTodayQueue/{doctor_id}")
  Future<List<TodayQueueModel>> getTodayQueue(
    @Path("doctor_id") int doctorId, {
    @Query("clinic_id") String? clinicId,
  });

  @GET("doctor/users/clinicGallery/{clinic_id}")
  Future<List<DoctorDetails>> fetchClinicGallery(
    @Path("clinic_id") String clinicId,
  );

  @GET("doctor/users/getDoctorsByClinic/{clinic_id}")
  Future<List<DoctorDetails>> getDoctorsByClinic(
    @Path("clinic_id") String clinicId,
  );

  @GET("login/getClinicsForDoctor/{doctor_id}")
  Future<List<DoctorDetails>> getClinicsForDoctor(
    @Path("doctor_id") int doctorId,
  );

  @MultiPart()
  @POST("login/addClinic")
  Future<dynamic> addClinicMultipart(
    @Part(name: "doctor_id") int doctorId,
    @Part(name: "clinic_name") String clinicName,
    @Part(name: "clinic_address") String clinicAddress,
    @Part(name: "latitude") String latitude,
    @Part(name: "longitude") String longitude,
    @Part(name: "consultation_fee") String consultationFee,
    @Part(name: "website_name") String websiteName,
    @Part(name: "clinic_email") String clinicEmail,
    @Part(name: "clinic_contact") String clinicContact,
    @Part(name: "clinic_images") List<MultipartFile>? clinicImages,
  );

  @MultiPart()
  @PUT("login/updateClinic")
  Future<dynamic> updateClinicMultipart(
    @Part(name: "clinic_id") String clinicId,
    @Part(name: "doctor_id") int doctorId,
    @Part(name: "clinic_name") String clinicName,
    @Part(name: "clinic_address") String clinicAddress,
    @Part(name: "latitude") String latitude,
    @Part(name: "longitude") String longitude,
    @Part(name: "consultation_fee") String consultationFee,
    @Part(name: "website_name") String websiteName,
    @Part(name: "clinic_email") String clinicEmail,
    @Part(name: "clinic_contact") String clinicContact,
    @Part(name: "clinic_images") List<MultipartFile>? clinicImages,
  );

  @DELETE("login/doctor/{id}/image")
  Future<dynamic> removeDoctorImage(@Path("id") int id);

  @DELETE("login/patient/{id}/image")
  Future<dynamic> removePatientImage(@Path("id") int id);

  @DELETE("login/deleteClinic/{clinic_id}/{doctor_id}")
  Future<dynamic> deleteClinic(
    @Path("clinic_id") String clinicId,
    @Path("doctor_id") int doctorId,
  );

  @DELETE("doctor/index/delete/clinicGallery")
  Future<dynamic> deleteClinicGallery(
    @Body() Map<String, dynamic> body,
  );


  //  POST API
  // @POST("login/addDoctorDetails")
  // Future<dynamic> addDoctorDetails(@Body() DoctorDetails doctorLogin);

  @MultiPart()
  @POST("login/doctor")
  Future<dynamic> addDoctorMultipart(
    @Part(name: "doctor_id") int? doctorId,
    @Part(name: "name") String name,
    @Part(name: "email") String email,
    @Part(name: "mobile") String mobile,
    @Part(name: "qualification") String qualification,
    @Part(name: "license_no") String licenseNo,
    @Part(name: "experience") String experience,
    @Part(name: "specialization") String specialization,
    @Part(name: "role_id") int roleId,
    @Part(name: "clinic_name") String clinicName,
    @Part(name: "clinic_address") String clinicAddress,
    @Part(name: "latitude") String latitude,
    @Part(name: "longitude") String longitude,
    @Part(name: "consultation_fee") String consultationFee,
    @Part(name: "website_name") String websiteName,
    @Part(name: "clinic_email") String clinicEmail,
    @Part(name: "clinic_contact") String clinicContact,
    @Part(name: "gender_id") int genderId,
    @Part(name: "doctor_image") MultipartFile? doctorImage,
    @Part(name: "clinic_images") List<MultipartFile>? clinicImages,
    // OTP proof for this mobile (/login/verify-otp). Required by the server
    // for registration and for a mobile change once its flags are on.
    @Part(name: "loginTicket") String? loginTicket,
  );


  @POST("doctor/insert/insertMedicine")
  Future<dynamic> addMedicine(@Body() Medicine medicine);

  @PUT("doctor/index/updateMedicine/{doctor_id}/{medicine_id}")
  Future<dynamic> updateMedicine(
    @Path("doctor_id") int doctorId,
    @Path("medicine_id") int medicineId,
    @Body() Medicine medicine,
  );

  @POST("doctor/insert/insertPrescription")
  Future<dynamic> insertPrescription(@Body() PrescriptionModel prescription);

  // kind: 'prescription' (doctor) | 'followup' (doctor or reception)
  @POST("doctor/insert/sendWhatsApp")
  Future<dynamic> sendWhatsApp(@Body() Map<String, dynamic> body);

  @POST("doctor/insert/saveDoctorSchedule")
  Future<dynamic> saveDoctorSchedule(
    @Body() Map<String, dynamic> body,
  );

  //---------------------------- DOCTOR LEAVE / SUTTI ----------------------------
  @POST("doctor/insert/addDoctorLeave")
  Future<dynamic> addDoctorLeave(
    @Body() Map<String, dynamic> body,
  );

  @GET("doctor/insert/doctorLeaves/{doctor_id}")
  Future<dynamic> getDoctorLeaves(
    @Path("doctor_id") int doctorId,
  );

  @POST("doctor/insert/cancelDoctorLeave")
  Future<dynamic> cancelDoctorLeave(
    @Body() Map<String, dynamic> body,
  );

  @GET("patient/users/getDoctorLeaveDates/{doctor_id}/{clinic_id}")
  Future<dynamic> getDoctorLeaveDates(
    @Path("doctor_id") int doctorId,
    @Path("clinic_id") String clinicId,
  );

  @POST("doctor/insert/appointment/queueNext")
  Future<AppointmentResponseModel> queueNext(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  @POST("doctor/insert/appointment/queueStart")
  Future<AppointmentResponseModel> queueStart(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  @POST("doctor/insert/appointment/queuePause")
  Future<AppointmentResponseModel> queuePause(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  @POST("doctor/insert/appointment/queueStop")
  Future<AppointmentResponseModel> queueStop(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  @POST("doctor/insert/appointment/stopBooking")
  Future<AppointmentResponseModel> stopBooking(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  @POST("doctor/insert/appointment/queueSkip")
  Future<AppointmentResponseModel> queueSkip(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  @POST("doctor/insert/appointment/queueRecall")
  Future<AppointmentResponseModel> queueRecall(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  @POST("doctor/insert/appointment/startSession")
Future<AppointmentResponseModel> startSession(
  @Body() AppointmentRequestModel appointmentRequest,
);

@POST("doctor/insert/appointment/endSession")
Future<AppointmentResponseModel> endSession(
  @Body() AppointmentRequestModel appointmentRequest,
);

@POST("doctor/insert/appointment/queuePauseEmergency/{queue_id}")
Future<AppointmentResponseModel> queuePauseEmergency(
  @Path("queue_id") int queueId,
);

  @POST("doctor/insert/appointment/cancelByDoctor")
  Future<AppointmentResponseModel> cancelByDoctor(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  @POST("doctor/insert/appointment/reschedule")
  Future<AppointmentResponseModel> rescheduleByDoctor(
    @Body() Map<String, dynamic> body,
  );

  @POST("doctor/insert/walkInBook")
  Future<AppointmentResponseModel> walkInBook(
    @Body() Map<String, dynamic> body,
  );

  @POST("doctor/insert/addQueueStartTime/")
  Future<dynamic> updateLeadTime(
     @Body() DoctorDetails doctor
  );


  // DELETE API
  @DELETE("doctor/index/deleteMedicine/{doctor_id}/{medicine_id}")
  Future<Medicine> deleteMedicine(
    @Path("doctor_id") int doctorId,
    @Path("medicine_id") int medicineId,
  );

  //------------------------------------------------------------------------------------------------------------------------//
  //-------------------------------------------//PATIENT API//----------------------------------------------
  // GET API
  @GET("login/checkPhonePatient")
  Future<List<Patients>> checkPhonePatient(@Query("mobileNo") String mobileNo);

  @GET("login/mobileExistPatient")
  Future<List<Patients>> mobileExistPatient(@Query("mobile_no") String mobileNo);

  @GET("patient/users/fetchFamilyMembers/{family_id}")
  Future<List<FamilyMember>> fetchFamilyMembers(
    @Path("family_id") int familyId, {
    // Clinic staff: the mobile they looked the family up by (server checks it).
    @Query("mobile") String? mobile,
  });

  @GET("patient/users/getDoctors/{patient_id}")
  Future<List<DoctorDetails>> fetchDoctors(@Path("patient_id") int patientId);

  @GET("patient/users/getDoctorAvailability/{doctor_id}/{clinic_id}")
  Future<List<DoctorAvailabilityModel>> getDoctorAvailability(
    @Path("doctor_id") int doctorId,
    @Path("clinic_id") String clinicId,
  );

  @GET("patient/users/getPatientAppointments/{family_id}")
  Future<List<AppointmentList>> getPatientAppointments(
    @Path("family_id") int familyId,
  );

  @GET("patient/users/favoriteDoctors/{patient_id}")
  Future<dynamic> getFavoriteDoctors(
    @Path("patient_id") int patientId,
  );

  @GET("patient/users/favoriteDoctor/{patient_id}/{doctor_id}/{clinic_id}")
  Future<dynamic> getFavoriteDoctor(
    @Path("patient_id") int patientId,
    @Path("doctor_id") int doctorId,
    @Path("clinic_id") String clinicId,
  );

  @GET("patient/users/patientPrescriptionDetails/{prescription_id}")
  Future<List<PrescriptionModel>> patientPrescriptionDetails(
    @Path("prescription_id") int prescriptionId,
  );

  @GET("patient/users/patientPrescriptionList/{patient_id}")
  Future<List<PrescriptionModel>> patientPrescriptionList(
    @Path("patient_id") int patientId,
  );

  // Was @GET with @Body() — invalid REST and crashes retrofit_generator
  // (`_displayString` null check). The backend reads req.body, so POST is
  // the semantically correct verb anyway. Backend route also needs to flip
  // from router.get → router.post (Patient/users.js).
  @POST("patient/users/appointment/getAvailability")
  Future<AppointmentResponseModel> getAppointmentAvailability(
    @Body() AppointmentRequestModel appointmentRequest,
  );


 @GET("patient/users/review/doctor/{doctor_id}/{clinic_id}")
  Future<List<ReviewModel>> getDoctorReviews(@Path("doctor_id") int doctorId, @Path("clinic_id") String clinicId);

  @GET("patient/users/appointment/getBookedSlots/{doctor_id}/{clinic_id}")
  Future<List<MonthSlotData>> getBookedSlots(
    @Path("doctor_id") int doctorId,
    @Path("clinic_id") String clinicId,
  );

  @GET("patient/users/review/appointment/{appointment_id}")
  Future<List<ReviewModel>> getAppointmentReviews(
    @Path("appointment_id") int appointmentId,
  );


  // ── Notifications inbox ─────────────────────────────────────────────────
  // Return type kept as Future<dynamic> (caller casts to List). Two avoided
  // traps in retrofit_generator 10.x:
  //   - Future<List<dynamic>>      → crashes the generator (`_displayString`
  //                                  null check on the inner `dynamic`).
  //   - Future<List<Map<String,…>> → generator emits `Map.fromJson(...)`,
  //                                  which doesn't compile (no such ctor).
  // Future<dynamic> sidesteps the deserialization machinery entirely.
  @GET("patient/users/getNotifications/{patient_id}")
  Future<dynamic> getNotifications(@Path("patient_id") int patientId);

  @POST("patient/users/markNotificationRead")
  Future<dynamic> markNotificationRead(@Body() Map<String, dynamic> body);

  @POST("patient/users/markAllNotificationsRead/{patient_id}")
  Future<dynamic> markAllNotificationsRead(@Path("patient_id") int patientId);

  // ── Clinic medicine stock — { success, data: [...] }, see clinic_stock.dart
  @GET("doctor/stock/{clinic_id}")
  Future<dynamic> getClinicStock(@Path("clinic_id") String clinicId);

  @GET("doctor/stock/{clinic_id}/movements")
  Future<dynamic> getStockMovements(
    @Path("clinic_id") String clinicId,
    @Query("medicine_id") int? medicineId,
  );

  /// { clinic_id, medicine_id, unit, reorder_level, sale_price } — all replaced
  @PUT("doctor/stock/item")
  Future<dynamic> saveStockItem(@Body() Map<String, dynamic> body);

  /// { client_uuid, clinic_id, medicine_id, qty, reason, unit_cost, note }
  @POST("doctor/stock/movement")
  Future<dynamic> addStockMovement(@Body() Map<String, dynamic> body);

  // // POST API
  // @POST("login/addPatientDetails")
  // Future<dynamic> addPatient(@Body() Patients patient);

  @MultiPart()
  @POST("login/patient")
  Future<dynamic> addPatientMultipart(
    @Part(name: "patient_id") int? patientId,
    @Part(name: "name") String name,
    @Part(name: "mobile_no") String mobileNo,
    @Part(name: "email") String email,
    @Part(name: "address") String address,
    @Part(name: "gender_id") int genderId,
    @Part(name: "DOB") String dob,
    @Part(name: "blood_group_id") int bloodGroupId,
    @Part(name: "weight") String weight,
    @Part(name: "image") MultipartFile? image,
    // OTP proof for this mobile (/login/verify-otp). Required by the server
    // for registration and for a mobile change once its flags are on.
    @Part(name: "loginTicket") String? loginTicket,
  );

  @POST("patient/insert/insertFamilyMember")
  Future<dynamic> addFamilyMember(@Body() FamilyMember member);

  @POST("patient/insert/appointment/book")
  Future<AppointmentResponseModel> bookAppointment(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  @POST("patient/insert/rescheduleAppointment")
  Future<AppointmentResponseModel> rescheduleAppointment(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  @POST("patient/insert/appointment/markArrived")
  Future<AppointmentResponseModel> markArrived(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  @POST("patient/insert/cancelAppointment/{appointment_id}")
  Future<AppointmentResponseModel> cancelAppointment(
    @Path("appointment_id") int appointmentId,
  );

  @POST("patient/insert/appointment/queueStatus")
  Future<AppointmentResponseModel> updateQueueStatus(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  @POST("patient/insert/favoriteDoctor/add")
  Future<dynamic> addFavoriteDoctor(@Body() Map<String, dynamic> body);

  // REVIEW API (appointment-based)
  @POST("patient/insert/review/add")
  Future<dynamic> addAppointmentReview(
    @Body() ReviewRequestModel reviewRequest,
  );

  @POST("patient/insert/queueEstimate")
  Future<QueuePreviewResponseModel> queueEstimate(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  @POST("patient/insert/queuePreviewEstimate")
  Future<QueuePreviewResponseModel> queuePreviewEstimate(
    @Body() AppointmentRequestModel appointmentRequest,
  );

  //DELETE API
  @DELETE("patient/index/deleteFamilyMember/{member_id}")
  Future<FamilyMember> deleteFamilyMember(@Path("member_id") int memberId);

  @DELETE("patient/index/favoriteDoctor/{patient_id}/{doctor_id}/{clinic_id}")
  Future<dynamic> deleteFavoriteDoctor(
    @Path("patient_id") int patientId,
    @Path("doctor_id") int doctorId,
    @Path("clinic_id") String clinicId,
  );

  //------------------------------------------------------------------------------------------------------------------------------------//
  //-----------------------------------------//PATIENT AND DOCTOR COMMON API//------------------------------

  @GET("users/fetchGenderList")
  Future<List<GenderModel>> fetchGenderList();

  @GET("users/fetchRelationList")
  Future<List<RelationModel>> fetchRelationList();

  @GET("users/fetchBloodGroupList")
  Future<List<BloodGroupModel>> fetchBloodGroupList();

  //------------------------------------------------------------------------------------------------------------------------------------//
  //-----------------------------------------//RECEPTIONIST API//------------------------------

  @GET("login/checkPhoneReceptionist")
  Future<List<ReceptionistApiModel>> checkPhoneReceptionist(
    @Query("mobile_no") String mobileNo,
  );

  @GET("login/mobileExistReceptionist")
  Future<List<ReceptionistApiModel>> mobileExistReceptionist(
    @Query("mobile_no") String mobileNo,
  );

  @GET("login/receptionist/{clinic_id}")
  Future<List<ReceptionistApiModel>> fetchReceptionists(
    @Path("clinic_id") String clinicId,
  );

  @GET("doctor/users/fetchReceptionistList/{doctor_id}")
  Future<List<ReceptionistApiModel>> fetchReceptionistList(
    @Path("doctor_id") int doctorId,
  );

  @MultiPart()
  @POST("login/receptionist")
  Future<dynamic> addReceptionist(
    @Part(name: "recep_id")   int?           recepId,
    @Part(name: "name")       String         name,
    @Part(name: "mobile_no")  String         mobileNo,
    @Part(name: "email")      String?        email,
    @Part(name: "address")    String?        address,
    @Part(name: "gender_id")  int            genderId,
    @Part(name: "clinic_id")  String?        clinicId,
    @Part(name: "image")      MultipartFile? image,
    @Part(name: "doctor_id")  int?           doctorId,
    @Part(name: "clinic_ids") String?        clinicIds,
  );

  @DELETE("doctor/index/deletereceptionist/{recep_id}")
  Future<dynamic> deleteReceptionist(
    @Path("recep_id") int recepId,
  );
}

