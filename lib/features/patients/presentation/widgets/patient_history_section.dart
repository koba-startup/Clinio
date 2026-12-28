import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/entities/appointment_entity.dart';
import '../../../../injection_container.dart';
import '../../../appointments/presentation/bloc/appointment_bloc.dart';

class PatientHistorySection extends StatelessWidget {
  final String patientId;
  final String dentistId;

  const PatientHistorySection({
    super.key,
    required this.patientId,
    required this.dentistId,
  });

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) =>
      sl<AppointmentBloc>()..add(GetAppointmentsStarted(dentistId)),
      child: _HistoryView(patientId: patientId),
    );
  }
}

class _HistoryView extends StatefulWidget {
  final String patientId;

  const _HistoryView({required this.patientId});

  @override
  State<_HistoryView> createState() => _HistoryViewState();
}

class _HistoryViewState extends State<_HistoryView> {
  static const int _initialCount = 5;
  bool _showAll = false;

  static const _months = [
    '', 'ene', 'feb', 'mar', 'abr', 'may', 'jun',
    'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
  ];

  String _date(DateTime d) => '${d.day} ${_months[d.month]} ${d.year}';

  String _time(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Color _color(AppointmentStatus s) => switch (s) {
    AppointmentStatus.pending => Colors.blueAccent,
    AppointmentStatus.confirmed => Colors.orange,
    AppointmentStatus.completed => Colors.green,
    AppointmentStatus.cancelled => Colors.red,
  };

  String _label(AppointmentStatus s) => switch (s) {
    AppointmentStatus.pending => 'Pendiente',
    AppointmentStatus.confirmed => 'Confirmada',
    AppointmentStatus.completed => 'Completada',
    AppointmentStatus.cancelled => 'Cancelada',
  };

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AppointmentBloc, AppointmentState>(
      builder: (context, state) {
        if (state is AppointmentError) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'No se pudo cargar el historial',
              style: TextStyle(color: Colors.red),
            ),
          );
        }
        if (state is! AppointmentLoaded) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final now = DateTime.now();

        // Más reciente primero
        final all = state.appointments
            .where((a) => a.patientId == widget.patientId)
            .toList()
          ..sort((a, b) => b.dateTime.compareTo(a.dateTime));

        final upcoming = all
            .where(
              (a) =>
          !a.dateTime.isBefore(now) &&
              (a.status == AppointmentStatus.pending ||
                  a.status == AppointmentStatus.confirmed),
        )
            .toList();
        // La lista va de más reciente a más antigua: la última es la más cercana
        final next = upcoming.isEmpty ? null : upcoming.last;

        final completed =
        all.where((a) => a.status == AppointmentStatus.completed).toList();
        final last = completed.isEmpty ? null : completed.first;

        final cancelledCount =
            all.where((a) => a.status == AppointmentStatus.cancelled).length;

        final visible = _showAll ? all : all.take(_initialCount).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Historial de citas',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(width: 8),
                if (all.isNotEmpty)
                  Text(
                    '(${all.length})',
                    style: TextStyle(color: Colors.grey[600]),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (all.isEmpty)
              Text(
                'Sin citas registradas',
                style: TextStyle(
                  color: Colors.grey[500],
                  fontStyle: FontStyle.italic,
                ),
              )
            else ...[
              _summary(context, next, last, completed.length, cancelledCount),
              const SizedBox(height: 12),
              ...visible.map(_item),
              if (all.length > _initialCount)
                TextButton(
                  onPressed: () => setState(() => _showAll = !_showAll),
                  child: Text(
                    _showAll ? 'Ver menos' : 'Ver todas (${all.length})',
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  Widget _summary(
      BuildContext context,
      AppointmentEntity? next,
      AppointmentEntity? last,
      int completed,
      int cancelled,
      ) {
    final scheme = Theme.of(context).colorScheme;

    Widget stat(String title, String value, [String? sub]) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: 11, color: Colors.grey[600])),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          if (sub != null && sub.isNotEmpty)
            Text(sub, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withOpacity(0.35),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              stat(
                'Próxima cita',
                next == null
                    ? 'Sin agendar'
                    : '${_date(next.dateTime)} · ${_time(next.dateTime)}',
                next?.treatment,
              ),
              const SizedBox(width: 12),
              stat(
                'Última visita',
                last == null ? '—' : _date(last.dateTime),
                last?.treatment,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '$completed completada${completed == 1 ? '' : 's'} · '
                  '$cancelled cancelada${cancelled == 1 ? '' : 's'}',
              style: TextStyle(fontSize: 12, color: Colors.grey[700]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _item(AppointmentEntity a) {
    final color = _color(a.status);
    final end = a.dateTime.add(Duration(minutes: a.durationMinutes));
    final cancelled = a.status == AppointmentStatus.cancelled;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 4,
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
                  Text(
                    a.treatment.isEmpty ? 'Sin tratamiento' : a.treatment,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      decoration: cancelled ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_date(a.dateTime)} · ${_time(a.dateTime)} – ${_time(end)}',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                  if (a.notes != null && a.notes!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      a.notes!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            _chip(a.status),
          ],
        ),
      ),
    );
  }

  Widget _chip(AppointmentStatus s) {
    final color = _color(s);
    return Align(
      alignment: Alignment.topRight,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.4)),
        ),
        child: Text(
          _label(s),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ),
    );
  }
}