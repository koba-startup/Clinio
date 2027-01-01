import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/entities/appointment_entity.dart';
import '../../../../core/entities/patient_entity.dart';
import '../../../../core/services/clinic_profile.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/clinic_profile_dialog.dart';
import '../../../../injection_container.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../patients/presentation/bloc/patient_bloc.dart';
import '../../../payments/domain/use_cases/ledger_use_cases.dart';
import '../bloc/appointment_bloc.dart';
import '../widgets/add_appointment_modal.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

class AppointmentsPage extends StatefulWidget {
  const AppointmentsPage({super.key});

  @override
  State<AppointmentsPage> createState() => _AppointmentsPageState();
}

enum _AgendaView { day, week, month }

// ─── HORARIO DEL CONSULTORIO (ajustar al real) ───────────────────────────────
const int _kStartHour = 8;
const int _kEndHour = 20;
const Set<int> _kWorkingWeekdays = {
  1,
  2,
  3,
  4,
  5,
  6,
}; // 1 = lunes … 7 = domingo

// ─── HELPERS DE FECHA ────────────────────────────────────────────────────────
DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime _addDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);

DateTime _weekStart(DateTime d) => _addDays(d, -(d.weekday - 1));

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

DateTime _roundUp15(DateTime t) {
  final add = (15 - t.minute % 15) % 15;
  return DateTime(t.year, t.month, t.day, t.hour, t.minute + add);
}

class _AppointmentsPageState extends State<AppointmentsPage> {
  List<AppointmentEntity> _currentAppointments = [];
  _AgendaView _currentView = _AgendaView.day;
  DateTime _selectedDate = _dateOnly(DateTime.now());

  Future<void> _completeWithNotes(
    BuildContext _,
    AppointmentBloc bloc,
    AppointmentEntity appo,
    String dentistId,
  ) async {
    // Una lectura puntual de la cuenta: define si el cobro es abono o cobro nuevo
    final balanceResult = await sl<GetLedgerBalanceUseCase>()(
      LedgerParams(dentistId: dentistId, patientId: appo.patientId),
    );
    if (!mounted) return;

    final saldo = balanceResult.fold<int?>((_) => null, (s) => s);
    if (saldo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo consultar la cuenta del paciente. Revisa tu conexión.',
          ),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final result = await showDialog<_NotesResult>(
      context: context,
      builder: (_) => _NotesDialog(
        appointment: appo,
        title: 'Completar cita',
        confirmLabel: 'Completar',
        saldoCents: saldo,
      ),
    );
    if (result == null) return; // "Volver": no cambia nada

    final updated = AppointmentEntity(
      id: appo.id,
      patientId: appo.patientId,
      patientName: appo.patientName,
      dateTime: appo.dateTime,
      treatment: appo.treatment,
      durationMinutes: appo.durationMinutes,
      notes: result.notes.isEmpty ? null : result.notes,
      expectedAmountCents: appo.expectedAmountCents,
      status: AppointmentStatus.completed,
    );

    PaymentDraft? draft;
    if (result.paidCents != null) {
      final date = '${appo.dateTime.day}/${appo.dateTime.month}';
      final base = appo.treatment.isEmpty ? 'Consulta' : appo.treatment;
      draft = PaymentDraft(
        amountCents: result.paidCents!,
        alsoCharge: result.alsoCharge,
        currentBalanceCents: saldo,
        concept: result.alsoCharge ? '$base ($date)' : 'Abono - $base ($date)',
      );
    }

    bloc.add(CompleteAppointmentRequested(updated, dentistId, payment: draft));
  }

  Future<void> _editNotes(
    BuildContext _,
    AppointmentBloc bloc,
    AppointmentEntity appo,
    String dentistId,
  ) async {
    final result = await showDialog<_NotesResult>(
      context: context,
      builder: (_) => _NotesDialog(
        appointment: appo,
        title: 'Notas de la consulta',
        confirmLabel: 'Guardar',
      ),
    );
    if (result == null) return;
    _updateStatus(bloc, appo, dentistId, appo.status, notes: result.notes);
  }

  Color _loadColor(int? free) {
    if (free == null) return Colors.grey;
    if (free == 0) return Colors.red.shade700;
    if (free < 60) return Colors.deepOrange.shade700;
    if (free < 180) return Colors.amber.shade800;
    return Colors.green.shade700;
  }

  Widget _legendItem(Color c, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: c.withOpacity(0.25),
          border: Border.all(color: c),
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 4),
      Text(text, style: const TextStyle(fontSize: 11)),
    ],
  );

  Widget _buildMonthView(BuildContext context, String dentistId) {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final first = DateTime(_selectedDate.year, _selectedDate.month, 1);
    final daysInMonth = DateTime(first.year, first.month + 1, 0).day;
    final gridStart = _weekStart(first);
    final weeks = ((first.weekday - 1 + daysInMonth) / 7).ceil();
    const dayNames = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

    Widget cell(DateTime day) {
      final inMonth = day.month == first.month;
      final isToday = _sameDay(day, now);
      final free = _freeMinutes(day);
      final color = _loadColor(free);
      final count = _currentAppointments
          .where(
            (a) =>
                a.status != AppointmentStatus.cancelled &&
                _sameDay(a.dateTime, day),
          )
          .length;

      String? label;
      if (inMonth) {
        if (free == null) {
          label = _kWorkingWeekdays.contains(day.weekday) ? null : 'Cerrado';
        } else if (free == 0) {
          label = 'Lleno';
        } else {
          label = '${_formatMinutes(free)} libres';
        }
      }

      final tinted = inMonth && free != null;

      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() {
            _selectedDate = day;
            _currentView = _AgendaView.day;
          }),
          child: Container(
            margin: const EdgeInsets.all(2),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: tinted
                  ? color.withOpacity(0.14)
                  : (inMonth
                        ? Colors.grey.withOpacity(0.06)
                        : Colors.transparent),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isToday
                    ? scheme.primary
                    : (tinted
                          ? color.withOpacity(0.35)
                          : Colors.grey.withOpacity(0.15)),
                width: isToday ? 2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${day.day}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isToday ? FontWeight.bold : FontWeight.w600,
                    color: inMonth ? null : Colors.grey[400],
                  ),
                ),
                const Spacer(),
                if (label != null)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ),
                if (inMonth && count > 0)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '$count cita${count > 1 ? 's' : ''}',
                      style: TextStyle(fontSize: 10, color: Colors.grey[600]),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Row(
            children: dayNames
                .map(
                  (n) => Expanded(
                    child: Center(
                      child: Text(
                        n,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey[600],
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: LayoutBuilder(
              builder: (context, c) {
                var rowH = c.maxHeight / weeks;
                if (rowH < 84) rowH = 84;
                if (rowH > 130) rowH = 130;
                return SingleChildScrollView(
                  child: Column(
                    children: List.generate(weeks, (w) {
                      return SizedBox(
                        height: rowH,
                        child: Row(
                          children: List.generate(
                            7,
                            (d) => cell(_addDays(gridStart, w * 7 + d)),
                          ),
                        ),
                      );
                    }),
                  ),
                );
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 80, 12),
          child: Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              _legendItem(_loadColor(240), '3h o más libres'),
              _legendItem(_loadColor(120), 'Menos de 3h'),
              _legendItem(_loadColor(30), 'Menos de 1h'),
              _legendItem(_loadColor(0), 'Lleno'),
              _legendItem(_loadColor(null), 'Cerrado / pasado'),
            ],
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    super.dispose();
  }

  List<(DateTime, DateTime)> _busyRanges(DateTime day) {
    final ranges = <(DateTime, DateTime)>[];
    for (final a in _currentAppointments) {
      if (a.status == AppointmentStatus.cancelled ||
          !_sameDay(a.dateTime, day)) {
        continue;
      }
      ranges.add((
        a.dateTime,
        a.dateTime.add(Duration(minutes: a.durationMinutes)),
      ));
    }
    ranges.sort((x, y) => x.$1.compareTo(y.$1));
    return ranges;
  }

  /// Minutos libres del día. null = cerrado, día pasado o ya terminó el horario.
  int? _freeMinutes(DateTime day) {
    final now = DateTime.now();
    if (day.isBefore(_dateOnly(now)) ||
        !_kWorkingWeekdays.contains(day.weekday)) {
      return null;
    }
    final dayStart = DateTime(day.year, day.month, day.day, _kStartHour);
    final dayEnd = DateTime(day.year, day.month, day.day, _kEndHour);
    if (_sameDay(day, now) && !now.isBefore(dayEnd)) return null;

    var cursor = dayStart;
    if (_sameDay(day, now) && now.isAfter(cursor)) cursor = now;

    var free = 0;
    for (final (start, end) in _busyRanges(day)) {
      if (start.isAfter(cursor)) {
        final gapEnd = start.isAfter(dayEnd) ? dayEnd : start;
        free += gapEnd.difference(cursor).inMinutes;
      }
      if (end.isAfter(cursor)) cursor = end;
      if (!cursor.isBefore(dayEnd)) return free;
    }
    if (cursor.isBefore(dayEnd)) free += dayEnd.difference(cursor).inMinutes;
    return free;
  }

  String _formatMinutes(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '$m min';
    return m == 0 ? '${h}h' : '${h}h ${m}min';
  }

  String _formatWeekRange(DateTime start, DateTime end) {
    const m = [
      '',
      'ene',
      'feb',
      'mar',
      'abr',
      'may',
      'jun',
      'jul',
      'ago',
      'sep',
      'oct',
      'nov',
      'dic',
    ];
    return start.month == end.month
        ? '${start.day} – ${end.day} ${m[end.month]} ${end.year}'
        : '${start.day} ${m[start.month]} – ${end.day} ${m[end.month]} ${end.year}';
  }

  String _formatMonth(DateTime d) {
    const months = [
      '',
      'Enero',
      'Febrero',
      'Marzo',
      'Abril',
      'Mayo',
      'Junio',
      'Julio',
      'Agosto',
      'Septiembre',
      'Octubre',
      'Noviembre',
      'Diciembre',
    ];
    return '${months[d.month]} ${d.year}';
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2, 12, 31),
    );
    if (picked != null) setState(() => _selectedDate = _dateOnly(picked));
  }

  void _bookSlot(BuildContext context, String dentistId, DateTime slot) {
    if (slot.isBefore(DateTime.now())) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Ese horario ya pasó')));
      return;
    }
    _showAddAppointment(context, dentistId, initialDateTime: slot);
  }

  Widget _buildDateNavigator(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isWeek = _currentView == _AgendaView.week;
    final step = isWeek ? 7 : 1;
    final today = _dateOnly(DateTime.now());
    final weekStart = _weekStart(_selectedDate);
    final label = isWeek
        ? _formatWeekRange(weekStart, _addDays(weekStart, 6))
        : _formatDate(_selectedDate);
    final isCurrent = isWeek
        ? _sameDay(weekStart, _weekStart(today))
        : _sameDay(_selectedDate, today);

    return Container(
      color: scheme.primaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            tooltip: isWeek ? 'Semana anterior' : 'Día anterior',
            onPressed: () =>
                setState(() => _selectedDate = _addDays(_selectedDate, -step)),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            tooltip: isWeek ? 'Semana siguiente' : 'Día siguiente',
            onPressed: () =>
                setState(() => _selectedDate = _addDays(_selectedDate, step)),
          ),
          Expanded(
            child: InkWell(
              onTap: _pickDate,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 4,
                ),
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: isCurrent
                ? null
                : () => setState(() => _selectedDate = today),
            child: const Text('Hoy'),
          ),
          IconButton(
            icon: const Icon(Icons.edit_calendar),
            tooltip: 'Elegir fecha',
            onPressed: _pickDate,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.read<AuthBloc>().state;
    if (authState is! Authenticated) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final dentistId = authState.userId;

    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (context) =>
              sl<AppointmentBloc>()..add(GetAppointmentsStarted(dentistId)),
        ),
        BlocProvider(
          create: (context) =>
              sl<PatientBloc>()..add(GetPatientsStarted(dentistId)),
        ),
      ],
      child: Scaffold(
        appBar: AppBar(
          title: Text(switch (_currentView) {
            _AgendaView.day => 'Mi día',
            _AgendaView.week => 'Mi semana',
            _AgendaView.month => 'Mi mes',
          }),
          actions: [
            // Toggle entre vista diaria y calendario
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SegmentedButton<_AgendaView>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: VisualDensity.compact,
                ),
                segments: const [
                  ButtonSegment(
                    value: _AgendaView.day,
                    icon: Icon(Icons.view_day, size: 18),
                    tooltip: 'Hoy',
                  ),
                  ButtonSegment(
                    value: _AgendaView.week,
                    icon: Icon(Icons.view_week, size: 18),
                    tooltip: 'Semana',
                  ),
                  ButtonSegment(
                    value: _AgendaView.month,
                    icon: Icon(Icons.calendar_month, size: 18),
                    tooltip: 'Mes',
                  ),
                ],
                selected: {_currentView},
                onSelectionChanged: (selection) =>
                    setState(() => _currentView = selection.first),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.logout, color: Colors.redAccent),
              onPressed: () =>
                  context.read<AuthBloc>().add(AuthLogoutRequested()),
            ),
          ],
        ),
        drawer: _buildDrawer(context, dentistId),
        body: BlocConsumer<AppointmentBloc, AppointmentState>(
          listener: (context, state) {
            if (state is AppointmentOperationSuccess) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('¡Cita guardada con éxito!'),
                  backgroundColor: Colors.green,
                ),
              );
            }
            if (state is AppointmentError) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(state.message),
                  backgroundColor: Colors.red,
                ),
              );
            }
          },
          builder: (context, state) {
            if (state is AppointmentLoaded) {
              _currentAppointments = state.appointments;
            }

            if (state is AppointmentLoading && _currentAppointments.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }

            return Column(
              children: [
                _buildDateNavigator(context), // ya no depende de la vista
                Expanded(
                  child: switch (_currentView) {
                    _AgendaView.day => _buildDayView(context, dentistId),
                    _AgendaView.week => _buildWeekView(context, dentistId),
                    _AgendaView.month => _buildMonthView(context, dentistId),
                  },
                ),
              ],
            );
          },
        ),
        floatingActionButton: Builder(
          builder: (context) => FloatingActionButton(
            onPressed: () => _showAddAppointment(
              context,
              dentistId,
              initialDateTime: _sameDay(_selectedDate, DateTime.now())
                  ? null
                  : DateTime(
                      _selectedDate.year,
                      _selectedDate.month,
                      _selectedDate.day,
                      _kStartHour,
                    ),
            ),
            child: const Icon(Icons.add),
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String label) => Text(
    label,
    style: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: Colors.grey,
    ),
  );

  Widget _actionButton({
    required IconData icon,
    required String label,
    required Color color,
    required bool filled,
    required VoidCallback onTap,
  }) {
    return filled
        ? ElevatedButton.icon(
            icon: Icon(icon, size: 16),
            label: Text(label, style: const TextStyle(fontSize: 13)),
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 10),
            ),
            onPressed: onTap,
          )
        : OutlinedButton.icon(
            icon: Icon(icon, size: 16),
            label: Text(label, style: const TextStyle(fontSize: 13)),
            style: OutlinedButton.styleFrom(
              foregroundColor: color,
              side: BorderSide(color: color),
              padding: const EdgeInsets.symmetric(vertical: 10),
            ),
            onPressed: onTap,
          );
  }

  void _confirmDelete(
    BuildContext context,
    AppointmentBloc bloc,
    AppointmentEntity appo,
    String dentistId,
  ) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Eliminar cita'),
        content: Text(
          '¿Eliminar la cita de ${appo.patientName}? Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              bloc.add(DeleteAppointmentRequested(appo.id, dentistId));
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekView(BuildContext context, String dentistId) {
    final now = DateTime.now();
    final startOfWeek = _weekStart(_selectedDate);
    const dayNames = ['', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
    const totalHours = _kEndHour - _kStartHour;
    const hourHeight = 64.0;
    const timeColWidth = 44.0;
    const gridHeight = totalHours * hourHeight;
    final scheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        // ── Header: día + espacio libre ──────────────────────────────
        Container(
          color: scheme.primaryContainer,
          child: Row(
            children: [
              const SizedBox(width: timeColWidth),
              ...List.generate(7, (i) {
                final day = _addDays(startOfWeek, i);
                final isToday = _sameDay(day, now);
                final free = _freeMinutes(day);

                String label;
                Color labelColor;
                if (free == null) {
                  label = _kWorkingWeekdays.contains(day.weekday)
                      ? '—'
                      : 'Cerrado';
                  labelColor = Colors.grey;
                } else if (free == 0) {
                  label = 'Lleno';
                  labelColor = Colors.red;
                } else {
                  label = '${_formatMinutes(free)} libres';
                  labelColor = Colors.green.shade700;
                }

                return Expanded(
                  child: InkWell(
                    onTap: () => setState(() {
                      _selectedDate = day;
                      _currentView = _AgendaView.day;
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: isToday
                          ? BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: scheme.primary,
                                  width: 2,
                                ),
                              ),
                            )
                          : null,
                      child: Column(
                        children: [
                          Text(
                            dayNames[day.weekday],
                            style: TextStyle(
                              fontSize: 11,
                              color: isToday
                                  ? scheme.primary
                                  : scheme.onPrimaryContainer,
                            ),
                          ),
                          Text(
                            '${day.day}',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: isToday
                                  ? scheme.primary
                                  : scheme.onPrimaryContainer,
                            ),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: labelColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
        const Divider(height: 1),

        // ── Grilla ───────────────────────────────────────────────────
        Expanded(
          child: SingleChildScrollView(
            child: SizedBox(
              height: gridHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Columna de horas
                  SizedBox(
                    width: timeColWidth,
                    child: Column(
                      children: List.generate(totalHours, (i) {
                        return SizedBox(
                          height: hourHeight,
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '${(_kStartHour + i).toString().padLeft(2, '0')}:00',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: Colors.grey[500],
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),

                  // Columnas de cada día
                  ...List.generate(7, (dayIndex) {
                    final day = _addDays(startOfWeek, dayIndex);
                    final isToday = _sameDay(day, now);
                    final isPastDay = day.isBefore(_dateOnly(now));
                    final isOpen = _kWorkingWeekdays.contains(day.weekday);
                    final canBook = isOpen && !isPastDay;

                    final dayAppts = _currentAppointments
                        .where(
                          (a) =>
                              a.status != AppointmentStatus.cancelled &&
                              _sameDay(a.dateTime, day),
                        )
                        .toList();

                    // Porción del día que ya pasó (solo hoy)
                    double? elapsed;
                    if (isToday) {
                      final raw =
                          ((now.hour - _kStartHour) * 60 + now.minute) *
                          hourHeight /
                          60;
                      elapsed = raw < 0
                          ? 0.0
                          : (raw > gridHeight ? gridHeight : raw);
                    }

                    return Expanded(
                      child: SizedBox(
                        height: gridHeight,
                        child: Stack(
                          children: [
                            // Fondo: verde tenue = disponible, gris = cerrado/pasado
                            Column(
                              children: List.generate(totalHours, (i) {
                                return Container(
                                  height: hourHeight,
                                  decoration: BoxDecoration(
                                    color: canBook
                                        ? Colors.green.withOpacity(0.06)
                                        : Colors.grey.withOpacity(0.10),
                                    border: Border(
                                      top: BorderSide(
                                        color: Colors.grey.withOpacity(0.15),
                                      ),
                                      left: BorderSide(
                                        color: Colors.grey.withOpacity(0.15),
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ),

                            // Huecos clicables (hover + tap)
                            if (canBook)
                              Positioned.fill(
                                child: _FreeSlotLayer(
                                  day: day,
                                  startHour: _kStartHour,
                                  totalHours: totalHours,
                                  hourHeight: hourHeight,
                                  canBook: (slot) =>
                                      !slot.isBefore(DateTime.now()),
                                  onSelect: (slot) =>
                                      _bookSlot(context, dentistId, slot),
                                ),
                              ),

                            // Lo que ya pasó hoy, en gris
                            if (elapsed != null && elapsed > 0)
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                height: elapsed,
                                child: IgnorePointer(
                                  child: Container(
                                    color: Colors.grey.withOpacity(0.12),
                                  ),
                                ),
                              ),

                            // Bloques de citas
                            ...dayAppts.map<Widget>((appt) {
                              final startMinutes =
                                  (appt.dateTime.hour - _kStartHour) * 60 +
                                  appt.dateTime.minute;
                              if (startMinutes < 0 ||
                                  appt.dateTime.hour >= _kEndHour) {
                                return const SizedBox.shrink();
                              }
                              final topOffset = startMinutes * hourHeight / 60;
                              final blockHeight =
                                  appt.durationMinutes * hourHeight / 60;

                              return Positioned(
                                top: topOffset,
                                left: 1,
                                right: 1,
                                height: blockHeight.clamp(
                                  20.0,
                                  double.infinity,
                                ),
                                child: GestureDetector(
                                  onTap: () => _showAppointmentDetail(
                                    context,
                                    appt,
                                    dentistId,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _statusColor(
                                        appt.status,
                                      ).withOpacity(0.85),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          appt.patientName.split(' ').first,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                        if (blockHeight > 32)
                                          Text(
                                            appt.treatment,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 9,
                                              color: Colors.white70,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }),

                            // Línea de hora actual
                            if (elapsed != null &&
                                elapsed > 0 &&
                                elapsed < gridHeight)
                              Positioned(
                                top: elapsed,
                                left: 0,
                                right: 0,
                                child: IgnorePointer(
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: scheme.primary,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      Expanded(
                                        child: Container(
                                          height: 1.5,
                                          color: scheme.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // Helper de color — agregar junto a _formatTime y _formatDate
  Color _statusColor(AppointmentStatus status) {
    return switch (status) {
      AppointmentStatus.pending => Colors.blueAccent,
      AppointmentStatus.confirmed => Colors.orange,
      AppointmentStatus.completed => Colors.green,
      AppointmentStatus.cancelled => Colors.red,
    };
  }

  // ─── VISTA DIARIA ────────────────────────────────────────────────────────

  Widget _buildDayView(BuildContext context, String dentistId) {
    final now = DateTime.now();
    final day = _selectedDate;
    final dayStart = DateTime(day.year, day.month, day.day, _kStartHour);
    final dayEnd = DateTime(day.year, day.month, day.day, _kEndHour);
    final isClosed = !_kWorkingWeekdays.contains(day.weekday);
    final isPastDay = day.isBefore(_dateOnly(now));

    final dayAppts =
        _currentAppointments.where((a) => _sameDay(a.dateTime, day)).toList()
          ..sort((a, b) => a.dateTime.compareTo(b.dateTime));

    final blocks = <_DayBlock>[];

    void addFree(DateTime from, DateTime to) {
      if (isClosed || isPastDay) return;
      var start = from;
      if (_sameDay(day, now) && start.isBefore(now)) start = _roundUp15(now);
      if (!to.isAfter(start)) return;
      blocks.add(
        _DayBlock.free(start: start, minutes: to.difference(start).inMinutes),
      );
    }

    var cursor = dayStart;
    for (final appt in dayAppts) {
      final s = appt.dateTime;
      final e = s.add(Duration(minutes: appt.durationMinutes));
      final cancelled = appt.status == AppointmentStatus.cancelled;

      if (!cancelled && s.isAfter(cursor)) {
        addFree(cursor, s.isAfter(dayEnd) ? dayEnd : s);
      }
      blocks.add(_DayBlock.appointment(appt));
      if (!cancelled && e.isAfter(cursor)) cursor = e;
    }
    if (cursor.isBefore(dayEnd)) addFree(cursor, dayEnd);

    final activeCount = dayAppts
        .where((a) => a.status != AppointmentStatus.cancelled)
        .length;
    final free = _freeMinutes(day);
    final expectedTotal = dayAppts
        .where(
          (a) =>
              (a.status == AppointmentStatus.pending ||
                  a.status == AppointmentStatus.confirmed) &&
              a.expectedAmountCents != null,
        )
        .fold<int>(0, (s, a) => s + a.expectedAmountCents!);
    final summary = [
      activeCount == 0
          ? 'Sin citas'
          : '$activeCount cita${activeCount > 1 ? 's' : ''}',
      if (isClosed)
        'Sin atención'
      else if (free != null)
        '${_formatMinutes(free)} libres',
      if (expectedTotal > 0) 'Por cobrar ${formatMoney(expectedTotal)}',
    ].join(' · ');

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              summary,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Colors.grey[700],
              ),
            ),
          ),
        ),
        Expanded(
          child: blocks.isEmpty
              ? Center(
                  child: Text(
                    isClosed ? 'Día sin atención' : 'Sin citas este día',
                    style: TextStyle(
                      color: Colors.grey[400],
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(top: 8, bottom: 88),
                  itemCount: blocks.length,
                  itemBuilder: (context, index) {
                    final block = blocks[index];
                    return block.isAppointment
                        ? _AppointmentBlock(
                            appointment: block.appointment!,
                            onTap: () => _showAppointmentDetail(
                              context,
                              block.appointment!,
                              dentistId,
                            ),
                          )
                        : _FreeBlock(
                            start: block.start!,
                            minutes: block.minutes!,
                            onTap: () =>
                                _bookSlot(context, dentistId, block.start!),
                          );
                  },
                ),
        ),
      ],
    );
  }

  // ─── DETAIL / ACCIONES ───────────────────────────────────────────────────

  void _updateStatus(
    AppointmentBloc bloc,
    AppointmentEntity appo,
    String dentistId,
    AppointmentStatus newStatus, {
    String? notes,
  }) {
    final updated = AppointmentEntity(
      id: appo.id,
      patientId: appo.patientId,
      patientName: appo.patientName,
      dateTime: appo.dateTime,
      treatment: appo.treatment,
      durationMinutes: appo.durationMinutes,
      notes: notes == null ? appo.notes : (notes.isEmpty ? null : notes),
      expectedAmountCents: appo.expectedAmountCents,
      // ← nuevo
      status: newStatus,
    );
    bloc.add(UpdateAppointmentRequested(updated, dentistId));
  }

  Widget _statusButton({
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color),
      ),
      child: Text(label),
    );
  }

  // ─── DRAWER ──────────────────────────────────────────────────────────────

  void _showAddAppointment(
    BuildContext context,
    String dentistId, {
    PatientEntity? preselectedPatient,
    DateTime? initialDateTime,
  }) {
    final appointmentBloc = context.read<AppointmentBloc>();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (modalContext) => MultiBlocProvider(
        providers: [
          BlocProvider.value(value: appointmentBloc),
          BlocProvider(
            create: (_) =>
                sl<PatientBloc>()..add(GetPatientsStarted(dentistId)),
          ),
        ],
        child: AddAppointmentModal(
          dentistId: dentistId,
          preselectedPatient: preselectedPatient,
          initialDateTime: initialDateTime,
          existingAppointments: _currentAppointments,
          onSave: (newAppo) {
            appointmentBloc.add(AddAppointmentRequested(newAppo, dentistId));
          },
        ),
      ),
    );
  }

  Widget _buildDrawer(BuildContext context, String dentistId) {
    return Drawer(
      child: ListView(
        children: [
          const DrawerHeader(
            decoration: BoxDecoration(color: Colors.blue),
            child: Text(
              'Clinio',
              style: TextStyle(color: Colors.white, fontSize: 24),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.people),
            title: const Text('Pacientes'),
            onTap: () {
              Navigator.pop(context);
              context.push('/patients');
            },
          ),
          ListTile(
            leading: const Icon(Icons.storefront_outlined),
            title: const Text('Datos del consultorio'),
            onTap: () async {
              Navigator.pop(context);
              final current = await ClinicProfile.load(dentistId);
              if (!mounted) return;
              showClinicProfileDialog(this.context, dentistId, current);
            },
          ),
        ],
      ),
    );
  }

  // ─── ADD APPOINTMENT ─────────────────────────────────────────────────────

  void _showAppointmentDetail(
    BuildContext context,
    AppointmentEntity appo,
    String dentistId,
  ) {
    final appointmentBloc = context.read<AppointmentBloc>();
    final patientState = context.read<PatientBloc>().state;
    PatientEntity? patient;
    if (patientState is PatientLoaded) {
      patient = patientState.patients
          .where((p) => p.id == appo.patientId)
          .firstOrNull;
    }
    final observations = patient?.observations?.trim();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Encabezado
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      appo.patientName,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  _StatusChip(appo.status),
                ],
              ),
              const SizedBox(height: 8),
              Text(appo.treatment, style: const TextStyle(fontSize: 15)),
              if (appo.expectedAmountCents != null &&
                  (appo.status == AppointmentStatus.pending ||
                      appo.status == AppointmentStatus.confirmed)) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.payments_outlined,
                      size: 16,
                      color: Colors.green.shade700,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'A cobrar: ${formatMoney(appo.expectedAmountCents!)}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.green.shade800,
                      ),
                    ),
                  ],
                ),
              ],
              Text(
                '${_formatTime(appo.dateTime)} · ${appo.durationMinutes} min',
                style: TextStyle(fontSize: 13, color: Colors.grey[600]),
              ),
              if (observations != null && observations.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.amber.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.amber.shade700.withOpacity(0.5),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 18,
                        color: Colors.amber.shade800,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Observaciones médicas',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              observations,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (appo.notes != null && appo.notes!.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text(
                  'Notas de la consulta',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                ),
                const SizedBox(height: 2),
                Text(appo.notes!, style: const TextStyle(fontSize: 14)),
              ],
              const Divider(height: 28),

              // Acciones según estado
              if (appo.status == AppointmentStatus.pending) ...[
                // Contacto
                _sectionLabel('Contactar'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (patient != null && patient.phone.isNotEmpty) ...[
                      Expanded(
                        child: _actionButton(
                          icon: Icons.message,
                          label: 'WhatsApp',
                          color: const Color(0xFF25D366),
                          filled: true,
                          onTap: () {
                            Navigator.pop(context);
                            _sendWhatsAppReminder(appo, patient!);
                          },
                        ),
                      ),
                      if (!kIsWeb) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: _actionButton(
                            icon: Icons.phone,
                            label: 'Llamar',
                            color: Colors.blueAccent,
                            filled: false,
                            onTap: () {
                              Navigator.pop(context);
                              _callPatient(patient!);
                            },
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                _sectionLabel('Estado'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _actionButton(
                        icon: Icons.check_circle_outline,
                        label: 'Confirmar',
                        color: Colors.orange,
                        filled: true,
                        onTap: () {
                          _updateStatus(
                            appointmentBloc,
                            appo,
                            dentistId,
                            AppointmentStatus.confirmed,
                          );
                          Navigator.pop(context);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _actionButton(
                        icon: Icons.cancel_outlined,
                        label: 'Cancelar',
                        color: Colors.red,
                        filled: false,
                        onTap: () {
                          _updateStatus(
                            appointmentBloc,
                            appo,
                            dentistId,
                            AppointmentStatus.cancelled,
                          ); // ← updateStatus, no delete
                          Navigator.pop(context);
                        },
                      ),
                    ),
                  ],
                ),
              ],

              if (appo.status == AppointmentStatus.confirmed) ...[
                _sectionLabel('Contactar'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (patient != null && patient.phone.isNotEmpty) ...[
                      Expanded(
                        child: _actionButton(
                          icon: Icons.message,
                          label: 'WhatsApp',
                          color: const Color(0xFF25D366),
                          filled: true,
                          onTap: () {
                            Navigator.pop(context);
                            _sendWhatsAppReminder(appo, patient!);
                          },
                        ),
                      ),
                      if (!kIsWeb) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: _actionButton(
                            icon: Icons.phone,
                            label: 'Llamar',
                            color: Colors.blueAccent,
                            filled: false,
                            onTap: () {
                              Navigator.pop(context);
                              _callPatient(patient!);
                            },
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                _sectionLabel('Estado'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _actionButton(
                        icon: Icons.task_alt,
                        label: 'Completar',
                        color: Colors.green,
                        filled: true,
                        onTap: () {
                          Navigator.pop(context);
                          _completeWithNotes(
                            context,
                            appointmentBloc,
                            appo,
                            dentistId,
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _actionButton(
                        icon: Icons.cancel_outlined,
                        label: 'Cancelar',
                        color: Colors.red,
                        filled: false,
                        onTap: () {
                          _updateStatus(
                            appointmentBloc,
                            appo,
                            dentistId,
                            AppointmentStatus.cancelled,
                          ); // ← updateStatus, no delete
                          Navigator.pop(context);
                        },
                      ),
                    ),
                  ],
                ),
              ],

              if (appo.status == AppointmentStatus.completed) ...[
                _sectionLabel('Acciones'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _actionButton(
                        icon: Icons.edit_note,
                        label: (appo.notes == null || appo.notes!.isEmpty)
                            ? 'Agregar notas'
                            : 'Editar notas',
                        color: Colors.green,
                        filled: false,
                        onTap: () {
                          Navigator.pop(context);
                          _editNotes(context, appointmentBloc, appo, dentistId);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _actionButton(
                        icon: Icons.event_repeat,
                        label: 'Reagendar',
                        color: Colors.blueAccent,
                        filled: true,
                        onTap: () {
                          Navigator.pop(context);
                          _showAddAppointment(
                            context,
                            dentistId,
                            preselectedPatient: patient,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],

              if (appo.status == AppointmentStatus.cancelled) ...[
                _sectionLabel('Acciones'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _actionButton(
                        icon: Icons.event_repeat,
                        label: 'Reagendar',
                        color: Colors.blueAccent,
                        filled: true,
                        onTap: () {
                          Navigator.pop(context);
                          _showAddAppointment(
                            context,
                            dentistId,
                            preselectedPatient: patient,
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _actionButton(
                        icon: Icons.delete_outline,
                        label: 'Eliminar',
                        color: Colors.red,
                        filled: false,
                        onTap: () {
                          Navigator.pop(context);
                          _confirmDelete(
                            context,
                            appointmentBloc,
                            appo,
                            dentistId,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _sendWhatsAppReminder(
    AppointmentEntity appo,
    PatientEntity patient,
  ) async {
    // Limpiar el teléfono — quitar espacios, guiones, paréntesis
    // y asegurarse que tenga código de país
    String phone = patient.phone.replaceAll(RegExp(r'[\s\-\(\)]'), '');
    if (!phone.startsWith('+')) {
      phone = '+52$phone'; // Agregar código de México si no tiene prefijo
    }
    // Quitar el + para el formato de wa.me
    phone = phone.replaceAll('+', '');

    final fecha =
        '${appo.dateTime.day}/${appo.dateTime.month}/${appo.dateTime.year}';
    final hora = _formatTime(appo.dateTime);

    final mensaje =
        'Hola ${appo.patientName} 👋, te recordamos que tienes una cita '
        'el *$fecha* a las *$hora* para *${appo.treatment}*. '
        '¿Confirmas tu asistencia? 😊';

    final url = Uri.parse(
      'https://wa.me/$phone?text=${Uri.encodeComponent(mensaje)}',
    );

    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _callPatient(PatientEntity patient) async {
    String phone = patient.phone.replaceAll(RegExp(r'[\s\-\(\)]'), '');
    if (!phone.startsWith('+')) {
      phone = '+52$phone';
    }

    final url = Uri.parse('tel:$phone');

    if (await canLaunchUrl(url)) {
      await launchUrl(url);
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo abrir el marcador')),
        );
      }
    }
  }

  // ─── HELPERS ─────────────────────────────────────────────────────────────

  String _formatTime(DateTime dt) {
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _formatDate(DateTime dt) {
    const months = [
      '',
      'enero',
      'febrero',
      'marzo',
      'abril',
      'mayo',
      'junio',
      'julio',
      'agosto',
      'septiembre',
      'octubre',
      'noviembre',
      'diciembre',
    ];
    const days = [
      '',
      'lunes',
      'martes',
      'miércoles',
      'jueves',
      'viernes',
      'sábado',
      'domingo',
    ];
    return '${days[dt.weekday]}, ${dt.day} de ${months[dt.month]}';
  }
}

// ─── WIDGETS AUXILIARES ──────────────────────────────────────────────────────

class _SlotTile extends StatelessWidget {
  final TimeOfDay slotTime;
  final AppointmentEntity? appointment;
  final VoidCallback? onTap;

  const _SlotTile({required this.slotTime, this.appointment, this.onTap});

  @override
  Widget build(BuildContext context) {
    final timeLabel = '${slotTime.hour.toString().padLeft(2, '0')}:00';
    final isEmpty = appointment == null;

    return InkWell(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isEmpty
              ? Theme.of(context).colorScheme.surfaceVariant.withOpacity(0.3)
              : _statusColor(appointment!.status).withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isEmpty
                ? Theme.of(context).colorScheme.outline.withOpacity(0.2)
                : _statusColor(appointment!.status).withOpacity(0.4),
          ),
        ),
        child: Row(
          children: [
            // Hora
            SizedBox(
              width: 48,
              child: Text(
                timeLabel,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: isEmpty ? Colors.grey[500] : Colors.grey[700],
                ),
              ),
            ),
            const SizedBox(width: 12),

            // Contenido del slot
            Expanded(
              child: isEmpty
                  ? Text(
                      'Disponible',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey[400],
                        fontStyle: FontStyle.italic,
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          appointment!.patientName,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          appointment!.treatment,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
            ),

            // Indicador de estado
            if (!isEmpty) _StatusChip(appointment!.status),
          ],
        ),
      ),
    );
  }

  Color _statusColor(AppointmentStatus status) {
    return switch (status) {
      AppointmentStatus.pending => Colors.blueAccent,
      AppointmentStatus.confirmed => Colors.orange,
      AppointmentStatus.completed => Colors.green,
      AppointmentStatus.cancelled => Colors.red,
    };
  }
}

class _StatusChip extends StatelessWidget {
  final AppointmentStatus status;

  const _StatusChip(this.status);

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      AppointmentStatus.pending => ('Pendiente', Colors.blueAccent),
      AppointmentStatus.confirmed => ('Confirmada', Colors.orange),
      AppointmentStatus.completed => ('Completada', Colors.green),
      AppointmentStatus.cancelled => ('Cancelada', Colors.red),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: color,
        ),
      ),
    );
  }
}

// ─── Modelo de bloque de tiempo ──────────────────────────────────────────────

class _DayBlock {
  final bool isAppointment;
  final AppointmentEntity? appointment;
  final DateTime? start;
  final int? minutes;

  const _DayBlock._({
    required this.isAppointment,
    this.appointment,
    this.start,
    this.minutes,
  });

  factory _DayBlock.appointment(AppointmentEntity appt) =>
      _DayBlock._(isAppointment: true, appointment: appt);

  factory _DayBlock.free({required DateTime start, required int minutes}) =>
      _DayBlock._(isAppointment: false, start: start, minutes: minutes);
}

// ─── Bloque de cita ───────────────────────────────────────────────────────────

class _AppointmentBlock extends StatelessWidget {
  final AppointmentEntity appointment;
  final VoidCallback onTap;

  const _AppointmentBlock({required this.appointment, required this.onTap});

  Color _statusColor(AppointmentStatus status) => switch (status) {
    AppointmentStatus.pending => Colors.blueAccent,
    AppointmentStatus.confirmed => Colors.orange,
    AppointmentStatus.completed => Colors.green,
    AppointmentStatus.cancelled => Colors.red,
  };

  String _formatTime(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  String _formatDuration(int minutes) {
    if (minutes < 60) return '${minutes} min';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}min';
  }

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(appointment.status);
    final endTime = appointment.dateTime.add(
      Duration(minutes: appointment.durationMinutes),
    );
    final isCancelled = appointment.status == AppointmentStatus.cancelled;

    return InkWell(
      onTap: onTap,
      child: Opacity(
        opacity: isCancelled ? 0.5 : 1.0, // ← atenuado si cancelada
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: color.withOpacity(0.1),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: color.withOpacity(0.4),
              style: isCancelled ? BorderStyle.solid : BorderStyle.solid,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 4,
                height: 44,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Nombre tachado si cancelada
                    Text(
                      appointment.patientName,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        decoration: isCancelled
                            ? TextDecoration.lineThrough
                            : TextDecoration.none,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isCancelled
                          ? '${appointment.treatment} · Cancelada'
                          : appointment.treatment,
                      style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${_formatTime(appointment.dateTime)} – ${_formatTime(endTime)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _formatDuration(appointment.durationMinutes),
                    style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                  ),
                  if (appointment.expectedAmountCents != null &&
                      (appointment.status == AppointmentStatus.pending ||
                          appointment.status == AppointmentStatus.confirmed))
                    Text(
                      formatMoney(appointment.expectedAmountCents!),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.green[700],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Bloque libre ─────────────────────────────────────────────────────────────

class _FreeBlock extends StatelessWidget {
  final DateTime start;
  final int minutes;
  final VoidCallback? onTap;

  const _FreeBlock({required this.start, required this.minutes, this.onTap});

  String _formatTime(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  String _formatDuration(int minutes) {
    if (minutes < 60) return '$minutes min libres';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return m == 0 ? '${h}h libres' : '${h}h ${m}min libres';
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.green.withOpacity(0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.green.withOpacity(0.25)),
        ),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 36,
              decoration: BoxDecoration(
                color: Colors.green[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              _formatTime(start),
              style: TextStyle(
                fontSize: 13,
                color: Colors.green[800],
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _formatDuration(minutes),
                style: TextStyle(fontSize: 13, color: Colors.green[700]),
              ),
            ),
            if (onTap != null)
              Icon(
                Icons.add_circle_outline,
                size: 18,
                color: Colors.green[700],
              ),
          ],
        ),
      ),
    );
  }
}

// Capa interactiva sobre las celdas libres de un día en la grilla semanal
class _FreeSlotLayer extends StatefulWidget {
  final DateTime day;
  final int startHour;
  final int totalHours;
  final double hourHeight;
  final bool Function(DateTime slot) canBook;
  final void Function(DateTime slot) onSelect;

  const _FreeSlotLayer({
    required this.day,
    required this.startHour,
    required this.totalHours,
    required this.hourHeight,
    required this.canBook,
    required this.onSelect,
  });

  @override
  State<_FreeSlotLayer> createState() => _FreeSlotLayerState();
}

class _FreeSlotLayerState extends State<_FreeSlotLayer> {
  static const int _snapMinutes = 30;
  DateTime? _hoverSlot;

  DateTime? _slotAt(double dy) {
    final minutes = (dy / widget.hourHeight * 60).floor();
    if (minutes < 0 || minutes >= widget.totalHours * 60) return null;
    final snapped = (minutes ~/ _snapMinutes) * _snapMinutes;
    return DateTime(
      widget.day.year,
      widget.day.month,
      widget.day.day,
      widget.startHour,
      snapped,
    );
  }

  void _onHover(PointerEvent e) {
    final slot = _slotAt(e.localPosition.dy);
    final next = (slot != null && widget.canBook(slot)) ? slot : null;
    if (next != _hoverSlot) setState(() => _hoverSlot = next);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final slot = _hoverSlot;

    return MouseRegion(
      cursor: slot != null ? SystemMouseCursors.click : MouseCursor.defer,
      onHover: _onHover,
      onExit: (_) => setState(() => _hoverSlot = null),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final s = _slotAt(d.localPosition.dy);
          if (s != null) widget.onSelect(s);
        },
        child: Stack(
          children: [
            if (slot != null)
              Positioned(
                top:
                    ((slot.hour - widget.startHour) * 60 + slot.minute) *
                    widget.hourHeight /
                    60,
                left: 2,
                right: 2,
                height: _snapMinutes * widget.hourHeight / 60,
                child: IgnorePointer(
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.primary.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: scheme.primary.withOpacity(0.5),
                      ),
                    ),
                    child: Text(
                      '+ ${slot.hour.toString().padLeft(2, '0')}:${slot.minute.toString().padLeft(2, '0')}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NotesResult {
  final String notes;
  final int? paidCents; // null = no se cobró nada
  final bool alsoCharge; // true = cobro nuevo, false = abono al saldo

  const _NotesResult({
    required this.notes,
    this.paidCents,
    this.alsoCharge = true,
  });
}

class _NotesDialog extends StatefulWidget {
  final AppointmentEntity appointment;
  final String title;
  final String confirmLabel;

  /// Si no es null, se muestra la sección de cobro (solo al completar).
  final int? saldoCents;

  const _NotesDialog({
    required this.appointment,
    required this.title,
    required this.confirmLabel,
    this.saldoCents,
  });

  @override
  State<_NotesDialog> createState() => _NotesDialogState();
}

class _NotesDialogState extends State<_NotesDialog> {
  late final TextEditingController _notes = TextEditingController(
    text: widget.appointment.notes ?? '',
  );
  late final TextEditingController _paid = TextEditingController(
    text: widget.appointment.expectedAmountCents == null
        ? ''
        : moneyToInput(widget.appointment.expectedAmountCents!),
  );
  late bool _applyToBalance = (widget.saldoCents ?? 0) > 0;
  String? _error;

  int get _saldo => widget.saldoCents ?? 0;

  int get _typed => parseMoneyToCents(_paid.text) ?? 0;

  bool get _alsoCharge => !(_applyToBalance && _saldo > 0);

  int get _remaining => (_alsoCharge ? _saldo + _typed : _saldo) - _typed;

  @override
  void dispose() {
    _notes.dispose();
    _paid.dispose();
    super.dispose();
  }

  void _submit() {
    int? paid;
    if (widget.saldoCents != null && _paid.text.trim().isNotEmpty) {
      paid = parseMoneyToCents(_paid.text);
      if (paid == null) {
        setState(
          () => _error = 'Cantidad inválida. Déjala vacía si no se cobró nada.',
        );
        return;
      }
    }
    Navigator.pop(
      context,
      _NotesResult(
        notes: _notes.text.trim(),
        paidCents: paid,
        alsoCharge: _alsoCharge,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.appointment;
    final expected = a.expectedAmountCents;

    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${a.patientName} · ${a.treatment}',
              style: TextStyle(fontSize: 13, color: Colors.grey[600]),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              minLines: 3,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Notas de la consulta (opcional)',
                hintText:
                    'Qué se hizo, observaciones, indicaciones, pendientes…',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            if (widget.saldoCents != null) ...[
              const SizedBox(height: 18),
              const Text(
                'Cobro de la cita',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _paid,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                ],
                decoration: InputDecoration(
                  labelText: 'Cantidad cobrada (efectivo)',
                  prefixText: '\$ ',
                  helperText: expected != null
                      ? 'Monto a cobrar: ${formatMoney(expected)}. Déjalo vacío si no se cobró.'
                      : 'Déjalo vacío si no se cobró nada.',
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_saldo > 0)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Abonar al saldo pendiente'),
                  subtitle: Text(
                    'Saldo actual: ${formatMoney(_saldo)}. Apágalo si es un cobro nuevo.',
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: _applyToBalance,
                  onChanged: (v) => setState(() => _applyToBalance = v),
                ),
              if (_typed > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _remaining < 0
                        ? 'Quedará saldo a favor: ${formatMoney(-_remaining)}'
                        : 'Saldo restante del paciente: ${formatMoney(_remaining)}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _remaining < 0
                          ? Colors.blue.shade700
                          : Colors.grey[800],
                    ),
                  ),
                ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Volver'),
        ),
        ElevatedButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}
