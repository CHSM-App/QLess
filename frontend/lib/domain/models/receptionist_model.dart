// Field names such as Token / DOB mirror the server JSON and are used across
// the app; renaming them is a separate change.
// ignore_for_file: non_constant_identifier_names
import 'package:json_annotation/json_annotation.dart';
part 'receptionist_model.g.dart';

@JsonSerializable()
class ReceptionistApiModel {
  @JsonKey(name: 'recep_id')    final int?    recepId;
  @JsonKey(name: 'name')        final String? name;
  @JsonKey(name: 'mobile_no')   final String? mobileNo;
  @JsonKey(name: 'email')       final String? email;
  @JsonKey(name: 'Address')     final String? address;
  @JsonKey(name: 'gender_id')   final int?    genderId;
  @JsonKey(name: 'clinic_id')   final String? clinicId;
  @JsonKey(name: 'img_url')     final String? imgUrl;
  @JsonKey(name: 'active_status') final int?  activeStatus;
  @JsonKey(name: 'created_at')  final String? createdAt;
   
   @JsonKey(name: 'role_id')
  final int? roleId;
  @JsonKey(name: 'token')
  final String? Token;
  @JsonKey(name: 'doctor_id')
  final int? doctorId;
  @JsonKey(name: 'doctor_mobile')
  final String? doctorMobile;
  // every clinic they work in, comma-separated ids (migration 044); clinicId is the home one
  @JsonKey(name: 'clinic_ids')
  final String? clinicIds;

  const ReceptionistApiModel({
    this.recepId,
    this.name,
    this.mobileNo,
    this.email,
    this.address,
    this.genderId,
    this.clinicId,
    this.imgUrl,
    this.activeStatus,
    this.createdAt,
    this.roleId,
    this.Token,
    this.doctorId,
    this.doctorMobile,
    this.clinicIds,
  });

  List<String> get clinicIdList => (clinicIds ?? '')
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  bool get isActive => activeStatus == 1;

  factory ReceptionistApiModel.fromJson(Map<String, dynamic> json) {
    // clinic_id may come as INT from SQL Server — normalise to String before generated parser runs
    final raw = json['clinic_id'];
    if (raw != null && raw is! String) {
      json = Map<String, dynamic>.from(json)..['clinic_id'] = raw.toString();
    }
    return _$ReceptionistApiModelFromJson(json);
  }

  Map<String, dynamic> toJson() => _$ReceptionistApiModelToJson(this);
}
