import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../../core/entities/ledger_entry_entity.dart';
import '../models/ledger_entry_model.dart';

abstract class LedgerRemoteDataSource {
  Stream<List<LedgerEntryModel>> getEntries(String dentistId, String patientId);

  Future<void> addEntries(
    List<LedgerEntryModel> entries,
    String dentistId,
    String patientId,
  );

  Future<void> deleteEntry(String entryId, String dentistId, String patientId);

  Future<int> getBalanceCents(String dentistId, String patientId);
}

class LedgerRemoteDataSourceImpl implements LedgerRemoteDataSource {
  final FirebaseFirestore firestore;

  LedgerRemoteDataSourceImpl(this.firestore);

  CollectionReference _col(String dentistId, String patientId) => firestore
      .collection('users')
      .doc(dentistId)
      .collection('patients')
      .doc(patientId)
      .collection('ledger');

  @override
  Stream<List<LedgerEntryModel>> getEntries(
    String dentistId,
    String patientId,
  ) {
    return _col(dentistId, patientId)
        .orderBy('date', descending: true)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => LedgerEntryModel.fromFirestore(doc))
              .toList(),
        );
  }

  // Batch: si se registran cargo + pago juntos, se guardan los dos o ninguno
  @override
  Future<void> addEntries(
    List<LedgerEntryModel> entries,
    String dentistId,
    String patientId,
  ) async {
    final col = _col(dentistId, patientId);
    final batch = firestore.batch();
    for (final e in entries) {
      batch.set(col.doc(), e.toFirestore());
    }
    await batch.commit();
  }

  @override
  Future<void> deleteEntry(
    String entryId,
    String dentistId,
    String patientId,
  ) async {
    await _col(dentistId, patientId).doc(entryId).delete();
  }

  @override
  Future<int> getBalanceCents(String dentistId, String patientId) async {
    final snap = await _col(dentistId, patientId).get();
    return ledgerBalance(
      snap.docs.map((d) => LedgerEntryModel.fromFirestore(d)).toList(),
    );
  }
}
