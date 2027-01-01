import 'package:flutter/material.dart';
import '../services/clinic_profile.dart';

Future<ClinicProfile?> showClinicProfileDialog(
  BuildContext context,
  String dentistId,
  ClinicProfile current,
) {
  return showDialog<ClinicProfile>(
    context: context,
    builder: (_) =>
        _ClinicProfileDialog(dentistId: dentistId, current: current),
  );
}

class _ClinicProfileDialog extends StatefulWidget {
  final String dentistId;
  final ClinicProfile current;

  const _ClinicProfileDialog({required this.dentistId, required this.current});

  @override
  State<_ClinicProfileDialog> createState() => _ClinicProfileDialogState();
}

class _ClinicProfileDialogState extends State<_ClinicProfileDialog> {
  late final _doctor = TextEditingController(text: widget.current.doctorName);
  late final _clinic = TextEditingController(text: widget.current.clinicName);
  late final _phone = TextEditingController(text: widget.current.phone);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _doctor.dispose();
    _clinic.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_doctor.text.trim().isEmpty && _clinic.text.trim().isEmpty) {
      setState(
        () =>
            _error = 'Escribe al menos el nombre del doctor o del consultorio',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final profile = ClinicProfile(
      doctorName: _doctor.text.trim(),
      clinicName: _clinic.text.trim(),
      phone: _phone.text.trim(),
    );
    try {
      await ClinicProfile.save(widget.dentistId, profile);
      if (mounted) Navigator.pop(context, profile);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'No se pudo guardar. Intenta de nuevo.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Datos del consultorio'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Aparecen en los comprobantes y documentos que imprimas.',
              style: TextStyle(fontSize: 13, color: Colors.grey[600]),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _doctor,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nombre del doctor(a)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _clinic,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nombre del consultorio',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Teléfono',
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
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Guardar'),
        ),
      ],
    );
  }
}
