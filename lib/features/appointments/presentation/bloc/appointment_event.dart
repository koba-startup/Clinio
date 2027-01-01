part of 'appointment_bloc.dart';

sealed class AppointmentEvent extends Equatable {
  @override
  List<Object?> get props => [];
}

class GetAppointmentsStarted extends AppointmentEvent {
  final String dentistId;

  GetAppointmentsStarted(this.dentistId);
}

class AppointmentsUpdated extends AppointmentEvent {
  final List<AppointmentEntity> appointments;

  AppointmentsUpdated(this.appointments);
}

class AddAppointmentRequested extends AppointmentEvent {
  final AppointmentEntity appointment;
  final String dentistId;

  AddAppointmentRequested(this.appointment, this.dentistId);
}

class UpdateAppointmentRequested extends AppointmentEvent {
  final AppointmentEntity appointment;
  final String dentistId;

  UpdateAppointmentRequested(this.appointment, this.dentistId);
}

class DeleteAppointmentRequested extends AppointmentEvent {
  final String appointmentId;
  final String dentistId;

  DeleteAppointmentRequested(this.appointmentId, this.dentistId);
}

class AppointmentsStreamError extends AppointmentEvent {
  final String message;

  AppointmentsStreamError(this.message);

  @override
  List<Object?> get props => [message];
}

class PaymentDraft {
  final int amountCents;
  final bool alsoCharge;
  final int currentBalanceCents;
  final String concept;

  const PaymentDraft({
    required this.amountCents,
    required this.alsoCharge,
    required this.currentBalanceCents,
    required this.concept,
  });
}

class CompleteAppointmentRequested extends AppointmentEvent {
  final AppointmentEntity appointment; // ya con estado "completada" y notas
  final String dentistId;
  final PaymentDraft? payment;

  CompleteAppointmentRequested(
    this.appointment,
    this.dentistId, {
    this.payment,
  });
}
