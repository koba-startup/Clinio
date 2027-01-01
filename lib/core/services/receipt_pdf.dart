import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../entities/ledger_entry_entity.dart';
import '../utils/money.dart';
import 'clinic_profile.dart';

Future<void> printPaymentReceipt({
  required ClinicProfile profile,
  required String patientName,
  required LedgerEntryEntity payment,
}) async {
  final before = payment.balanceBeforeCents ?? payment.amountCents;
  final after = before - payment.amountCents;
  final folio =
      (payment.id.length >= 6 ? payment.id.substring(0, 6) : payment.id)
          .toUpperCase();
  final d = payment.date;
  final fecha =
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  final title = profile.clinicName.isNotEmpty
      ? profile.clinicName
      : profile.doctorName;

  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.letter,
      margin: pw.EdgeInsets.all(40),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          ),
          if (profile.clinicName.isNotEmpty && profile.doctorName.isNotEmpty)
            pw.Text(profile.doctorName, style: pw.TextStyle(fontSize: 12)),
          if (profile.phone.isNotEmpty)
            pw.Text('Tel. ${profile.phone}', style: pw.TextStyle(fontSize: 11)),
          pw.SizedBox(height: 16),
          pw.Divider(),
          pw.SizedBox(height: 8),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'COMPROBANTE DE PAGO',
                style: pw.TextStyle(
                  fontSize: 16,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [pw.Text('Folio: $folio'), pw.Text('Fecha: $fecha')],
              ),
            ],
          ),
          pw.SizedBox(height: 18),
          _line('Paciente', patientName),
          _line('Concepto', payment.concept),
          pw.SizedBox(height: 18),
          pw.Container(
            decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.8)),
            child: pw.Column(
              children: [
                _amountRow(
                  'Saldo anterior (debía)',
                  formatMoney(before, decimals: true),
                ),
                pw.Divider(height: 0),
                _amountRow(
                  'Abono recibido',
                  formatMoney(payment.amountCents, decimals: true),
                ),
                pw.Divider(height: 0),
                _amountRow(
                  'Saldo restante',
                  formatMoney(after, decimals: true),
                  bold: true,
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 60),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Column(
              children: [
                pw.Container(width: 180, height: 0.8, color: PdfColors.black),
                pw.SizedBox(height: 4),
                pw.Text(
                  'Firma de quien recibe',
                  style: pw.TextStyle(fontSize: 10),
                ),
              ],
            ),
          ),
          pw.Spacer(),
          pw.Text(
            'Comprobante de pago en efectivo. No es una factura fiscal.',
            style: pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
          ),
        ],
      ),
    ),
  );

  await Printing.layoutPdf(
    onLayout: (format) async => doc.save(),
    name: 'Comprobante-$folio.pdf',
  );
}

pw.Widget _line(String label, String value) => pw.Padding(
  padding: pw.EdgeInsets.only(bottom: 6),
  child: pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.SizedBox(
        width: 80,
        child: pw.Text(
          '$label:',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
        ),
      ),
      pw.Expanded(child: pw.Text(value)),
    ],
  ),
);

pw.Widget _amountRow(String label, String value, {bool bold = false}) {
  final style = pw.TextStyle(
    fontSize: 13,
    fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
  );
  return pw.Padding(
    padding: pw.EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label, style: style),
        pw.Text(value, style: style),
      ],
    ),
  );
}
