import 'dart:async';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import '../../../../core/entities/ledger_entry_entity.dart';
import '../../domain/use_cases/ledger_use_cases.dart';

// ── Eventos ──────────────────────────────────────────────────────────────────
sealed class LedgerEvent extends Equatable {
  @override
  List<Object?> get props => [];
}

class GetLedgerStarted extends LedgerEvent {
  final String dentistId;
  final String patientId;

  GetLedgerStarted({required this.dentistId, required this.patientId});
}

class LedgerUpdated extends LedgerEvent {
  final List<LedgerEntryEntity> entries;

  LedgerUpdated(this.entries);
}

class LedgerStreamError extends LedgerEvent {
  final String message;

  LedgerStreamError(this.message);
}

class AddChargeRequested extends LedgerEvent {
  final String concept;
  final int amountCents;

  AddChargeRequested({required this.concept, required this.amountCents});
}

class AddPaymentRequested extends LedgerEvent {
  final String concept;
  final int amountCents;
  final bool alsoCharge; // true = cobro nuevo: crea cargo + pago
  AddPaymentRequested({
    required this.concept,
    required this.amountCents,
    required this.alsoCharge,
  });
}

class DeleteEntryRequested extends LedgerEvent {
  final String entryId;

  DeleteEntryRequested(this.entryId);
}

// ── Estados ──────────────────────────────────────────────────────────────────
sealed class LedgerState extends Equatable {
  @override
  List<Object?> get props => [];
}

class LedgerInitial extends LedgerState {}

class LedgerLoading extends LedgerState {}

class LedgerLoaded extends LedgerState {
  final List<LedgerEntryEntity> entries;

  LedgerLoaded(this.entries);

  @override
  List<Object?> get props => [entries];
}

class LedgerError extends LedgerState {
  final String message;

  LedgerError(this.message);

  @override
  List<Object?> get props => [message];
}

class LedgerOperationSuccess extends LedgerState {
  final String message;
  final bool isPayment;

  LedgerOperationSuccess(this.message, {this.isPayment = false});

  @override
  List<Object?> get props => [message, isPayment];
}

// ── BLoC ─────────────────────────────────────────────────────────────────────
class LedgerBloc extends Bloc<LedgerEvent, LedgerState> {
  final GetLedgerUseCase getLedgerUseCase;
  final AddLedgerEntriesUseCase addLedgerEntriesUseCase;
  final DeleteLedgerEntryUseCase deleteLedgerEntryUseCase;

  StreamSubscription? _sub;
  String _dentistId = '';
  String _patientId = '';
  List<LedgerEntryEntity> _lastEntries = const [];

  LedgerBloc({
    required this.getLedgerUseCase,
    required this.addLedgerEntriesUseCase,
    required this.deleteLedgerEntryUseCase,
  }) : super(LedgerInitial()) {
    on<GetLedgerStarted>((event, emit) {
      emit(LedgerLoading());
      _dentistId = event.dentistId;
      _patientId = event.patientId;
      _sub?.cancel();
      _sub =
          getLedgerUseCase(
            LedgerParams(
              dentistId: event.dentistId,
              patientId: event.patientId,
            ),
          ).listen(
            (entries) => add(LedgerUpdated(entries)),
            onError: (_) =>
                add(LedgerStreamError('No se pudo cargar la cuenta')),
          );
    });

    on<LedgerUpdated>((event, emit) {
      _lastEntries = event.entries;
      emit(LedgerLoaded(event.entries));
    });

    on<LedgerStreamError>((event, emit) => emit(LedgerError(event.message)));

    on<AddChargeRequested>((event, emit) async {
      final entry = LedgerEntryEntity(
        id: '',
        type: LedgerEntryType.charge,
        amountCents: event.amountCents,
        concept: event.concept,
        date: DateTime.now(),
      );
      final result = await addLedgerEntriesUseCase(
        AddLedgerEntriesParams(
          entries: [entry],
          dentistId: _dentistId,
          patientId: _patientId,
        ),
      );
      result.fold(
        (f) => emit(LedgerError(f.message)),
        (_) => emit(LedgerOperationSuccess('Cargo registrado')),
      );
    });

    on<AddPaymentRequested>((event, emit) async {
      final now = DateTime.now();
      final saldo = ledgerBalance(_lastEntries);
      final entries = <LedgerEntryEntity>[];
      var before = saldo;

      if (event.alsoCharge) {
        entries.add(
          LedgerEntryEntity(
            id: '',
            type: LedgerEntryType.charge,
            amountCents: event.amountCents,
            concept: event.concept,
            // 1 ms antes, para que en la lista el pago quede arriba del cargo
            date: now.subtract(const Duration(milliseconds: 1)),
          ),
        );
        before = saldo + event.amountCents;
      }

      entries.add(
        LedgerEntryEntity(
          id: '',
          type: LedgerEntryType.payment,
          amountCents: event.amountCents,
          concept: event.concept,
          date: now,
          balanceBeforeCents: before,
        ),
      );

      final result = await addLedgerEntriesUseCase(
        AddLedgerEntriesParams(
          entries: entries,
          dentistId: _dentistId,
          patientId: _patientId,
        ),
      );
      result.fold(
        (f) => emit(LedgerError(f.message)),
        (_) => emit(
          LedgerOperationSuccess(
            event.alsoCharge ? 'Cobro registrado' : 'Pago registrado',
            isPayment: true,
          ),
        ),
      );
    });

    on<DeleteEntryRequested>((event, emit) async {
      final result = await deleteLedgerEntryUseCase(
        DeleteLedgerEntryParams(
          entryId: event.entryId,
          dentistId: _dentistId,
          patientId: _patientId,
        ),
      );
      result.fold(
        (f) => emit(LedgerError(f.message)),
        (_) => emit(LedgerOperationSuccess('Movimiento eliminado')),
      );
    });
  }

  @override
  Future<void> close() {
    _sub?.cancel();
    return super.close();
  }
}
