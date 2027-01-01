import 'package:cloud_firestore/cloud_firestore.dart';
import '../../injection_container.dart';

class ClinicProfile {
  final String doctorName;
  final String clinicName;
  final String phone;

  const ClinicProfile({
    this.doctorName = '',
    this.clinicName = '',
    this.phone = '',
  });

  bool get isEmpty => doctorName.isEmpty && clinicName.isEmpty;

  static DocumentReference<Map<String, dynamic>> _ref(String dentistId) =>
      sl<FirebaseFirestore>().collection('users').doc(dentistId);

  static Future<ClinicProfile> load(String dentistId) async {
    final snap = await _ref(dentistId).get();
    final data = snap.data() ?? const <String, dynamic>{};
    return ClinicProfile(
      doctorName: (data['name'] as String?) ?? '',
      clinicName: (data['clinicName'] as String?) ?? '',
      phone: (data['phone'] as String?) ?? '',
    );
  }

  static Future<void> save(String dentistId, ClinicProfile p) =>
      _ref(dentistId).set({
        'name': p.doctorName,
        'clinicName': p.clinicName,
        'phone': p.phone,
      }, SetOptions(merge: true));
}
