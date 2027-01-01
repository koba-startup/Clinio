import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/entities/ledger_entry_entity.dart';
import '../../../../core/services/clinic_profile.dart';
import '../../../../core/services/receipt_pdf.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/clinic_profile_dialog.dart';
import '../../../../injection_container.dart';
import '../bloc/ledger_bloc.dart';

class PatientAccountSection extends StatelessWidget {
  final String patientId;
  final String patientName;
  final String dentistId;

  const PatientAccountSection({
    super.key,
    required this.patientId,
    required this.patientName,
    required this.dentistId,
  });

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) =>
          sl<LedgerBloc>()
            ..add(GetLedgerStarted(dentistId: dentistId, patientId: patientId)),
      child: _AccountView(patientName: patientName, dentistId: dentistId),
    );
  }
}

class _AccountView extends StatefulWidget {
  final String patientName;
  final String dentistId;

  const _AccountView({required this.patientName, required this.dentistId});

  @override
  State<_AccountView> createState() => _AccountViewState();
}

class _AccountViewState extends State<_AccountView> {
  static const int _initialCount = 5;
  static const _months = [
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

  List<LedgerEntryEntity>? _entries;
  bool _showAll = false;

  String _date(DateTime d) => '${d.day} ${_months[d.month]} ${d.year}';

  // ── Acciones ───────────────────────────────────────────────────────────────
  Future<void> _newCharge() async {
    final result = await showDialog<(String, int)>(
      context: context,
      builder: (_) => const _ChargeDialog(),
    );
    if (result == null || !mounted) return;
    context.read<LedgerBloc>().add(
      AddChargeRequested(concept: result.$1, amountCents: result.$2),
    );
  }

  Future<void> _newPayment(int saldo) async {
    final result = await showDialog<(String, int, bool)>(
      context: context,
      builder: (_) => _PaymentDialog(saldoCents: saldo),
    );
    if (result == null || !mounted) return;
    context.read<LedgerBloc>().add(
      AddPaymentRequested(
        concept: result.$1,
        amountCents: result.$2,
        alsoCharge: result.$3,
      ),
    );
  }

  Future<void> _confirmDelete(LedgerEntryEntity e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar movimiento'),
        content: Text(
          '¿Eliminar "${e.concept}" por ${formatMoney(e.amountCents)}? '
          'El saldo se recalculará. Los comprobantes ya entregados no cambian.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      context.read<LedgerBloc>().add(DeleteEntryRequested(e.id));
    }
  }

  void _openLatestReceipt() {
    final latest = _entries
        ?.where((e) => e.type == LedgerEntryType.payment)
        .firstOrNull;
    if (latest != null) _openReceipt(latest);
  }

  Future<void> _openReceipt(LedgerEntryEntity payment) async {
    try {
      var profile = await ClinicProfile.load(widget.dentistId);
      if (!mounted) return;
      if (profile.isEmpty) {
        final saved = await showClinicProfileDialog(
          context,
          widget.dentistId,
          profile,
        );
        if (saved == null || !mounted) return;
        profile = saved;
      }
      await printPaymentReceipt(
        profile: profile,
        patientName: widget.patientName,
        payment: payment,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo generar el comprobante'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // ── UI ─────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return BlocConsumer<LedgerBloc, LedgerState>(
      listener: (context, state) {
        if (state is LedgerOperationSuccess) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.message),
              backgroundColor: Colors.green,
              duration: const Duration(seconds: 8),
              action: state.isPayment
                  ? SnackBarAction(
                      label: 'Comprobante',
                      textColor: Colors.white,
                      onPressed: _openLatestReceipt,
                    )
                  : null,
            ),
          );
        } else if (state is LedgerError && _entries != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(state.message), backgroundColor: Colors.red),
          );
        }
      },
      builder: (context, state) {
        if (state is LedgerLoaded) _entries = state.entries;
        final entries = _entries;

        if (entries == null) {
          if (state is LedgerError) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                state.message,
                style: const TextStyle(color: Colors.red),
              ),
            );
          }
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final saldo = ledgerBalance(entries);
        final totalCharges = entries
            .where((e) => e.type == LedgerEntryType.charge)
            .fold<int>(0, (s, e) => s + e.amountCents);
        final totalPayments = entries
            .where((e) => e.type == LedgerEntryType.payment)
            .fold<int>(0, (s, e) => s + e.amountCents);

        final Color color;
        final String label;
        if (saldo > 0) {
          color = Colors.deepOrange.shade700;
          label = 'Saldo pendiente';
        } else if (saldo == 0) {
          color = Colors.green.shade700;
          label = entries.isEmpty ? 'Sin movimientos' : 'Sin saldo pendiente';
        } else {
          color = Colors.blue.shade700;
          label = 'Saldo a favor';
        }

        final visible = _showAll
            ? entries
            : entries.take(_initialCount).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Cuenta y pagos',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: color.withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withOpacity(0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    formatMoney(saldo.abs()),
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                  if (entries.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Cargos ${formatMoney(totalCharges)}  ·  Pagos ${formatMoney(totalPayments)}',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Nuevo cargo'),
                    onPressed: _newCharge,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('Registrar pago'),
                    onPressed: () => _newPayment(saldo),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...visible.map(_entryTile),
            if (entries.length > _initialCount)
              TextButton(
                onPressed: () => setState(() => _showAll = !_showAll),
                child: Text(
                  _showAll ? 'Ver menos' : 'Ver todos (${entries.length})',
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _entryTile(LedgerEntryEntity e) {
    final isPayment = e.type == LedgerEntryType.payment;
    final color = isPayment
        ? Colors.green.shade700
        : Colors.deepOrange.shade700;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.only(left: 12, top: 6, bottom: 6, right: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Icon(
            isPayment ? Icons.south_west : Icons.north_east,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.concept,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${isPayment ? 'Pago' : 'Cargo'} · ${_date(e.date)}',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
              ],
            ),
          ),
          Text(
            '${isPayment ? '-' : '+'}${formatMoney(e.amountCents)}',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'receipt') _openReceipt(e);
              if (v == 'delete') _confirmDelete(e);
            },
            itemBuilder: (_) => [
              if (isPayment)
                const PopupMenuItem(
                  value: 'receipt',
                  child: Text('Comprobante'),
                ),
              const PopupMenuItem(value: 'delete', child: Text('Eliminar')),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Diálogo: nuevo cargo ─────────────────────────────────────────────────────
class _ChargeDialog extends StatefulWidget {
  const _ChargeDialog();

  @override
  State<_ChargeDialog> createState() => _ChargeDialogState();
}

class _ChargeDialogState extends State<_ChargeDialog> {
  final _concept = TextEditingController();
  final _amount = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _concept.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    final concept = _concept.text.trim();
    final cents = parseMoneyToCents(_amount.text);
    if (concept.isEmpty) {
      setState(() => _error = 'Escribe el concepto');
      return;
    }
    if (cents == null) {
      setState(() => _error = 'Monto inválido');
      return;
    }
    Navigator.pop(context, (concept, cents));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nuevo cargo'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Lo que el paciente debe: un tratamiento completo, una consulta, etc.',
              style: TextStyle(fontSize: 13, color: Colors.grey[600]),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _concept,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Concepto',
                hintText: 'Ej. Ortodoncia (tratamiento completo)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Monto',
                prefixText: '\$ ',
                border: OutlineInputBorder(),
              ),
            ),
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
          child: const Text('Cancelar'),
        ),
        ElevatedButton(onPressed: _submit, child: const Text('Guardar')),
      ],
    );
  }
}

// ── Diálogo: registrar pago ──────────────────────────────────────────────────
class _PaymentDialog extends StatefulWidget {
  final int saldoCents;

  const _PaymentDialog({required this.saldoCents});

  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  final _concept = TextEditingController();
  final _amount = TextEditingController();
  late bool _alsoCharge = widget.saldoCents <= 0;
  String? _error;

  @override
  void dispose() {
    _concept.dispose();
    _amount.dispose();
    super.dispose();
  }

  int get _typed => parseMoneyToCents(_amount.text) ?? 0;

  int get _remaining =>
      (_alsoCharge ? widget.saldoCents + _typed : widget.saldoCents) - _typed;

  void _submit() {
    final cents = parseMoneyToCents(_amount.text);
    if (cents == null) {
      setState(() => _error = 'Monto inválido');
      return;
    }
    final typedConcept = _concept.text.trim();
    final concept = typedConcept.isEmpty
        ? (_alsoCharge ? 'Cobro de consulta' : 'Abono')
        : typedConcept;
    Navigator.pop(context, (concept, cents, _alsoCharge));
  }

  @override
  Widget build(BuildContext context) {
    final saldo = widget.saldoCents;

    return AlertDialog(
      title: const Text('Registrar pago'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              saldo > 0
                  ? 'Saldo pendiente: ${formatMoney(saldo)}'
                  : 'Sin saldo pendiente',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Monto recibido (efectivo)',
                prefixText: '\$ ',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _concept,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Concepto (opcional)',
                hintText: _alsoCharge ? 'Ej. Limpieza dental' : 'Abono',
                border: const OutlineInputBorder(),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Cobro nuevo'),
              subtitle: const Text(
                'Actívalo si este monto no estaba en el saldo, por ejemplo una '
                'consulta que se cobra y se paga en el momento.',
                style: TextStyle(fontSize: 12),
              ),
              value: _alsoCharge,
              onChanged: (v) => setState(() => _alsoCharge = v),
            ),
            if (_typed > 0)
              Text(
                _remaining < 0
                    ? 'Quedará saldo a favor: ${formatMoney(-_remaining)}'
                    : 'Saldo restante: ${formatMoney(_remaining)}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _remaining < 0
                      ? Colors.blue.shade700
                      : Colors.grey[800],
                ),
              ),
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
          child: const Text('Cancelar'),
        ),
        ElevatedButton(onPressed: _submit, child: const Text('Registrar')),
      ],
    );
  }
}
