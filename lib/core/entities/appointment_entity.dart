import 'package:equatable/equatable.dart';

enum AppointmentStatus { pending, confirmed, completed, cancelled }

class AppointmentEntity extends Equatable {
  final String id;
  final String patientId;
  final String patientName;
  final DateTime dateTime;
  final int durationMinutes;
  final String treatment;
  final String? notes;
  final int? expectedAmountCents; // monto a cobrar (solo recordatorio)
  final AppointmentStatus status;

  const AppointmentEntity({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.dateTime,
    required this.treatment,
    this.durationMinutes = 60,
    this.notes,
    this.expectedAmountCents,
    this.status = AppointmentStatus.pending,
  });

  @override
  List<Object?> get props => [
    id, patientId, patientName, dateTime,
    durationMinutes, treatment, notes, expectedAmountCents, status,
  ];
}