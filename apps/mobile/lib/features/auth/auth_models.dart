class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    this.isOwner = false,
    this.mustChangePassword = false,
  });

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
    id: json['id'] as int,
    name: json['name'] as String,
    email: json['email'] as String,
    isOwner: json['is_owner'] == true,
    mustChangePassword: json['must_change_password'] == true,
  );

  final int id;
  final String name;
  final String email;

  /// Dono do Finance: libera o acesso de outras pessoas.
  final bool isOwner;

  /// Entrou com a senha provisória e ainda precisa criar a própria.
  final bool mustChangePassword;
}

/// Espaço financeiro: PF (pessoal) ou PJ (empresa). Todo dado pertence a um.
class Space {
  const Space({
    required this.id,
    required this.kind,
    required this.name,
    this.role = 'administrador',
    this.closedUntil,
  });

  factory Space.fromJson(Map<String, dynamic> json) => Space(
    id: json['id'] as int,
    kind: json['kind'] as String,
    name: json['name'] as String,
    role: (json['role'] as String?) ?? 'administrador',
    closedUntil: json['closed_until'] as String?,
  );

  final int id;
  final String kind;
  final String name;
  final String role;
  final String? closedUntil;

  bool get isPf => kind == 'PF';
  String get label => isPf ? 'Pessoal (PF)' : 'Empresa (PJ)';

  bool get isAdmin => role == 'administrador';
  bool get isFinancial => role == 'financeiro';
  bool get isOperator => role == 'operador';
  bool get isAccountant => role == 'contador';

  bool get canCancel => isAdmin || isFinancial;
  bool get canMoveMoney => !isAccountant;
  bool get canExport => !isOperator;
}
