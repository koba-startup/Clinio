import 'package:dartz/dartz.dart';
import '../../../../core/entities/ledger_entry_entity.dart';
import '../../../../core/error/failure.dart';
import '../repositories/ledger_repository.dart';

class LedgerParams {
  final String dentistId;
  final String patientId;

  const LedgerParams({required this.dentistId, required this.patientId});
}

class GetLedgerUseCase {
  final LedgerRepository repository;

  GetLedgerUseCase(this.repository);

  Stream<List<LedgerEntryEntity>> call(LedgerParams p) =>
      repository.getEntries(p.dentistId, p.patientId);
}

class AddLedgerEntriesParams {
  final List<LedgerEntryEntity> entries;
  final String dentistId;
  final String patientId;

  const AddLedgerEntriesParams({
    required this.entries,
    required this.dentistId,
    required this.patientId,
  });
}

class AddLedgerEntriesUseCase {
  final LedgerRepository repository;

  AddLedgerEntriesUseCase(this.repository);

  Future<Either<Failure, void>> call(AddLedgerEntriesParams p) =>
      repository.addEntries(p.entries, p.dentistId, p.patientId);
}

class DeleteLedgerEntryParams {
  final String entryId;
  final String dentistId;
  final String patientId;

  const DeleteLedgerEntryParams({
    required this.entryId,
    required this.dentistId,
    required this.patientId,
  });
}

class DeleteLedgerEntryUseCase {
  final LedgerRepository repository;

  DeleteLedgerEntryUseCase(this.repository);

  Future<Either<Failure, void>> call(DeleteLedgerEntryParams p) =>
      repository.deleteEntry(p.entryId, p.dentistId, p.patientId);
}

class GetLedgerBalanceUseCase {
  final LedgerRepository repository;

  GetLedgerBalanceUseCase(this.repository);

  Future<Either<Failure, int>> call(LedgerParams p) =>
      repository.getBalance(p.dentistId, p.patientId);
}
