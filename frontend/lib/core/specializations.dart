// Keep in sync with the lists in doctor_registration.dart / doctor_edit_screen.dart.
const kSpecializations = [
  'General Physician', 'Cardiology', 'Dermatology', 'Pediatrics', 'Orthopedics',
  'Neurologist', 'Gynecologist', 'Dentist', 'Ophthalmologist', 'ENT Specialist',
  'Psychiatrist', 'Psychologist', 'Gastroenterologist', 'Nephrologist',
  'Urologist', 'Pulmonologist', 'Endocrinologist', 'Oncologist',
  'Rheumatologist', 'Hematologist', 'Radiologist', 'Pathologist', 'Surgeon',
  'Plastic Surgeon', 'Cardiothoracic Surgeon', 'Neurosurgeon',
  'Anesthesiologist', 'Dermatopathologist', 'Dietitian',
];

/// Only these doctors get the before/after patient photos section.
const kPhotoSpecializations = {
  'Dermatology', 'Plastic Surgeon', 'Dentist',
  'Surgeon', 'Dietitian', 'Ophthalmologist', 'Orthopedics',
  'ENT Specialist', 'Rheumatologist', 'Endocrinologist', 'Oncologist',
  'Neurosurgeon', 'Cardiothoracic Surgeon',
};

/// All known specializations plus any extra ones already used by doctors.
List<String> allSpecialties(Iterable<String> fromDoctors) {
  final seen = kSpecializations.map((s) => s.toLowerCase()).toSet();
  return [
    ...kSpecializations,
    ...fromDoctors.where((s) => seen.add(s.toLowerCase())),
  ];
}
