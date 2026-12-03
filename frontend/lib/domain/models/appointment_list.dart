import 'package:json_annotation/json_annotation.dart';

part 'appointment_list.g.dart';

@JsonSerializable()
class AppointmentList {
  @JsonKey(name: 'appointment_id')
  int? appointmentId;

  @JsonKey(name: 'patient_id')
  int? patientId;
  @JsonKey(name: 'queue_id')
  int? queueId;

  @JsonKey(name: 'slot_id')
  int? slotId;

  @JsonKey(name: 'doctor_id')
  int? doctorId;

  @JsonKey(name: 'family_id')
  int? familyId;

  @JsonKey(name: 'doctor_name')
  String? doctorName;

  @JsonKey(name: 'specialization')
  String? specialization;

  @JsonKey(name: 'experience')
  int? experience;

  @JsonKey(name: 'clinic_id')
  String? clinicId;

  @JsonKey(name: 'clinic_name')
  String? clinicName;

  @JsonKey(name: 'clinic_address')
  String? clinicAddress;

  @JsonKey(name: 'clinic_contact')
  String? clinicContact;

  @JsonKey(name: 'latitude')
  double? latitude;

  @JsonKey(name: 'longitude')
  double? longitude;

  @JsonKey(name: 'gender')
  String? gender;

  @JsonKey(name: 'appointment_date')
  String? appointmentDate;

  @JsonKey(name: 'DOB')
  String? dob;

  @JsonKey(name: 'queue_number')
  int? queueNumber;

  @JsonKey(name: 'booking_type')
  int? bookingType;

  @JsonKey(name: 'start_time')
  String? startTime;

  @JsonKey(name: 'end_time')
  String? endTime;

  @JsonKey(name: 'status')
  String? status;

  @JsonKey(name: 'booking_for')
  String? bookingFor;

  @JsonKey(name: 'user_type')
  int? userType;

  @JsonKey(name: 'patient_name')
  String? patientName;

  @JsonKey(name: 'queue_status')
  int? queueStatus;

  // NEW FIELDS (QUEUE ESTIMATE)
  @JsonKey(name: 'my_queue_number')
  int? myQueueNumber;

  @JsonKey(name: 'patients_ahead')
  int? patientsAhead;

  @JsonKey(name: 'estimated_arrival_time')
  String? estimatedArrivalTime;

  
  @JsonKey(name: 'queue_state')
  String? queueState;

  @JsonKey(name: 'queue_started')
  bool? queueStarted;

  @JsonKey(name: 'is_my_turn')
  bool? isMyTurn;

  @JsonKey(name: 'cancelled_by')
  String? cancelledBy;

  @JsonKey(name: 'total_queue')
  int? totalQueue;

  @JsonKey(name: 'current_serving')
  int? currentServing;

    @JsonKey(name: 'symptoms')
  String? symptoms;

  @JsonKey(name: 'is_reviewed')
  bool? isReviewed;

  @JsonKey(name: 'mobile')
  String? mobile;

  @JsonKey(name: 'patient_mobile')
  String? patientMobile;

  @JsonKey(name: 'is_arrived')
  bool? isArrived;

  @JsonKey(name: 'arrived_at')
  String? arrivedAt;

  // WhatsApp reminder: null = not attempted; queued/accepted/sent/delivered/read/failed
  @JsonKey(name: 'reminder_status')
  String? reminderStatus;


  AppointmentList({
    this.queueId,
    this.slotId,
    this.queueState,
    this.appointmentId,
    this.patientId,
    this.doctorId,
    this.familyId,
    this.doctorName,
    this.specialization,
    this.experience,
    this.clinicId,
    this.gender,
    this.appointmentDate,
    this.dob,
    this.queueNumber,
    this.bookingType,
    this.startTime,
    this.endTime,
    this.status,
    this.userType,
    this.bookingFor,
    this.clinicAddress,
    this.clinicName,
    this.latitude,
    this.longitude,
    this.clinicContact,
    this.queueStatus,

    // NEW
    this.myQueueNumber,
    this.patientsAhead,
    this.estimatedArrivalTime,
    this.queueStarted,
    this.isMyTurn,
    this.cancelledBy,
    this.totalQueue,
    this.currentServing,
    this.symptoms,
    this.isReviewed,
    this.mobile,
    this.patientMobile,
    this.isArrived,
    this.arrivedAt,
  });

  factory AppointmentList.fromJson(Map<String, dynamic> json) =>
      _$AppointmentListFromJson(json);

  Map<String, dynamic> toJson() => _$AppointmentListToJson(this);
}