import 'package:dartz/dartz.dart';
import '../../../../core/entities/ledger_entry_entity.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/network/network_info.dart';
import '../../domain/repositories/ledger_repository.dart';
import '../datasource/ledger_remote_data_source.dart';
import '../models/ledger_entry_model.dart';

class LedgerRepositoryImpl implements LedgerRepository {
  final LedgerRemoteDataSource remoteDataSource;
  final NetworkInfo networkInfo;

  LedgerRepositoryImpl({
    required this.remoteDataSource,
    required this.networkInfo,
  });

  @override
  Stream<List<LedgerEntryEntity>> getEntries(
    String dentistId,
    String patientId,
  ) {
    return remoteDataSource.getEntries(dentistId, patientId);
  }

  @override
  Future<Either<Failure, void>> addEntries(
    List<LedgerEntryEntity> entries,
    String dentistId,
    String patientId,
  ) async {
    if (!await networkInfo.isConnected) {
      return const Left(ServerFailure('Sin conexión a internet'));
    }
    try {
      final models = entries.map(LedgerEntryModel.fromEntity).toList();
      await remoteDataSource.addEntries(models, dentistId, patientId);
      return const Right(null);
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> deleteEntry(
    String entryId,
    String dentistId,
    String patientId,
  ) async {
    if (!await networkInfo.isConnected) {
      return const Left(ServerFailure('Sin conexión a internet'));
    }
    try {
      await remoteDataSource.deleteEntry(entryId, dentistId, patientId);
      return const Right(null);
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, int>> getBalance(
    String dentistId,
    String patientId,
  ) async {
    if (!await networkInfo.isConnected) {
      return const Left(ServerFailure('Sin conexión a internet'));
    }
    try {
      return Right(
        await remoteDataSource.getBalanceCents(dentistId, patientId),
      );
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }
}
