const passwordRequirement = 'Use pelo menos 8 caracteres e inclua uma letra.';

final _letter = RegExp(r'\p{L}', unicode: true);

/// Mesma regra da API para senhas escolhidas pela pessoa.
String? validateNewPassword(String? value) {
  final password = value ?? '';
  return password.runes.length < 8 || !_letter.hasMatch(password)
      ? passwordRequirement
      : null;
}
