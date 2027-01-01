/// Formatea centavos como pesos: 1250050 -> $12,500.50
String formatMoney(int cents, {bool decimals = false}) {
  final negative = cents < 0;
  final abs = cents.abs();
  final pesos = abs ~/ 100;
  final rest = abs % 100;
  final whole = pesos.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (m) => ',',
  );
  final frac = (decimals || rest != 0)
      ? '.${rest.toString().padLeft(2, '0')}'
      : '';
  return '${negative ? '-' : ''}\$$whole$frac';
}

/// Convierte "1,250.50" a centavos. null si es inválido o menor o igual a 0.
int? parseMoneyToCents(String input) {
  final cleaned = input.replaceAll(RegExp(r'[,\s\$]'), '');
  final value = double.tryParse(cleaned);
  if (value == null || value <= 0) return null;
  return (value * 100).round();
}

/// 80000 -> "800", 80050 -> "800.50"
String moneyToInput(int cents) {
  final pesos = cents ~/ 100;
  final rest = cents % 100;
  return rest == 0 ? '$pesos' : '$pesos.${rest.toString().padLeft(2, '0')}';
}
