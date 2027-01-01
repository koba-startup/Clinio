import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/entities/appointment_entity.dart';
import '../../../../core/entities/patient_entity.dart';
import '../../../../core/utils/money.dart';
import '../../../patients/presentation/bloc/patient_bloc.dart';

class AddAppointmentModal extends StatefulWidget {
  final String dentistId;
  final Function(AppointmentEntity) onSave;
  final PatientEntity? preselectedPatient;
  final DateTime? initialDateTime;
  final List<AppointmentEntity> existingAppointments;

  const AddAppointmentModal({
    super.key,
    required this.dentistId,
    required this.onSave,
    this.preselectedPatient,
    this.initialDateTime,
    this.existingAppointments = const [],
  });

  @override
  State<AddAppointmentModal> createState() => _AddAppointmentModalState();
}

class _AddAppointmentModalState extends State<AddAppointmentModal> {
  final _amount = TextEditingController();
  PatientEntity? _selectedPatient;
  late DateTime _selectedDate;
  late TimeOfDay _selectedTime;
  int _durationMinutes = 60;
  String? _selectedTreatment;

  static const List<int> _durations = [30, 45, 60, 90, 120];
  final List<String> _treatments = [
    'Limpieza dental',
    'Revisión general',
    'Extracción',
    'Endodoncia',
    'Ortodoncia',
    'Blanqueamiento',
    'Empaste',
    'Radiografía',
    'Otro',
  ];

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final initial = widget.initialDateTime ?? DateTime.now();
    _selectedDate = DateTime(initial.year, initial.month, initial.day);
    _selectedTime = TimeOfDay(hour: initial.hour, minute: initial.minute);
    _selectedPatient = widget.preselectedPatient;
  }

  DateTime get _start => DateTime(
    _selectedDate.year,
    _selectedDate.month,
    _selectedDate.day,
    _selectedTime.hour,
    _selectedTime.minute,
  );

  String _two(int n) => n.toString().padLeft(2, '0');

  String _durationLabel(int m) {
    if (m < 60) return '$m min';
    final h = m ~/ 60;
    final r = m % 60;
    return r == 0 ? '$h h' : '$h h $r min';
  }

  AppointmentEntity? get _collision {
    final start = _start;
    final end = start.add(Duration(minutes: _durationMinutes));
    for (final a in widget.existingAppointments) {
      if (a.status == AppointmentStatus.cancelled) continue;
      final aEnd = a.dateTime.add(Duration(minutes: a.durationMinutes));
      if (start.isBefore(aEnd) && end.isAfter(a.dateTime)) return a;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final end = _start.add(Duration(minutes: _durationMinutes));
    final collision = _collision;
    final canSave =
        _selectedPatient != null &&
        _selectedTreatment != null &&
        collision == null;

    return SingleChildScrollView(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
        left: 20,
        right: 20,
        top: 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Agendar Nueva Cita',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),

          // Paciente
          BlocBuilder<PatientBloc, PatientState>(
            builder: (context, state) {
              if (state is PatientLoaded) {
                return DropdownButtonFormField<PatientEntity>(
                  decoration: const InputDecoration(
                    labelText: 'Seleccionar Paciente',
                  ),
                  initialValue: state.patients
                      .where((p) => p.id == _selectedPatient?.id)
                      .firstOrNull,
                  items: state.patients
                      .map(
                        (p) => DropdownMenuItem(value: p, child: Text(p.name)),
                      )
                      .toList(),
                  onChanged: (val) => setState(() => _selectedPatient = val),
                );
              }
              return const Text('Cargando pacientes...');
            },
          ),
          const SizedBox(height: 15),

          // Fecha y hora
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today),
                  label: Text(
                    '${_selectedDate.day}/${_selectedDate.month}/${_selectedDate.year}',
                  ),
                  onPressed: () async {
                    final date = await showDatePicker(
                      context: context,
                      initialDate: _selectedDate,
                      firstDate: DateTime(today.year, today.month, today.day),
                      lastDate: today.add(const Duration(days: 365)),
                    );
                    if (date != null) setState(() => _selectedDate = date);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.access_time),
                  label: Text(_selectedTime.format(context)),
                  onPressed: () async {
                    final time = await showTimePicker(
                      context: context,
                      initialTime: _selectedTime,
                    );
                    if (time != null) setState(() => _selectedTime = time);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Duración
          const Text(
            'Duración',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: _durations
                .map(
                  (m) => ChoiceChip(
                    label: Text(_durationLabel(m)),
                    selected: _durationMinutes == m,
                    onSelected: (_) => setState(() => _durationMinutes = m),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 6),
          Text(
            'Termina a las ${_two(end.hour)}:${_two(end.minute)}',
            style: TextStyle(fontSize: 12, color: Colors.grey[600]),
          ),
          if (collision != null) ...[
            const SizedBox(height: 6),
            Text(
              'Choca con ${collision.patientName} '
              '(${_two(collision.dateTime.hour)}:${_two(collision.dateTime.minute)})',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.red,
              ),
            ),
          ],
          const SizedBox(height: 14),

          // Tratamiento
          DropdownButtonFormField<String>(
            decoration: const InputDecoration(labelText: 'Tratamiento'),
            items: _treatments
                .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                .toList(),
            onChanged: (val) => setState(() => _selectedTreatment = val),
          ),

          const SizedBox(height: 14),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
            decoration: const InputDecoration(
              labelText: 'Monto a cobrar (opcional)',
              prefixText: '\$ ',
              helperText: 'Solo de recordatorio. El pago se registra al completar la cita.',
            ),
          ),

          const SizedBox(height: 25),

          ElevatedButton(
            style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(15)),
            onPressed: !canSave
                ? null
                : () {
                    widget.onSave(
                      AppointmentEntity(
                        id: '',
                        patientId: _selectedPatient!.id,
                        patientName: _selectedPatient!.name,
                        dateTime: _start,
                        durationMinutes: _durationMinutes,
                        treatment: _selectedTreatment!,
                        expectedAmountCents: parseMoneyToCents(_amount.text),
                      ),
                    );
                    Navigator.pop(context);
                  },
            child: const Text('Confirmar Cita'),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
