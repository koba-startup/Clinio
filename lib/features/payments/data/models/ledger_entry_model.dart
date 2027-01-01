import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../../core/entities/ledger_entry_entity.dart';

class LedgerEntryModel extends LedgerEntryEntity {
  const LedgerEntryModel({
    required super.id,
    required super.type,
    required super.amountCents,
    required super.concept,
    required super.date,
    super.balanceBeforeCents,
  });

  factory LedgerEntryModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return LedgerEntryModel(
      id: doc.id,
      type: data['type'] == 'payment'
          ? LedgerEntryType.payment
          : LedgerEntryType.charge,
      amountCents: (data['amountCents'] as num?)?.toInt() ?? 0,
      concept: data['concept'] ?? '',
      date: (data['date'] as Timestamp?)?.toDate() ?? DateTime.now(),
      balanceBeforeCents: (data['balanceBeforeCents'] as num?)?.toInt(),
    );
  }

  factory LedgerEntryModel.fromEntity(LedgerEntryEntity e) => LedgerEntryModel(
    id: e.id,
    type: e.type,
    amountCents: e.amountCents,
    concept: e.concept,
    date: e.date,
    balanceBeforeCents: e.balanceBeforeCents,
  );

  Map<String, dynamic> toFirestore() => {
    'type': type == LedgerEntryType.payment ? 'payment' : 'charge',
    'amountCents': amountCents,
    'concept': concept,
    'date': Timestamp.fromDate(date),
    'balanceBeforeCents': balanceBeforeCents,
    'createdAt': FieldValue.serverTimestamp(),
  };
}
