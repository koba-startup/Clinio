import 'package:dartz/dartz.dart';
import '../../../../core/entities/ledger_entry_entity.dart';
import '../../../../core/error/failure.dart';

abstract class LedgerRepository {
  Stream<List<LedgerEntryEntity>> getEntries(
    String dentistId,
    String patientId,
  );

  Future<Either<Failure, void>> addEntries(
    List<LedgerEntryEntity> entries,
    String dentistId,
    String patientId,
  );

  Future<Either<Failure, void>> deleteEntry(
    String entryId,
    String dentistId,
    String patientId,
  );

  Future<Either<Failure, int>> getBalance(String dentistId, String patientId);
}
