import 'package:equatable/equatable.dart';

enum LedgerEntryType { charge, payment }

class LedgerEntryEntity extends Equatable {
  final String id;
  final LedgerEntryType type;
  final int amountCents;
  final String concept;
  final DateTime date;

  /// Solo en pagos: saldo que tenía el paciente justo antes de este pago.
  final int? balanceBeforeCents;

  const LedgerEntryEntity({
    required this.id,
    required this.type,
    required this.amountCents,
    required this.concept,
    required this.date,
    this.balanceBeforeCents,
  });

  @override
  List<Object?> get props => [
    id,
    type,
    amountCents,
    concept,
    date,
    balanceBeforeCents,
  ];
}

/// Saldo = cargos - pagos, en centavos. Negativo = saldo a favor.
int ledgerBalance(List<LedgerEntryEntity> entries) => entries.fold<int>(
  0,
  (sum, e) => e.type == LedgerEntryType.charge
      ? sum + e.amountCents
      : sum - e.amountCents,
);

/// Arma las entradas de un pago. Con [alsoCharge] crea también el cargo
/// (cobro nuevo) y el saldo anterior del pago ya lo incluye.
List<LedgerEntryEntity> buildPaymentEntries({
  required int currentBalanceCents,
  required int amountCents,
  required String concept,
  required bool alsoCharge,
}) {
  final now = DateTime.now();
  return [
    if (alsoCharge)
      LedgerEntryEntity(
        id: '',
        type: LedgerEntryType.charge,
        amountCents: amountCents,
        concept: concept,
        // 1 ms antes, para que en la lista el pago quede arriba del cargo
        date: now.subtract(const Duration(milliseconds: 1)),
      ),
    LedgerEntryEntity(
      id: '',
      type: LedgerEntryType.payment,
      amountCents: amountCents,
      concept: concept,
      date: now,
      balanceBeforeCents: alsoCharge
          ? currentBalanceCents + amountCents
          : currentBalanceCents,
    ),
  ];
}
