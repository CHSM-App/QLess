// "Consent form" row on a visit: open it to print/share, then upload the signed paper (backend /consent/record).
import 'dart:typed_data';


import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qless/core/network/dio_provider.dart' show dioProvider;
import 'package:qless/presentation/doctor/screens/consent_form_screen.dart';

// Settings switch for doctors who never use consent forms. Hiding the card deletes nothing.
// shortcut: kept on this device only; move to the doctor's profile if it must follow them across phones.
const _showKey = 'show_consent_form';

class ConsentFormCard extends ConsumerStatefulWidget {
  final int appointmentId;
  final ConsentFormScreen Function() openForm;
  const ConsentFormCard({super.key, required this.appointmentId, required this.openForm});

  @override
  ConsumerState<ConsentFormCard> createState() => _ConsentFormCardState();
}

class _ConsentFormCardState extends ConsumerState<ConsentFormCard> {
  bool? _form, _signed; // null = not known yet (or offline)
  bool _busy = false, _hidden = false;
  String get _url => 'consent/record/${widget.appointmentId}';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _hidden = !(p.getBool(_showKey) ?? true));
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await ref.read(dioProvider).value!.get(_url);
      if (mounted) setState(() { _form = r.data['form'] == true; _signed = r.data['signed'] == true; });
    } catch (_) {}
  }

  void _fail(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _open() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => widget.openForm()));
    await _load();
  }

  Future<void> _uploadPhoto(ImageSource source) async {
    final x = await ImagePicker().pickImage(source: source, imageQuality: 80, maxWidth: 2400);
    if (x != null) await _upload(x.path, x.name);
  }

  Future<void> _uploadPdf() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
    final file = r?.files.single;
    if (file?.path != null) await _upload(file!.path!, file.name);
  }

  Future<void> _upload(String path, String name) async {
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(dioProvider).value!.post('$_url?kind=signed',
          data: FormData.fromMap({'files': await MultipartFile.fromFile(path, filename: name)}),
          options: Options(contentType: 'multipart/form-data'));
      await _load();
    } catch (e) {
      final res = e is DioException ? e.response : null;
      debugPrint('[consent upload] $e ${res?.data}');
      _fail(res?.data is Map && res?.data['error'] != null
          ? '${res?.data['error']}'
          : 'Could not upload the signed form (${res?.statusCode ?? 'no connection'}). Try again.');
    }
    if (mounted) setState(() => _busy = false);
  }

  // The uploaded signed copy on its own screen: print and share from the preview, remove from the top bar.
  Future<void> _openSigned() async {
    try {
      final r = await ref.read(dioProvider).value!.get<List<int>>('$_url/signed', options: Options(responseType: ResponseType.bytes));
      var pdf = Uint8List.fromList(r.data!);
      if (String.fromCharCodes(pdf.take(4)) != '%PDF') { // a photo: put it on one A4 page
        final photo = pw.MemoryImage(pdf);
        final doc = pw.Document()
          ..addPage(pw.Page(pageFormat: PdfPageFormat.a4, margin: const pw.EdgeInsets.all(18),
              build: (_) => pw.Center(child: pw.Image(photo))));
        pdf = await doc.save();
      }
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (screen) => Scaffold(
            appBar: AppBar(title: const Text('Signed consent form'), actions: [
              IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                onPressed: () async {
                  if (await _remove() && screen.mounted) Navigator.pop(screen);
                },
              ),
            ]),
            body: PdfPreview(
              build: (_) => pdf,
              pdfFileName: 'Signed_consent_${widget.appointmentId}.pdf',
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
            ),
          )));
    } catch (_) {
      _fail('Could not open the signed consent form.');
    }
  }

  Future<bool> _remove() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Remove signed consent form?'),
        content: const Text('The uploaded copy is deleted from this visit and cannot be brought back.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (yes != true || !mounted) return false;
    try {
      await ref.read(dioProvider).value!.delete('$_url/signed');
      await _load();
      return true;
    } catch (_) {
      _fail('Could not remove it. Try again.');
      return false;
    }
  }

  static const _teal = Color(0xFF26C6B0), _ink = Color(0xFF2D3748), _grey = Color(0xFF718096);

  // Centred dialog with one tappable card per choice.
  void _dialog(String title, List<(IconData, String, String, VoidCallback)> items) {
    showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink))),
                IconButton(tooltip: 'Close', icon: const Icon(Icons.close, color: _grey), onPressed: () => Navigator.pop(c)),
              ]),
              for (final (icon, label, hint, run) in items)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Material(
                    color: const Color(0xFFF2FCFA),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0xFFD9F5F1))),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      leading: CircleAvatar(backgroundColor: const Color(0xFFD9F5F1), child: Icon(icon, color: _teal)),
                      title: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _ink)),
                      subtitle: Text(hint, style: const TextStyle(fontSize: 12, color: _grey)),
                      trailing: const Icon(Icons.chevron_right, color: _grey),
                      onTap: () { Navigator.pop(c); run(); },
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  void _menu() => _dialog('Consent form', [
        (Icons.print_outlined, 'Open consent form', 'Print or share for signature', _open),
        (Icons.upload_file_outlined, 'Upload signed consent form', 'Photo or PDF of the signed paper',
            () => _dialog('Upload signed consent form', [
                  (Icons.photo_camera_outlined, 'Take photo', 'Use the camera', () => _uploadPhoto(ImageSource.camera)),
                  (Icons.photo_outlined, 'Choose from gallery', 'Pick a saved photo', () => _uploadPhoto(ImageSource.gallery)),
                  (Icons.picture_as_pdf_outlined, 'Choose PDF file', 'A scanned PDF of the signed paper', _uploadPdf),
                ])),
      ]);

  @override
  Widget build(BuildContext context) => _hidden ? const SizedBox.shrink() : Material(
        color: const Color(0xFFD9F5F1),
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          leading: Icon(_signed == true ? Icons.check_circle_outline : Icons.assignment_outlined, color: const Color(0xFF26C6B0)),
          title: const Text('Consent form (optional)', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF2D3748))),
          subtitle: Text(_busy
              ? 'Uploading…'
              : _signed == true
                  ? 'Signed — tap to view, print or share'
                  : _form == true ? 'Step 2: print, get it signed, then upload' : 'Step 1: tap to generate the form'),
          trailing: const Icon(Icons.chevron_right),
          onTap: _busy ? null : _signed == true ? _openSigned : _form == true ? _menu : _open, // upload appears once the form exists
        ),
      );
}

class ConsentFormSetting extends StatefulWidget {
  const ConsentFormSetting({super.key});

  @override
  State<ConsentFormSetting> createState() => _ConsentFormSettingState();
}

class _ConsentFormSettingState extends State<ConsentFormSetting> {
  bool _show = true;
  // String _lang = 'en'; // MARATHI

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() { _show = p.getBool(_showKey) ?? true; /* MARATHI: _lang = p.getString(consentDefaultLangKey) ?? 'en'; */ });
    });
  }

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFEDF2F7))),
        child: Column(children: [SwitchListTile(
          dense: true,
          activeThumbColor: const Color(0xFF26C6B0),
          title: const Text('Show consent form', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF2D3748))),
          subtitle: const Text('On prescription and visit screens'),
          value: _show,
          onChanged: (v) async {
            setState(() => _show = v);
            (await SharedPreferences.getInstance()).setBool(_showKey, v);
          },
        ),
        // MARATHI off for now: language setting hidden.
        // if (_show)
          // ListTile(
            // dense: true,
            // title: const Text('Form language', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF2D3748))),
            // subtitle: const Text('Can be changed for a patient on the form'),
            // trailing: DropdownButton<String>(
              // value: _lang,
              // underline: const SizedBox.shrink(),
              // items: const [
                // DropdownMenuItem(value: 'en', child: Text('English')),
                // DropdownMenuItem(value: 'mr', child: Text('मराठी')),
              // ],
              // onChanged: (v) async {
                // setState(() => _lang = v!);
                // (await SharedPreferences.getInstance()).setString(consentDefaultLangKey, v!);
              // },
            // ),
          // ),
        ]),
      );
}
