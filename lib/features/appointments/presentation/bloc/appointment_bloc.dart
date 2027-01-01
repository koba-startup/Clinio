import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/entities/appointment_entity.dart';
import '../../domain/use_cases/add_appointment_usecase.dart';
import '../../domain/use_cases/delete_appointments_usecase.dart';
import '../../domain/use_cases/get_appointments_usecase.dart';
import '../../domain/use_cases/update_appointments_usecase.dart';
import '../../../../core/entities/ledger_entry_entity.dart';
import '../../../payments/domain/use_cases/ledger_use_cases.dart';

part 'appointment_event.dart';

part 'appointment_state.dart';

class AppointmentBloc extends Bloc<AppointmentEvent, AppointmentState> {
  final GetAppointmentsUseCase getAppointmentsUseCase;
  final AddAppointmentUseCase addAppointmentUseCase;
  final UpdateAppointmentUseCase updateAppointmentUseCase;
  final DeleteAppointmentUseCase deleteAppointmentUseCase;
  final AddLedgerEntriesUseCase addLedgerEntriesUseCase;
  List<AppointmentEntity> _lastAppointments = const [];

  StreamSubscription? _appointmentsSubscription;

  AppointmentBloc({
    required this.getAppointmentsUseCase,
    required this.addAppointmentUseCase,
    required this.updateAppointmentUseCase,
    required this.deleteAppointmentUseCase,
    required this.addLedgerEntriesUseCase,
  }) : super(AppointmentInitial()) {
    // 1. Escuchar citas en tiempo real
    on<GetAppointmentsStarted>((event, emit) {
      emit(AppointmentLoading());
      _appointmentsSubscription?.cancel();
      _appointmentsSubscription = getAppointmentsUseCase(event.dentistId)
          .listen(
            (appointments) => add(AppointmentsUpdated(appointments)),
            onError: (error) => add(
              AppointmentsStreamError(
                'Error al cargar las citas. Verifica tu conexión.',
              ),
            ),
          );
    });

    on<AppointmentsUpdated>((event, emit) {
      _lastAppointments = event.appointments;
      emit(AppointmentLoaded(event.appointments));
    });

    // 2. Operaciones de escritura (CRUD)
    on<AddAppointmentRequested>((event, emit) async {
      // Validar colisión antes de guardar

      // AddAppointmentRequested
      final collision = _findCollision(event.appointment, _lastAppointments);

      // UpdateAppointmentRequested: no validar si la cita queda cancelada,
      // para poder cancelar una cita aunque se empalme con otra
      if (event.appointment.status != AppointmentStatus.cancelled) {
        final others = _lastAppointments
            .where((a) => a.id != event.appointment.id)
            .toList();
        final collision = _findCollision(event.appointment, others);
        if (collision != null) {
          emit(
            AppointmentError(
              'Horario ocupado: ya tienes una cita con ${collision.patientName} '
              'a las ${_formatTime(collision.dateTime)}',
            ),
          );
          return;
        }
      }

      final result = await addAppointmentUseCase(
        AddAppointmentParams(
          appointment: event.appointment,
          dentistId: event.dentistId,
        ),
      );
      result.fold(
        (failure) => emit(AppointmentError(failure.message)),
        (_) => emit(AppointmentOperationSuccess()),
      );
    });

    on<UpdateAppointmentRequested>((event, emit) async {
      // AddAppointmentRequested
      final collision = _findCollision(event.appointment, _lastAppointments);

      // UpdateAppointmentRequested: no validar si la cita queda cancelada,
      // para poder cancelar una cita aunque se empalme con otra
      if (event.appointment.status != AppointmentStatus.cancelled) {
        final others = _lastAppointments
            .where((a) => a.id != event.appointment.id)
            .toList();
        final collision = _findCollision(event.appointment, others);
        if (collision != null) {
          emit(
            AppointmentError(
              'Horario ocupado: ya tienes una cita con ${collision.patientName} '
              'a las ${_formatTime(collision.dateTime)}',
            ),
          );
          return;
        }
      }

      final result = await updateAppointmentUseCase(
        UpdateAppointmentParams(
          appointment: event.appointment,
          dentistId: event.dentistId,
        ),
      );
      result.fold(
        (failure) => emit(AppointmentError(failure.message)),
        (_) => emit(AppointmentOperationSuccess()),
      );
    });

    on<DeleteAppointmentRequested>((event, emit) async {
      final result = await deleteAppointmentUseCase(
        DeleteAppointmentParams(
          appointmentId: event.appointmentId,
          dentistId: event.dentistId,
        ),
      );
      result.fold(
        (failure) => emit(AppointmentError(failure.message)),
        (_) => emit(AppointmentOperationSuccess()),
      );
    });

    on<CompleteAppointmentRequested>((event, emit) async {
      // 1. Completar la cita (sin revisar colisiones: ocupa el mismo horario)
      final update = await updateAppointmentUseCase(
        UpdateAppointmentParams(
          appointment: event.appointment,
          dentistId: event.dentistId,
        ),
      );
      if (update.isLeft()) {
        emit(AppointmentError(update.fold((f) => f.message, (_) => '')));
        return;
      }

      // 2. Sin cobro: listo
      final payment = event.payment;
      if (payment == null) {
        emit(AppointmentOperationSuccess());
        return;
      }

      // 3. Registrar el pago en la cuenta del paciente
      final entries = buildPaymentEntries(
        currentBalanceCents: payment.currentBalanceCents,
        amountCents: payment.amountCents,
        concept: payment.concept,
        alsoCharge: payment.alsoCharge,
      );
      final result = await addLedgerEntriesUseCase(
        AddLedgerEntriesParams(
          entries: entries,
          dentistId: event.dentistId,
          patientId: event.appointment.patientId,
        ),
      );
      result.fold(
        (_) => emit(
          AppointmentError(
            'La cita se completó, pero no se pudo registrar el pago. '
            'Regístralo desde la cuenta del paciente.',
          ),
        ),
        (_) => emit(AppointmentOperationSuccess()),
      );
    });

    on<AppointmentsStreamError>(
      (event, emit) => emit(AppointmentError(event.message)),
    );
  }

  @override
  Future<void> close() {
    _appointmentsSubscription?.cancel();
    return super.close();
  }

  AppointmentEntity? _findCollision(
    AppointmentEntity newAppt,
    List<AppointmentEntity> existing,
  ) {
    final newStart = newAppt.dateTime;
    final newEnd = newAppt.dateTime.add(
      Duration(minutes: newAppt.durationMinutes),
    );

    for (final appt in existing) {
      // Las citas canceladas no bloquean el horario
      if (appt.status == AppointmentStatus.cancelled) continue;

      final existingStart = appt.dateTime;
      final existingEnd = appt.dateTime.add(
        Duration(minutes: appt.durationMinutes),
      );

      // Hay colisión si los rangos se solapan
      final overlaps =
          newStart.isBefore(existingEnd) && newEnd.isAfter(existingStart);
      if (overlaps) return appt;
    }
    return null;
  }

  String _formatTime(DateTime dt) {
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}
