import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
// import 'package:image_picker/image_picker.dart'; // PHOTO SCAN
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qless/core/network/dio_provider.dart' show dioProvider;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qless/core/storage/token_storage.dart';
import 'package:qless/presentation/doctor/providers/doctor_view_model_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Generic default wording; each doctor can replace it with their own via the edit button.
const _defaults = {
  'mr': [
    'मला प्रस्तावित उपचाराचे स्वरूप, त्याचे फायदे, संभाव्य धोके आणि उपलब्ध पर्याय डॉक्टरांनी मला समजेल अशा भाषेत सांगितले आहेत.',
    'मी माझा वैद्यकीय इतिहास, अ‍ॅलर्जी आणि सध्या घेत असलेली औषधे डॉक्टरांना खरी व पूर्ण सांगितली आहेत.',
    'उपचारासाठी आवश्यक असलेली भूल, औषधे, एक्स-रे व इतर तपासण्या आणि प्रक्रिया करण्यास मी संमती देत आहे.',
    'कोणत्याही उपचाराच्या निकालाची हमी देता येत नाही आणि काही वेळा गुंतागुंत होऊ शकते, हे मला समजले आहे. गरज पडल्यास डॉक्टर उपचार योजनेत बदल करू शकतात.',
    'मला प्रश्न विचारण्याची संधी मिळाली असून, मी ही संमती स्वेच्छेने देत आहे.',
  ],
  'en': [
    'The doctor has explained the treatment, its benefits, possible risks and alternatives in a language I understand.',
    'I have given my true and complete medical history, allergies and current medicines.',
    'I consent to the anaesthesia, medicines, X-rays, tests and procedures needed for my treatment.',
    'I understand that no result can be guaranteed and complications can occur; the doctor may change the treatment plan if needed.',
    'I have had the chance to ask questions and I give this consent voluntarily.',
  ],
};


// Extra specialty-specific points, appended to the generic ones. Specialties not listed get none.
const _surgical = {
  'mr': ['शस्त्रक्रियेदरम्यान अनपेक्षित स्थिती उद्भवल्यास, आवश्यक असलेली अतिरिक्त प्रक्रिया किंवा रक्त देणे डॉक्टरांनी करण्यास माझी संमती आहे.'],
  'en': ['If an unexpected condition arises during surgery, I allow the doctor to perform any additional procedure or blood transfusion that is needed.'],
};
const _photo = {
  'mr': ['उपचाराचे निकाल वेगवेगळ्या व्यक्तींमध्ये वेगवेगळे असू शकतात. शिक्षण व नोंदीसाठी माझी छायाचित्रे ओळख उघड न करता घेण्यास माझी हरकत नाही.'],
  'en': ['Results can differ from person to person. I do not object to photographs being taken for records and education without revealing my identity.'],
};
final _extra = {
  'Dentist': {
    'mr': ['दात काढणे, रूट कॅनॉल किंवा इतर दंत उपचारांसाठी अनेक भेटी लागू शकतात, हे मला सांगितले आहे. आधुनिक शिक्षणासाठी माझी छायाचित्रे ओळख उघड न करता वापरण्यास माझी हरकत नाही.'],
    'en': ['I understand that extractions, root canals and other dental treatment may need several visits. I do not object to my photographs being used for education without revealing my identity.'],
  },
  'Surgeon': _surgical, 'Orthopedics': _surgical, 'Neurosurgeon': _surgical,
  'Cardiothoracic Surgeon': _surgical, 'Urologist': _surgical, 'ENT Specialist': _surgical,
  'Ophthalmologist': _surgical, 'Plastic Surgeon': {
    'mr': [..._surgical['mr']!, ..._photo['mr']!], 'en': [..._surgical['en']!, ..._photo['en']!],
  },
  'Gynecologist': {
    'mr': ['मी गर्भवती असल्यास किंवा तशी शक्यता असल्यास ते मी डॉक्टरांना सांगितले आहे. ' + _surgical['mr']![0]],
    'en': ['I have told the doctor if I am or may be pregnant. ${_surgical['en']![0]}'],
  },
  'Dermatology': _photo,
};

const _labels = {
  'mr': {
    'title': 'उपचारासाठी रुग्णाची अथवा नातेवाईकांची संमती',
    'patient': 'पेशंट', 'date': 'दिनांक', 'proc': 'उपचार',
    'psign': 'पेशंटची सही', 'dsign': 'डॉक्टरांची सही व शिक्का',
    'wsign': 'नातेवाईक / व्यक्तीची सही, नाव व नाते',
    'name': 'पेशंटचे नाव', 'age': 'वय', 'gender': 'लिंग',
    'allergy': 'माहित असलेल्या अ‍ॅलर्जीची माहिती', 'meds': 'चालू असलेल्या औषधांची माहिती',
    'Symptoms': 'लक्षणे', 'Diagnosis': 'निदान', 'Medical history': 'मेडिकल हिस्टरी',
    'Findings': 'तपासणी निष्कर्ष', 'Tests': 'तपासण्या', 'Treatment': 'उपचार',
    'Tooth no': 'दात क्रमांक', 'Working length': 'वर्किंग लेंथ',
  },
  'en': {
    'title': 'Patient Consent for Treatment',
    'patient': 'Patient', 'date': 'Date', 'proc': 'Procedure',
    'psign': 'Patient signature', 'dsign': 'Doctor signature & stamp',
    'wsign': 'Relative / person signature, name & relation',
    'name': 'Patient name', 'age': 'Age', 'gender': 'Gender',
    'allergy': 'History of Allergy', 'meds': 'Ongoing Medications',
    'Symptoms': 'Symptoms', 'Diagnosis': 'Diagnosis', 'Medical history': 'Medical History',
    'Findings': 'Findings', 'Tests': 'Tests', 'Treatment': 'Treatment',
    'Tooth no': 'Tooth No', 'Working length': 'Working Length',
  },
};

/// Printable consent form. Language and wording are chosen per doctor (stored on this device).
// The doctor's default (Settings); the button on a consent changes only that patient's visit.
const consentDefaultLangKey = 'consent_default_lang';
// Making a form from a photo is switched off (token cost). Uncomment the blocks marked PHOTO SCAN to bring it back.

class ConsentFormScreen extends ConsumerStatefulWidget {
  final int doctorId;
  final String patientName;
  final String visitId; // patient + appointment: what a scanned form belongs to
  final int appointmentId; // 0 = nothing to keep the printed form with
  final String? specialization;
  final String? patientAge, patientGender;
  // This visit's clinical details (Symptoms, Diagnosis, Medical history, Findings, Tests, Treatment); empty ones are skipped.
  final Map<String, String> caseInfo;
  final String? clinicId;

  const ConsentFormScreen({super.key, required this.doctorId, this.specialization, required this.patientName, required this.visitId, this.appointmentId = 0, this.patientAge, this.patientGender, this.caseInfo = const {}, this.clinicId});

  @override
  ConsumerState<ConsentFormScreen> createState() => _ConsentFormScreenState();
}

class _ConsentFormScreenState extends ConsumerState<ConsentFormScreen> {
  String _lang = 'en';
  List<String>? _custom; // null = use defaults
  String? _caseTitle, _caseTitleEn; // what this consent is for, from the case
  List<Map<String, dynamic>>? _tpl; // doctor's own form read from a photo; null = built-in form
  // A scan belongs to one patient's visit, so the next patient opens with the AI form.
  String _tplKey(String l) => 'consent_scan2_${widget.doctorId}_${widget.visitId}_$l'; // "2": scans from earlier test builds are ignored
  bool _loaded = false;

  // Labels follow the selected language only, never both.
  Map<String, String> get _bi => _labels[_lang]!;

  String _langOf(String s) => RegExp(r'[ऀ-ॿ]').allMatches(s).length > 40 ? 'mr' : 'en';

  String get _langKey => 'consent_lang_${widget.doctorId}_${widget.visitId}';
  // Used only when nothing is filled in: one general text per doctor, specialization and language.
  String _textKey(String l) => 'consent_general_${widget.doctorId}_${widget.specialization ?? ''}_$l';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load([String? lang]) async {
    final p = await SharedPreferences.getInstance();
    // MARATHI off for now: English only.
    // final l = lang ?? p.getString(_langKey) ?? p.getString(consentDefaultLangKey) ?? 'en';
    const String l = 'en';
    // A form scanned from a photo is kept per language.
    // Repair: a form filed under the wrong language (scanned while the other language was selected).
    for (final x in ['mr', 'en']) {
      final raw = p.getString(_tplKey(x));
      if (raw != null && _langOf(raw) != x && p.getString(_tplKey(_langOf(raw))) == null) {
        await p.setString(_tplKey(_langOf(raw)), raw);
        await p.remove(_tplKey(x));
      }
    }
    // PHOTO SCAN: saved scans are not read.
    // List<Map<String, dynamic>>? readTpl(String x) {
      // final raw = p.getString(_tplKey(x));
      // return raw == null ? null : [for (final b in jsonDecode(raw) as List) Map<String, dynamic>.from(b as Map)];
    // }
    List<Map<String, dynamic>>? readTpl(String x) => null;
    var tpl = readTpl(l);
    // No form in this language yet but one exists in the other: AI translates it once, then it is kept.
    var src = readTpl(l == 'mr' ? 'en' : 'mr');
    if (tpl == null && src != null) {
      try {
        final dio = ref.read(dioProvider).value;
        final r = await dio!.post('consent/translate', data: {'blocks': src, 'lang': l},
            options: Options(sendTimeout: const Duration(seconds: 120), receiveTimeout: const Duration(seconds: 240)));
        tpl = [for (final b in r.data['blocks'] as List) Map<String, dynamic>.from(b as Map)];
        await p.setString(_tplKey(l), jsonEncode(tpl));
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Could not translate the form. Try again, or scan a photo in this language.')));
        }
      }
    }
    var t = p.getStringList(_textKey(l));
    final ci = widget.caseInfo;
    final hasCase = _hasCase;
    // With this visit's symptoms/diagnosis, AI writes the consent points for this case (kept per case, so
    // reopening is free). shortcut: old case drafts pile up in prefs.
    List<String>? ct;
    String? ctTitle, ctTitleEn;
    if (tpl == null) { // "My form" prints the photo only: no AI text
      final ck = _caseKey(l);
      var raw = p.getStringList(ck); // [title, English title, ...points]
      if (raw == null && hasCase) {
        try {
          final dio = ref.read(dioProvider).value;
          final r = await dio!.post('consent/draft', data: {
            'specialization': widget.specialization ?? 'General Physician', 'lang': l, 'case': ci});
          raw = ['${r.data['title'] ?? ''}', '${r.data['title_en'] ?? ''}', ...(r.data['points'] as List).map((e) => '$e')];
          await p.setStringList(ck, raw);
        } catch (e) { // AI off, offline or out of credits: the saved/default text is used
          final msg = e is DioException && e.response?.data is Map ? e.response?.data['error'] : null;
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg ?? 'Could not draft the consent for this case. Showing the standard text.')));
          }
        }
      }
      if (raw != null && raw.length > 2) { ctTitle = raw[0]; ctTitleEn = raw[1]; ct = raw.sublist(2); }
    }
    // First open for this doctor + language: draft it for their specialty once, then keep it.
    // If the doctor later clears the text the flag stays set, so the built-in text is used.
    final autoKey = '${_textKey(l)}_drafted';
    if (t == null && tpl == null && src == null && ct == null && widget.specialization != null && p.getBool(autoKey) != true) {
      try {
        final dio = ref.read(dioProvider).value;
        final r = await dio!.post('consent/draft', data: {'specialization': widget.specialization, 'lang': l});
        t = (r.data['points'] as List).map((e) => '$e').toList();
        await p.setStringList(_textKey(l), t);
        await p.setBool(autoKey, true);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('AI draft for your specialty is ready. Tap the pencil to review or edit it.')));
        }
      } catch (_) {} // AI off or offline: the built-in specialty text is used, and we retry next time
    }
    if (mounted) setState(() { _lang = l; _custom = ct ?? t; _caseTitle = ctTitle; _caseTitleEn = ctTitleEn; _tpl = tpl; _loaded = true; });
    if (mounted) _keepForm(); // generated: the visit card can now offer the signed upload
  }

  // Clinic name, address and the doctor's mobile for the header. The address and mobile are only stored at
  // login, so older sessions fetch the doctor's clinics once and keep the match.
  // "radha clinic" prints as "Radha Clinic"; letters after the first stay as typed.
  String _capWords(String s) => s.replaceAllMapped(RegExp(r'(^|\s)([a-z])'), (m) => '${m[1]}${m[2]!.toUpperCase()}');

  Future<(String, String)> _clinic() async {
    var name = await TokenStorage.getValue('clinic_name') ?? '';
    var addr = await TokenStorage.getValue('clinic_address') ?? '';
    var phone = await TokenStorage.getValue('clinic_phone') ?? await TokenStorage.getValue('mobile') ?? '';
    if (addr.isEmpty || phone.isEmpty) {
      try {
        final vm = ref.read(doctorLoginViewModelProvider.notifier);
        await vm.getDoctorClinics(widget.doctorId);
        final list = ref.read(doctorLoginViewModelProvider).clinicsList?.value ?? const [];
        final hit = list.where((c) => c.clinicId == widget.clinicId || (name.isNotEmpty && c.clinicName == name)).firstOrNull
            ?? (list.length == 1 ? list.first : null);
        if (hit != null) {
          name = hit.clinicName ?? name;
          addr = hit.clinicAddress ?? addr;
          phone = phone.isNotEmpty ? phone : (hit.mobile ?? hit.clinicContact ?? '');
          await TokenStorage.saveValue('clinic_name', name);
          await TokenStorage.saveValue('clinic_address', addr);
          await TokenStorage.saveValue('clinic_phone', phone);
        }
      } catch (_) {} // header prints without them
    }
    return (_capWords(name), [_capWords(addr), if (phone.isNotEmpty) 'Mob: $phone'].where((s) => s.isNotEmpty).join('\n'));
  }

  bool get _hasCase => ['Symptoms', 'Diagnosis', 'Treatment', 'Tooth no', 'Working length'].any((k) => (widget.caseInfo[k] ?? '').trim().isNotEmpty);
  // Each visit has its own consent text, so the next visit or patient never sees an earlier one.
  String _caseKey(String l) => 'consent_case4_${widget.doctorId}_${widget.visitId}_${l}_${jsonEncode(widget.caseInfo).hashCode}';

  // Non-empty clinical details of this visit as (label, value), in the form's language.
  List<(String, String)> get _caseLines => [
        for (final k in ['Symptoms', 'Diagnosis', 'Medical history', 'Findings', 'Tests', 'Treatment', 'Tooth no', 'Working length'])
          if ((widget.caseInfo[k] ?? '').trim().isNotEmpty)
            (_bi[k]!, k == 'Tests'
                // tests are printed one by one
                ? widget.caseInfo[k]!.split(RegExp(r'[,;\n]')).map((s) => s.trim()).where((s) => s.isNotEmpty)
                    .toList().asMap().entries.map((e) => '\n   ${e.key + 1}) ${e.value}').join()
                : widget.caseInfo[k]!.trim()),
      ];

  // Scanned form: the photo's blocks and nothing else. Older saves put a whole paragraph into the title slot;
  // a title is short, so a long one is drawn as a paragraph.
  List<Map<String, dynamic>> _photoOnly(List<Map<String, dynamic>> blocks) => [
        for (final b in blocks)
          b['type'] == 'heading' && '${b['text']}'.length > 80 ? {...b, 'type': 'text', 'bold': false, 'align': 'left'} : b,
      ];

  // Adds only what the photo does not have: clinic header, patient details, signature lines. No AI text.
  Future<List<Map<String, dynamic>>> _completed(List<Map<String, dynamic>> blocks) async {
    final (clinic, addr) = await _clinic();
    final L = _bi;
    final body = _photoOnly(blocks);
    final clinicWords = RegExp(r'clinic|hospital|क्लिनिक|क्लीनिक|हॉस्पिटल|रुग्णालय|दवाखाना', caseSensitive: false);
    final hasHeader = body.any((b) =>
        b['type'] == 'heading' &&
        (clinicWords.hasMatch('${b['text']}') || (clinic.isNotEmpty && '${b['text']}'.toLowerCase().contains(clinic.toLowerCase()))));
    final filled = {for (final b in body) if (b['type'] == 'field') b['fill']};
    Map<String, dynamic> head(String s, {bool big = false}) =>
        {'type': big ? 'heading' : 'text', 'text': s, 'align': 'center', 'big': big};
    Map<String, dynamic> field(String key, String fill, int row) => {'type': 'field', 'label': L[key], 'fill': fill, 'row': row};
    final details = [
      if (!filled.contains('age')) field('age', 'age', 90),
      if (!filled.contains('sex')) field('gender', 'sex', 90),
      if (!filled.contains('date')) field('date', 'date', 90),
    ];
    final patient = [if (!filled.contains('patient_name')) field('name', 'patient_name', 0), ...details];
    // Signatures: keep the photo's, add whichever of doctor / patient / relative it lacks, all on one line at the end.
    String who(String t) => RegExp(r'relative|guardian|witness|नातेवाईक|नातेवाइक|पालक|साक्षीदार', caseSensitive: false).hasMatch(t)
        ? 'wsign'
        : RegExp(r'doctor|dr\.|डॉक्टर|डाॅक्टर|वैद्य', caseSensitive: false).hasMatch(t) ? 'dsign' : 'psign';
    final own = [for (final b in body) if (b['type'] == 'signature') b];
    final have = {for (final b in own) who('${b['label']} ${b['text']}')};
    final sigs = [
      ...own,
      for (final k in ['dsign', 'psign', 'wsign']) if (!have.contains(k)) <String, dynamic>{'type': 'signature', 'label': L[k]},
    ];
    body.removeWhere((b) => b['type'] == 'signature');
    // patient details go by the photo's name line, else under its headings
    final at = body.indexWhere((b) => b['type'] != 'heading');
    final nameAt = body.indexWhere((b) => b['type'] == 'field' && b['fill'] == 'patient_name');
    final top = nameAt >= 0 ? nameAt : at < 0 ? body.length : at;
    return [
      if (!hasHeader && clinic.isNotEmpty) head(clinic, big: true),
      if (!hasHeader && addr.isNotEmpty) head(addr),
      ...body.take(top),
      ...patient,
      ...body.skip(top),
      for (final b in sigs) {...b, 'row': 91},
    ];
  }

  List<String> get _points => _custom ?? [..._defaults[_lang]!, ...?_extra[widget.specialization]?[_lang]];

  // MARATHI
  // Future<void> _setLang(String l) async {
    // (await SharedPreferences.getInstance()).setString(_langKey, l);
    // await _load(l);
  // }

  // A paragraph that already starts with a number or letter marker ("1)", "१)", "A)") keeps it; others get "n) ".
  String _numbered(String s, int n) => RegExp(r'^\s*([0-9०-९]+|[A-Za-z])\s*[\)\.\]]').hasMatch(s) ? s : '$n) $s';

  // Only paragraphs are editable; headings (the form's title) stay as scanned.
  bool _isText(Map<String, dynamic> b) => b['type'] == 'text' && '${b['text']}'.isNotEmpty;

  String _tplText(List<Map<String, dynamic>> t) => t.where(_isText).map((b) => '${b['text']}').join('\n\n');

  // Puts edited paragraphs back into the scanned form's text slots, in order; extra ones go after the last slot.
  List<Map<String, dynamic>> _applyText(List<Map<String, dynamic>> t, List<String> paras) {
    final out = <Map<String, dynamic>>[];
    var i = 0, last = -1;
    for (final b in t) {
      if (!_isText(b)) { out.add(b); continue; }
      if (i < paras.length) { out.add({...b, 'text': paras[i]}); i++; last = out.length - 1; }
    }
    out.insertAll(last + 1, [
      for (; i < paras.length; i++)
        {'type': 'text', 'text': _numbered(paras[i], i + 1), 'label': '', 'options': <String>[], 'fill': 'none', 'bold': false, 'align': 'left', 'row': 0},
    ]);
    return out;
  }

  Future<void> _edit() async {
    var tTitle = _caseTitle, tEn = _caseTitleEn; // what the consent is for; kept with this patient's text
    var pending = _tpl; // the form being edited when it came from a photo (header, fields and signatures stay as scanned)
    var photoPicked = false, drafted = false;
    final ctrl = TextEditingController(text: pending == null ? _points.join('\n\n') : _tplText(pending));
    final promptCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) {
        var busy = false, reading = false;
        return StatefulBuilder(builder: (c, setD) => AlertDialog(
          title: const Text('Edit consent text'),
          content: SizedBox(
            width: 500,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(textCapitalization: TextCapitalization.sentences, controller: promptCtrl, maxLength: 500, decoration: const InputDecoration(
                  labelText: 'Your instruction for AI (optional)',
                  helperText: 'e.g. add a point about dental implants, keep it short')),
              Flexible(child: TextField(textCapitalization: TextCapitalization.sentences, controller: ctrl, maxLines: 12, decoration: const InputDecoration(
                  helperText: 'One point per paragraph (blank line between points). Empty = default text.'))),
            ]),
          ),
          actions: [
            // PHOTO SCAN button
            // TextButton(
              // onPressed: busy ? null : () async {
                // final xs = await ImagePicker().pickMultiImage(imageQuality: 85, maxWidth: 2400, limit: 6); // all pages of the form, in order
                // if (xs.isEmpty) return;
                // setD(() => busy = reading = true);
                // try {
                  // final dio = ref.read(dioProvider).value;
                  // final r = await dio!.post('consent/from-photo',
                      // data: FormData.fromMap({'files': [for (final x in xs) await MultipartFile.fromFile(x.path, filename: x.name)]}),
                      // options: Options(contentType: 'multipart/form-data',
                          // sendTimeout: const Duration(seconds: 120), receiveTimeout: const Duration(seconds: 240)));
                  // pending = [for (final b in r.data['blocks'] as List) Map<String, dynamic>.from(b as Map)];
                  // photoPicked = true; drafted = false;
                  // ctrl.text = _tplText(pending!); // shown here first so the doctor can fix any word before saving
                // } catch (e) {
                  // debugPrint('[consent from-photo] $e ${e is DioException ? e.response?.data : ''}');
                  // final msg = e is DioException && e.response?.data is Map ? e.response?.data['error'] : null;
                  // if (mounted) {
                    // ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg ?? 'Could not read the photo (${e is DioException ? (e.response?.statusCode ?? e.type.name) : 'error'}). Try again.')));
                  // }
                // }
                // if (c.mounted) setD(() => busy = reading = false);
              // },
              // child: Text(reading ? 'Reading photo… wait' : 'From photo'),
            // ),
            TextButton(
              onPressed: busy ? null : () async {
                setD(() => busy = true);
                try {
                  final dio = ref.read(dioProvider).value;
                  final r = await dio!.post('consent/draft', data: {
                    'specialization': widget.specialization ?? 'General Physician', 'lang': _lang, 'instructions': promptCtrl.text,
                    'case': widget.caseInfo});
                  ctrl.text = (r.data['points'] as List).join('\n\n');
                  pending = null; drafted = true; photoPicked = false; // Save now shows the AI form, not the scan
                  tTitle = '${r.data['title'] ?? ''}'; tEn = '${r.data['title_en'] ?? ''}';
                } catch (_) {
                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Could not draft the text. Try again.')));
                }
                if (c.mounted) setD(() => busy = false);
              },
              child: Text(busy && !reading ? 'Drafting…' : 'Draft with AI'),
            ),
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            TextButton(onPressed: busy ? null : () => Navigator.pop(c, true), child: const Text('Save')), // not before the photo is read
          ],
        ));
      },
    );
    if (ok != true) return;
    final p = await SharedPreferences.getInstance();
    if (pending != null) {
      if (!photoPicked && ctrl.text.trim().isEmpty) return; // never wipe the scanned text
      final t = _applyText(pending!, ctrl.text.split(RegExp(r'\n\s*\n')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList());
      // File it under the language it is really written in (Marathi text has Devanagari), whatever the toggle says.
      final lg = _langOf(jsonEncode(t));
      await p.setString(_tplKey(lg), jsonEncode(t));
      await p.remove(_tplKey(lg == 'mr' ? 'en' : 'mr')); // the other language is translated again from this one
      await p.setString(_langKey, lg);
      await _load(lg);
      return;
    }
    if (drafted) { for (final x in ['mr', 'en']) { await p.remove(_tplKey(x)); } } // AI form replaces the scan
    final pts = ctrl.text.split(RegExp(r'\n\s*\n')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final key = _caseKey(_lang); // an edit belongs to this visit only
    pts.isEmpty ? await p.remove(key) : await p.setStringList(key, [tTitle ?? '', tEn ?? '', ...pts]);
    await _load(_lang);
  }

  // The form shown is kept with the visit (again after a language or text change).
  Future<void> _keepForm() async {
    if (widget.appointmentId <= 0) return;
    try {
      final bytes = await _build();
      await ref.read(dioProvider).value!.post('consent/record/${widget.appointmentId}?kind=form',
          data: FormData.fromMap({'files': MultipartFile.fromBytes(bytes, filename: 'consent.pdf')}),
          options: Options(contentType: 'multipart/form-data'));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The form was not saved to this visit.')));
      }
    }
  }

  // Drawn with Flutter's text engine and placed in the PDF as an image: the pdf package does not
  // shape Devanagari (it misplaces the ि matra and conjuncts).
  // shortcut: PDF text is not selectable/searchable; fine for a print-and-sign form.
  Future<Uint8List> _build() async {
    if (_tpl != null) return _buildTemplate(await _completed(_tpl!));
    final (clinic, addr) = await _clinic();
    final L = _bi;
    final n = DateTime.now();
    final dateStr = '${n.day.toString().padLeft(2, '0')}-${n.month.toString().padLeft(2, '0')}-${n.year}';
    const w = 595.0, h = 842.0, m = 36.0, px = 3.0; // A4 in points, drawn 3x for a sharp print

    final pics = <ui.Picture>[]; // one per A4 page
    for (var scale = 1.2;; scale -= 0.05) {
      pics.clear();
      final paginate = scale <= 1.0; // body text never below 10.5pt; only longer forms add pages
      var rec = ui.PictureRecorder();
      var c = Canvas(rec)..scale(px);
      c.drawRect(const Rect.fromLTWH(0, 0, w, h), Paint()..color = Colors.white);
      var y = m;
      void room(double need) { // start a new page when the next item does not fit
        if (!paginate || y + need <= h - m) return;
        pics.add(rec.endRecording());
        rec = ui.PictureRecorder();
        c = Canvas(rec)..scale(px);
        c.drawRect(const Rect.fromLTWH(0, 0, w, h), Paint()..color = Colors.white);
        y = m;
      }
      void text(String t, double size, {bool bold = false, TextAlign align = TextAlign.left, double gap = 0}) {
        final tp = TextPainter(
          text: TextSpan(text: t, style: TextStyle(color: Colors.black, fontSize: size * scale,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal, height: 1.35)),
          textDirection: TextDirection.ltr, textAlign: align,
        )..layout(minWidth: w - 2 * m, maxWidth: w - 2 * m);
        room(tp.height);
        tp.paint(c, Offset(m, y));
        y += tp.height + gap;
      }
      final line = Paint()..color = Colors.black..strokeWidth = 0.6;
      // Layout follows a typical clinic's printed form: big clinic name, address, ruled title, stacked fields.
      if (clinic.isNotEmpty) text(clinic, 22, bold: true, align: TextAlign.center);
      if (addr.isNotEmpty) text(addr, 9, align: TextAlign.center, gap: 3);
      c.drawLine(Offset(m, y), Offset(w - m, y), Paint()..color = Colors.black..strokeWidth = 1.4);
      y += 8;
      final title = (_caseTitle ?? '').trim().isNotEmpty ? _caseTitle! : L['title']!;
      text(title, 14, bold: true, align: TextAlign.center);
      y += 3;
      c.drawLine(Offset(m, y), Offset(w - m, y), line);
      y += 9;
      // A labelled line per item; known values are written in, blanks are left for the clinic to fill by hand.
      void fields(List<(String, String)> items) {
        const gap = 14.0;
        final cw = (w - 2 * m - gap * (items.length - 1)) / items.length;
        var rowH = 0.0;
        room(30);
        for (var k = 0; k < items.length; k++) {
          final x = m + k * (cw + gap);
          final lab = TextPainter(text: TextSpan(text: '${items[k].$1} :-',
              style: TextStyle(color: Colors.black, fontSize: 10.5 * scale, fontWeight: FontWeight.bold)),
              textDirection: TextDirection.ltr)..layout();
          lab.paint(c, Offset(x, y));
          final lx = x + lab.width + 4;
          c.drawLine(Offset(lx, y + lab.height), Offset(x + cw, y + lab.height), line);
          if (items[k].$2.isNotEmpty) {
            TextPainter(text: TextSpan(text: items[k].$2, style: TextStyle(color: Colors.black, fontSize: 10.5 * scale)),
                textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')..layout(maxWidth: x + cw - lx)..paint(c, Offset(lx + 2, y));
          }
          if (lab.height > rowH) rowH = lab.height;
        }
        y += rowH + 8;
      }
      fields([(L['name']!, widget.patientName)]);
      // The date is up here so the doctor's stamp near the signatures never covers it.
      fields([(L['age']!, widget.patientAge ?? ''), (L['gender']!, widget.patientGender ?? ''), (L['date']!, dateStr)]);
      if ((_caseTitle ?? '').trim().isEmpty && (widget.caseInfo['Medical history'] ?? '').trim().isEmpty) fields([(L['Medical history']!, '')]);
      // The AI's case consent already states these, so printing them again only pushed the signatures to page 2.
      for (final (k, v) in (_caseTitle ?? '').trim().isEmpty ? _caseLines : const <(String, String)>[]) { // bold label, then the value
        final tp = TextPainter(
          text: TextSpan(style: TextStyle(color: Colors.black, fontSize: 10.5 * scale, height: 1.35), children: [
            TextSpan(text: '$k :- ', style: const TextStyle(fontWeight: FontWeight.bold)),
            TextSpan(text: v),
          ]),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: w - 2 * m);
        room(tp.height);
        tp.paint(c, Offset(m, y));
        y += tp.height + 6;
      }
      if ((_caseTitle ?? '').trim().isEmpty && (widget.caseInfo['Treatment'] ?? '').trim().isEmpty) fields([(L['proc']!, '')]);
      fields([(L['allergy']!, '')]);
      fields([(L['meds']!, '')]);
      y += 4;
      for (var i = 0; i < _points.length; i++) {
        text('${i + 1}) ${_points[i]}', 10.5, gap: 8);
      }
      // Signatures sit at the bottom of the page, with 60pt of blank space above the lines to sign and stamp.
      room(60 + 36);
      y = y + 60 > h - m - 40 ? y + 60 : h - m - 40;
      const sw = 160.0; // doctor (with stamp), patient, relative/person, left to right
      for (final (x, label) in [(m, L['dsign']!), ((w - sw) / 2, L['psign']!), (w - m - sw, L['wsign']!)]) {
        c.drawLine(Offset(x, y), Offset(x + sw, y), line);
        final tp = TextPainter(
          text: TextSpan(text: label, style: TextStyle(color: Colors.black, fontSize: 9 * scale)),
          textDirection: TextDirection.ltr, textAlign: TextAlign.center,
        )..layout(minWidth: sw, maxWidth: sw);
        tp.paint(c, Offset(x, y + 3));
      }
      y += 36;
      if (y <= h - m || paginate) { pics.add(rec.endRecording()); break; }
      rec.endRecording().dispose();
    }

    final doc = pw.Document();
    for (final pic in pics) {
      final img = await pic.toImage((w * px).round(), (h * px).round());
      final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill),
      ));
    }
    return doc.save();
  }

  // The doctor's own printed form, read from a photo by AI (backend /consent/from-photo): a list of blocks
  // (heading, text, field, checks, signature, divider, space). Blocks with the same positive `row` share a line.
  Future<Uint8List> _buildTemplate(List<Map<String, dynamic>> blocks) async {
    final n = DateTime.now();
    final fills = {
      'patient_name': widget.patientName,
      'age': widget.patientAge ?? '',
      'sex': widget.patientGender ?? '',
      'date': '${n.day.toString().padLeft(2, '0')}-${n.month.toString().padLeft(2, '0')}-${n.year}',
    };
    const w = 595.0, h = 842.0, m = 36.0, px = 3.0;

    final pics = <ui.Picture>[]; // one per A4 page; a long form flows onto more pages
    for (var scale = 1.2;; scale -= 0.05) {
      pics.clear();
      final paginate = scale <= 1.15; // a long scanned form keeps readable text and flows onto more pages
      var rec = ui.PictureRecorder();
      var c = Canvas(rec)..scale(px);
      c.drawRect(const Rect.fromLTWH(0, 0, w, h), Paint()..color = Colors.white);
      final ink = Paint()..color = Colors.black..strokeWidth = 0.6..style = PaintingStyle.stroke;

      TextPainter tp(String t, double size, {bool bold = false, TextAlign align = TextAlign.left, double? width}) =>
          TextPainter(
            text: TextSpan(text: t, style: TextStyle(color: Colors.black, fontSize: size * scale,
                fontWeight: bold ? FontWeight.bold : FontWeight.normal, height: 1.3)),
            textDirection: TextDirection.ltr, textAlign: align,
          )..layout(minWidth: width ?? 0, maxWidth: width ?? double.infinity);

      // Draws one block with its top-left at (x, y) inside `width`; returns its height.
      double draw(Map<String, dynamic> b, double x, double y, double width) {
        final type = b['type'] as String? ?? 'text';
        final text = (b['text'] as String?) ?? '';
        final label = (b['label'] as String?) ?? '';
        final bold = b['bold'] == true;
        final align = switch (b['align']) { 'center' => TextAlign.center, 'right' => TextAlign.right, _ => TextAlign.left };
        switch (type) {
          case 'heading':
            final t = tp(text, b['big'] == true ? 19 : 14, bold: true, align: align, width: width)..paint(c, Offset(x, y));
            return t.height;
          case 'field':
            final lab = tp(label.isEmpty ? '' : '$label :', 10, bold: bold)..paint(c, Offset(x, y));
            final lx = x + lab.width + 4;
            c.drawLine(Offset(lx, y + lab.height), Offset(x + width, y + lab.height), ink);
            final v = fills[b['fill']] ?? '';
            if (v.isNotEmpty) tp(v, 10, bold: true, width: x + width - lx).paint(c, Offset(lx + 2, y));
            return lab.height + 3;
          case 'checks':
            var cx = x, cy = y, rowH = 0.0;
            final lab = tp(label.isEmpty ? '' : '$label :', 10, bold: bold)..paint(c, Offset(cx, cy));
            cx += lab.width + 6;
            rowH = lab.height;
            for (final o in (b['options'] as List? ?? const [])) {
              final ot = tp('$o', 10);
              final need = 12 * scale + 3 + ot.width + 10;
              if (cx + need > x + width && cx > x) { cx = x; cy += rowH + 4; }
              c.drawRect(Rect.fromLTWH(cx, cy + 1, 9 * scale, 9 * scale), ink);
              ot.paint(c, Offset(cx + 12 * scale, cy));
              cx += need;
              rowH = ot.height;
            }
            return cy - y + rowH + 3;
          case 'signature':
            c.drawLine(Offset(x, y + 28), Offset(x + width, y + 28), ink);
            final t = tp(label.isEmpty ? text : label, 9, align: TextAlign.center, width: width)..paint(c, Offset(x, y + 30));
            return 30 + t.height;
          case 'divider':
            c.drawLine(Offset(x, y + 3), Offset(x + width, y + 3), ink);
            return 6;
          case 'space':
            return 10;
          default:
            if (label.isNotEmpty) { // "Label :- value": bold label, normal value
              final p = TextPainter(
                text: TextSpan(style: TextStyle(color: Colors.black, fontSize: 10 * scale, height: 1.3), children: [
                  TextSpan(text: label, style: const TextStyle(fontWeight: FontWeight.bold)),
                  TextSpan(text: text),
                ]),
                textDirection: TextDirection.ltr,
              )..layout(maxWidth: width);
              p.paint(c, Offset(x, y));
              return p.height;
            }
            return (tp(text, 10, bold: bold, align: align, width: width)..paint(c, Offset(x, y))).height;
        }
      }

      var y = m;
      var i = 0;
      while (i < blocks.length) {
        final row = (blocks[i]['row'] as num?)?.toInt() ?? 0;
        var j = i + 1;
        if (row > 0) {
          while (j < blocks.length && ((blocks[j]['row'] as num?)?.toInt() ?? 0) == row) { j++; }
        }
        if (blocks[i]['type'] == 'signature' && y < h - m - 60) y = h - m - 60; // signatures at the bottom of the last page
        final cols = j - i, gap = 12.0, cw = (w - 2 * m - gap * (cols - 1)) / cols;
        // Measure the row on a scratch canvas first, so it can move to the next page if it does not fit.
        final real = c;
        final scratch = ui.PictureRecorder();
        c = Canvas(scratch);
        var rowH = 0.0;
        for (var k = 0; k < cols; k++) {
          final hgt = draw(blocks[i + k], m + k * (cw + gap), y, cw);
          if (hgt > rowH) rowH = hgt;
        }
        scratch.endRecording().dispose();
        c = real;
        if (paginate && y > m && y + rowH > h - m) {
          pics.add(rec.endRecording());
          rec = ui.PictureRecorder();
          c = Canvas(rec)..scale(px);
          c.drawRect(const Rect.fromLTWH(0, 0, w, h), Paint()..color = Colors.white);
          y = m;
        }
        for (var k = 0; k < cols; k++) {
          draw(blocks[i + k], m + k * (cw + gap), y, cw);
        }
        y += rowH + 4;
        i = j;
      }
      if (y <= h - m || paginate) { pics.add(rec.endRecording()); break; }
      rec.endRecording().dispose();
    }

    final doc = pw.Document();
    for (final pic in pics) {
      final img = await pic.toImage((w * px).round(), (h * px).round());
      final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill),
      ));
    }
    return doc.save();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Consent Form'),
          actions: [
            // MARATHI button
            // TextButton(onPressed: () => _setLang(_lang == 'mr' ? 'en' : 'mr'), child: Text(_lang == 'mr' ? 'English' : 'मराठी')),
            IconButton(icon: const Icon(Icons.edit_outlined), tooltip: 'Edit text', onPressed: _loaded ? _edit : null),
          ],
        ),
        body: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : PdfPreview(
                key: ValueKey('$_lang${_custom?.join()}${jsonEncode(_tpl).hashCode}'),
                build: (_) => _build(),
                pdfFileName: 'Consent_${widget.patientName.replaceAll(' ', '_')}.pdf',
                canChangePageFormat: false,
                canChangeOrientation: false,
                canDebug: false,
              ),
      );
}
