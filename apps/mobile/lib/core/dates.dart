/// Datas de calendário (vencimento, recebimento) trafegam como AAAA-MM-DD,
/// ou ISO-8601 (com hora/fuso em timestamps de auditoria como adjusted_at).
DateTime parseApiDate(String value) {
  final datePart = value.contains('T')
      ? value.split('T')[0]
      : (value.contains(' ') ? value.split(' ')[0] : value);
  final parts = datePart.split('-').map(int.parse).toList();
  return DateTime(parts[0], parts[1], parts[2]);
}

String toApiDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${_two(date.month)}-${_two(date.day)}';

String formatDateBr(String apiDate) {
  final date = parseApiDate(apiDate);
  return '${_two(date.day)}/${_two(date.month)}/${date.year}';
}

String formatDateTimeBr(DateTime dt) {
  final d = dt.toLocal();
  return '${_two(d.day)}/${_two(d.month)}/${d.year} às ${_two(d.hour)}:${_two(d.minute)}';
}

String _two(int value) => value.toString().padLeft(2, '0');

const _months = [
  'janeiro',
  'fevereiro',
  'março',
  'abril',
  'maio',
  'junho',
  'julho',
  'agosto',
  'setembro',
  'outubro',
  'novembro',
  'dezembro',
];

const _weekdays = [
  'segunda',
  'terça',
  'quarta',
  'quinta',
  'sexta',
  'sábado',
  'domingo',
];

String monthName(int month) => _months[month - 1];

/// 23/12, para rótulos curtos.
String formatDayMonth(String apiDate) {
  final date = parseApiDate(apiDate);
  return '${_two(date.day)}/${_two(date.month)}';
}

/// "quarta, 23 de dezembro"; o ano só aparece quando não é o atual.
String formatLongDate(DateTime date) =>
    '${_weekdays[date.weekday - 1]}, ${date.day} de ${monthName(date.month)}'
    '${date.year == DateTime.now().year ? '' : ' de ${date.year}'}';

/// Dias de calendário entre hoje e a data, sem efeito de horário de verão.
int daysFromToday(DateTime date) {
  final now = DateTime.now();
  return DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
}

/// Prazo em linguagem comum: "Vence amanhã", "Venceu há 3 dias".
String dueLabel(DateTime due) => switch (daysFromToday(due)) {
  -1 => 'Venceu ontem',
  final days && < 0 => 'Venceu há ${-days} dias',
  0 => 'Vence hoje',
  1 => 'Vence amanhã',
  final days => 'Vence em $days dias',
};
