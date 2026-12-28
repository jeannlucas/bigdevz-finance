import 'package:flutter/material.dart';

/// Informações visuais e semânticas padronizadas de um ícone de categoria financeira.
class CategoryIconInfo {
  const CategoryIconInfo({
    required this.id,
    required this.label,
    required this.iconData,
    required this.defaultColorHex,
    this.keywords = const [],
  });

  /// Identificador estável persistido na API (ex.: 'home', 'bolt')
  final String id;

  /// Nome amigável de exibição em português
  final String label;

  /// Ícone Material nativo do SDK Flutter
  final IconData iconData;

  /// Cor padrão sugerida em formato hexadecimal ('#RRGGBB')
  final String defaultColorHex;

  /// Palavras, sem acento e em minúsculas, que indicam este ícone pelo nome da
  /// categoria. As de até 4 letras só valem como palavra inteira.
  final List<String> keywords;

  Color get defaultColor => CategoryStyleCatalog.colorFromHex(defaultColorHex);
}

/// Catálogo centralizado de identidades visuais de categorias financeiras (ícones e cores).
/// Garante que cadastro, lista, extrato, filtros e relatórios usem exatamente a mesma identidade.
class CategoryStyleCatalog {
  CategoryStyleCatalog._();

  static const List<CategoryIconInfo> icons = [
    // 1. Moradia — casa em azul
    CategoryIconInfo(
      id: 'home',
      label: 'Moradia',
      iconData: Icons.home,
      defaultColorHex: '#1E5BB8',
      keywords: [
        'casa',
        'moradia',
        'aluguel',
        'condominio',
        'residencia',
        'imovel',
      ],
    ),
    // 2. Energia — raio em âmbar
    CategoryIconInfo(
      id: 'bolt',
      label: 'Energia elétrica',
      iconData: Icons.bolt,
      defaultColorHex: '#D97706',
      keywords: ['energia', 'luz', 'eletricidade'],
    ),
    // 3. Água — gota em ciano
    CategoryIconInfo(
      id: 'water_drop',
      label: 'Água e saneamento',
      iconData: Icons.water_drop,
      defaultColorHex: '#06B6D4',
      keywords: ['agua', 'saneamento', 'esgoto'],
    ),
    // 4. Mercado — carrinho em verde
    CategoryIconInfo(
      id: 'shopping_cart',
      label: 'Mercado e compras',
      iconData: Icons.shopping_cart,
      defaultColorHex: '#10B981',
      keywords: ['supermercado', 'mercado', 'compras', 'feira', 'hortifruti'],
    ),
    // 5. Alimentação fora de casa — talheres em laranja
    CategoryIconInfo(
      id: 'restaurant',
      label: 'Alimentação fora de casa',
      iconData: Icons.restaurant,
      defaultColorHex: '#EA580C',
      keywords: [
        'alimentacao',
        'refeicao',
        'restaurante',
        'almoco',
        'jantar',
        'comida',
      ],
    ),
    // 6. Transporte — veículo em índigo
    CategoryIconInfo(
      id: 'directions_car',
      label: 'Transporte e veículos',
      iconData: Icons.directions_car,
      defaultColorHex: '#4F46E5',
      keywords: ['veiculo', 'carro', 'transporte', 'automovel'],
    ),
    // 7. Saúde — símbolo médico em turquesa
    CategoryIconInfo(
      id: 'medical_services',
      label: 'Saúde e cuidados',
      iconData: Icons.medical_services,
      defaultColorHex: '#0D9488',
      keywords: [
        'saude',
        'medico',
        'consulta',
        'plano de saude',
        'clinica',
        'exame',
      ],
    ),
    // 8. Folha de pagamento — pessoas em violeta
    CategoryIconInfo(
      id: 'groups',
      label: 'Folha de pagamento e equipe',
      iconData: Icons.groups,
      defaultColorHex: '#7C3AED',
      keywords: ['folha', 'equipe', 'funcionario', 'pro labore', 'colaborador'],
    ),
    // 9. Tributos — documento em ocre
    CategoryIconInfo(
      id: 'description',
      label: 'Tributos e impostos',
      iconData: Icons.description,
      defaultColorHex: '#B45309',
      keywords: [
        'imposto',
        'tributo',
        'taxa',
        'documento',
        'documentacao',
        'iptu',
        'ipva',
        'iof',
        'das',
        'mei',
        'irpf',
        'inss',
        'multa',
      ],
    ),
    // 10. Software e assinaturas — monitor em azul-petróleo
    CategoryIconInfo(
      id: 'computer',
      label: 'Software e assinaturas',
      iconData: Icons.computer,
      defaultColorHex: '#0891B2',
      keywords: [
        'software',
        'informatica',
        'computador',
        'tecnologia',
        'infraestrutura de ti',
        'sistema',
        'licenca',
        'erp',
        'saas',
      ],
    ),
    // Ícones complementares essenciais
    CategoryIconInfo(
      id: 'work',
      label: 'Trabalho e serviços',
      iconData: Icons.work,
      defaultColorHex: '#2563EB',
      keywords: ['servico', 'trabalho', 'freela', 'consultoria'],
    ),
    CategoryIconInfo(
      id: 'trending_up',
      label: 'Investimentos',
      iconData: Icons.trending_up,
      defaultColorHex: '#059669',
      keywords: ['investimento', 'rendimento', 'dividendo', 'aplicacao'],
    ),
    CategoryIconInfo(
      id: 'savings',
      label: 'Poupança e reservas',
      iconData: Icons.savings,
      defaultColorHex: '#10B981',
      keywords: ['poupanca', 'reserva', 'cofrinho', 'economia'],
    ),
    CategoryIconInfo(
      id: 'credit_card',
      label: 'Cartão de crédito',
      iconData: Icons.credit_card,
      defaultColorHex: '#6366F1',
      keywords: ['cartao', 'cartoes', 'fatura cartao'],
    ),
    CategoryIconInfo(
      id: 'school',
      label: 'Educação e cursos',
      iconData: Icons.school,
      defaultColorHex: '#8B5CF6',
      keywords: [
        'educacao',
        'escola',
        'curso',
        'faculdade',
        'mensalidade escolar',
        'estudo',
      ],
    ),
    CategoryIconInfo(
      id: 'pets',
      label: 'Animais de estimação',
      iconData: Icons.pets,
      defaultColorHex: '#F59E0B',
      keywords: [
        'pet',
        'animal',
        'animais',
        'cachorro',
        'gato',
        'veterinario',
        'racao',
      ],
    ),
    CategoryIconInfo(
      id: 'local_gas_station',
      label: 'Combustível',
      iconData: Icons.local_gas_station,
      defaultColorHex: '#EF4444',
      keywords: [
        'combustivel',
        'abastecimento',
        'gasolina',
        'etanol',
        'diesel',
        'posto',
      ],
    ),
    CategoryIconInfo(
      id: 'fitness_center',
      label: 'Academia e esportes',
      iconData: Icons.fitness_center,
      defaultColorHex: '#EC4899',
      keywords: ['academia', 'esporte', 'treino', 'personal'],
    ),
    CategoryIconInfo(
      id: 'receipt',
      label: 'Contas e faturas',
      iconData: Icons.receipt,
      defaultColorHex: '#64748B',
      keywords: ['conta', 'contas', 'fatura', 'boleto'],
    ),
    CategoryIconInfo(
      id: 'attach_money',
      label: 'Dinheiro',
      iconData: Icons.attach_money,
      defaultColorHex: '#15803D',
      keywords: ['dinheiro', 'saque', 'troco'],
    ),
    CategoryIconInfo(
      id: 'payments',
      label: 'Salário e remuneração',
      iconData: Icons.payments,
      defaultColorHex: '#15803D',
      keywords: [
        'salario',
        'remuneracao',
        'ordenado',
        'pagamento',
        'decimo terceiro',
        'ferias',
      ],
    ),
    CategoryIconInfo(
      id: 'monetization_on',
      label: 'Comissões e bônus',
      iconData: Icons.monetization_on,
      defaultColorHex: '#CA8A04',
      keywords: ['comissao', 'comissoes', 'bonus', 'premio', 'extra'],
    ),
    CategoryIconInfo(
      id: 'sell',
      label: 'Vendas',
      iconData: Icons.sell,
      defaultColorHex: '#16A34A',
      keywords: ['venda', 'vendas'],
    ),
    CategoryIconInfo(
      id: 'storefront',
      label: 'Loja e comércio',
      iconData: Icons.storefront,
      defaultColorHex: '#0F766E',
      keywords: ['loja', 'comercio', 'marketplace'],
    ),
    CategoryIconInfo(
      id: 'account_balance',
      label: 'Bancos',
      iconData: Icons.account_balance,
      defaultColorHex: '#1E40AF',
      keywords: [
        'banco',
        'bank',
        'sicredi',
        'sicoob',
        'nubank',
        'itau',
        'bradesco',
        'santander',
        'caixa',
        'inter',
        'mercado pago',
        'picpay',
        'pagbank',
        'wise',
        'neon',
        'stone',
        'btg',
      ],
    ),
    CategoryIconInfo(
      id: 'account_balance_wallet',
      label: 'Carteira e finanças',
      iconData: Icons.account_balance_wallet,
      defaultColorHex: '#4338CA',
      keywords: ['financeiro', 'financeira', 'carteira', 'pix'],
    ),
    CategoryIconInfo(
      id: 'request_quote',
      label: 'Empréstimos e financiamentos',
      iconData: Icons.request_quote,
      defaultColorHex: '#9A3412',
      keywords: [
        'emprestimo',
        'financiamento',
        'consorcio',
        'divida',
        'parcelamento',
      ],
    ),
    CategoryIconInfo(
      id: 'percent',
      label: 'Juros e descontos',
      iconData: Icons.percent,
      defaultColorHex: '#DC2626',
      keywords: ['juros', 'desconto', 'encargo', 'mora'],
    ),
    CategoryIconInfo(
      id: 'receipt_long',
      label: 'Tarifas e recibos',
      iconData: Icons.receipt_long,
      defaultColorHex: '#64748B',
      keywords: ['tarifa', 'anuidade', 'recibo'],
    ),
    CategoryIconInfo(
      id: 'currency_exchange',
      label: 'Câmbio e moedas',
      iconData: Icons.currency_exchange,
      defaultColorHex: '#0E7490',
      keywords: ['cambio', 'moeda', 'dolar', 'euro', 'remessa'],
    ),
    CategoryIconInfo(
      id: 'replay',
      label: 'Estornos e devoluções',
      iconData: Icons.replay,
      defaultColorHex: '#0284C7',
      keywords: [
        'estorno',
        'devolucao',
        'devolucoes',
        'reembolso',
        'cashback',
        'ressarcimento',
      ],
    ),
    CategoryIconInfo(
      id: 'swap_horiz',
      label: 'Transferências',
      iconData: Icons.swap_horiz,
      defaultColorHex: '#475569',
      keywords: ['transferencia'],
    ),
    CategoryIconInfo(
      id: 'card_giftcard',
      label: 'Benefícios e presentes',
      iconData: Icons.card_giftcard,
      defaultColorHex: '#DB2777',
      keywords: ['beneficio', 'presente', 'vale', 'brinde', 'gift'],
    ),
    CategoryIconInfo(
      id: 'lunch_dining',
      label: 'Vale alimentação e refeição',
      iconData: Icons.lunch_dining,
      defaultColorHex: '#C2410C',
      keywords: ['vale alimentacao', 'vale refeicao'],
    ),
    CategoryIconInfo(
      id: 'handshake',
      label: 'Terceiros e acordos',
      iconData: Icons.handshake,
      defaultColorHex: '#6D28D9',
      keywords: ['terceiro', 'terceiros', 'acordo', 'parceria', 'socio'],
    ),
    CategoryIconInfo(
      id: 'fastfood',
      label: 'Lanches e delivery',
      iconData: Icons.fastfood,
      defaultColorHex: '#F97316',
      keywords: [
        'lanche',
        'lanchonete',
        'delivery',
        'ifood',
        'hamburguer',
        'pizza',
      ],
    ),
    CategoryIconInfo(
      id: 'icecream',
      label: 'Sorvetes e doces',
      iconData: Icons.icecream,
      defaultColorHex: '#EC4899',
      keywords: ['sorvete', 'doce', 'sobremesa', 'confeitaria'],
    ),
    CategoryIconInfo(
      id: 'local_cafe',
      label: 'Café e padaria',
      iconData: Icons.local_cafe,
      defaultColorHex: '#92400E',
      keywords: ['cafe', 'cafeteria', 'padaria', 'pao'],
    ),
    CategoryIconInfo(
      id: 'local_bar',
      label: 'Bebidas e bares',
      iconData: Icons.local_bar,
      defaultColorHex: '#9333EA',
      keywords: ['bebida', 'bar', 'cerveja', 'vinho', 'adega'],
    ),
    CategoryIconInfo(
      id: 'smoking_rooms',
      label: 'Tabacaria',
      iconData: Icons.smoking_rooms,
      defaultColorHex: '#78716C',
      keywords: ['tabacaria', 'cigarro', 'tabaco', 'narguile'],
    ),
    CategoryIconInfo(
      id: 'wifi',
      label: 'Internet',
      iconData: Icons.wifi,
      defaultColorHex: '#2563EB',
      keywords: ['internet', 'wifi', 'banda larga', 'fibra'],
    ),
    CategoryIconInfo(
      id: 'smartphone',
      label: 'Celular e telefone',
      iconData: Icons.smartphone,
      defaultColorHex: '#0369A1',
      keywords: ['celular', 'telefone', 'telefonia', 'recarga', 'smartphone'],
    ),
    CategoryIconInfo(
      id: 'tv',
      label: 'TV e streaming',
      iconData: Icons.tv,
      defaultColorHex: '#BE123C',
      keywords: [
        'tv',
        'televisao',
        'streaming',
        'netflix',
        'prime video',
        'disney',
      ],
    ),
    CategoryIconInfo(
      id: 'autorenew',
      label: 'Assinaturas e mensalidades',
      iconData: Icons.autorenew,
      defaultColorHex: '#0891B2',
      keywords: ['assinatura', 'mensalidade', 'recorrencia', 'plano'],
    ),
    CategoryIconInfo(
      id: 'local_fire_department',
      label: 'Gás',
      iconData: Icons.local_fire_department,
      defaultColorHex: '#EA580C',
      keywords: ['gas', 'botijao'],
    ),
    CategoryIconInfo(
      id: 'construction',
      label: 'Construção e obras',
      iconData: Icons.construction,
      defaultColorHex: '#B45309',
      keywords: [
        'construcao',
        'obra',
        'reforma',
        'material de construcao',
        'pedreiro',
      ],
    ),
    CategoryIconInfo(
      id: 'build',
      label: 'Manutenção e consertos',
      iconData: Icons.build,
      defaultColorHex: '#57534E',
      keywords: [
        'manutencao',
        'conserto',
        'reparo',
        'oficina',
        'mecanico',
        'revisao',
      ],
    ),
    CategoryIconInfo(
      id: 'chair',
      label: 'Móveis e decoração',
      iconData: Icons.chair,
      defaultColorHex: '#A16207',
      keywords: ['movel', 'moveis', 'decoracao', 'eletrodomestico'],
    ),
    CategoryIconInfo(
      id: 'cleaning_services',
      label: 'Limpeza',
      iconData: Icons.cleaning_services,
      defaultColorHex: '#0D9488',
      keywords: ['limpeza', 'faxina', 'diarista', 'lavanderia'],
    ),
    CategoryIconInfo(
      id: 'yard',
      label: 'Jardim e plantas',
      iconData: Icons.yard,
      defaultColorHex: '#4D7C0F',
      keywords: ['jardim', 'planta', 'flores', 'paisagismo'],
    ),
    CategoryIconInfo(
      id: 'child_care',
      label: 'Filhos',
      iconData: Icons.child_care,
      defaultColorHex: '#8B5CF6',
      keywords: [
        'filho',
        'filhos',
        'filha',
        'crianca',
        'bebe',
        'creche',
        'baba',
        'pensao',
      ],
    ),
    CategoryIconInfo(
      id: 'toys',
      label: 'Brinquedos',
      iconData: Icons.toys,
      defaultColorHex: '#DB2777',
      keywords: ['brinquedo'],
    ),
    CategoryIconInfo(
      id: 'person',
      label: 'Despesas pessoais',
      iconData: Icons.person,
      defaultColorHex: '#6366F1',
      keywords: ['pessoal', 'pessoais'],
    ),
    CategoryIconInfo(
      id: 'family_restroom',
      label: 'Família',
      iconData: Icons.family_restroom,
      defaultColorHex: '#7C3AED',
      keywords: ['familia', 'familiar', 'pais'],
    ),
    CategoryIconInfo(
      id: 'checkroom',
      label: 'Roupas e calçados',
      iconData: Icons.checkroom,
      defaultColorHex: '#C026D3',
      keywords: ['vestuario', 'roupa', 'calcado', 'sapato', 'moda'],
    ),
    CategoryIconInfo(
      id: 'content_cut',
      label: 'Beleza e cabelo',
      iconData: Icons.content_cut,
      defaultColorHex: '#E11D48',
      keywords: [
        'beleza',
        'cabelo',
        'barbearia',
        'barbeiro',
        'salao',
        'estetica',
        'cosmetico',
        'manicure',
      ],
    ),
    CategoryIconInfo(
      id: 'spa',
      label: 'Bem-estar',
      iconData: Icons.spa,
      defaultColorHex: '#0F766E',
      keywords: ['spa', 'bem estar', 'massagem', 'terapia'],
    ),
    CategoryIconInfo(
      id: 'local_pharmacy',
      label: 'Farmácia',
      iconData: Icons.local_pharmacy,
      defaultColorHex: '#DC2626',
      keywords: ['farmacia', 'medicamento', 'remedio', 'drogaria'],
    ),
    CategoryIconInfo(
      id: 'health_and_safety',
      label: 'Plano de saúde',
      iconData: Icons.health_and_safety,
      defaultColorHex: '#0D9488',
      keywords: ['convenio', 'plano medico'],
    ),
    CategoryIconInfo(
      id: 'psychology',
      label: 'Psicologia',
      iconData: Icons.psychology,
      defaultColorHex: '#7E22CE',
      keywords: ['psicologo', 'psicologia', 'psicoterapia'],
    ),
    CategoryIconInfo(
      id: 'shield',
      label: 'Seguros',
      iconData: Icons.shield,
      defaultColorHex: '#1D4ED8',
      keywords: ['seguro', 'seguros', 'seguradora', 'protecao'],
    ),
    CategoryIconInfo(
      id: 'toll',
      label: 'Pedágio',
      iconData: Icons.toll,
      defaultColorHex: '#CA8A04',
      keywords: ['pedagio', 'sem parar'],
    ),
    CategoryIconInfo(
      id: 'local_parking',
      label: 'Estacionamento',
      iconData: Icons.local_parking,
      defaultColorHex: '#1D4ED8',
      keywords: ['estacionamento', 'garagem', 'zona azul'],
    ),
    CategoryIconInfo(
      id: 'local_taxi',
      label: 'Táxi e aplicativo',
      iconData: Icons.local_taxi,
      defaultColorHex: '#CA8A04',
      keywords: ['taxi', 'uber', '99', 'corrida'],
    ),
    CategoryIconInfo(
      id: 'directions_bus',
      label: 'Transporte público',
      iconData: Icons.directions_bus,
      defaultColorHex: '#0369A1',
      keywords: ['onibus', 'metro', 'trem', 'passagem', 'transporte publico'],
    ),
    CategoryIconInfo(
      id: 'two_wheeler',
      label: 'Moto',
      iconData: Icons.two_wheeler,
      defaultColorHex: '#B91C1C',
      keywords: ['moto', 'motocicleta'],
    ),
    CategoryIconInfo(
      id: 'flight',
      label: 'Viagens',
      iconData: Icons.flight,
      defaultColorHex: '#0284C7',
      keywords: ['viagem', 'viagens', 'passagem aerea', 'turismo', 'aereo'],
    ),
    CategoryIconInfo(
      id: 'hotel',
      label: 'Hotel e hospedagem',
      iconData: Icons.hotel,
      defaultColorHex: '#4338CA',
      keywords: ['hotel', 'hospedagem', 'airbnb', 'pousada'],
    ),
    CategoryIconInfo(
      id: 'beach_access',
      label: 'Férias e passeios',
      iconData: Icons.beach_access,
      defaultColorHex: '#0891B2',
      keywords: ['praia', 'passeio'],
    ),
    CategoryIconInfo(
      id: 'local_activity',
      label: 'Lazer e eventos',
      iconData: Icons.local_activity,
      defaultColorHex: '#C026D3',
      keywords: ['lazer', 'evento', 'ingresso', 'show', 'entretenimento'],
    ),
    CategoryIconInfo(
      id: 'movie',
      label: 'Cinema',
      iconData: Icons.movie,
      defaultColorHex: '#BE185D',
      keywords: ['cinema', 'filme', 'teatro'],
    ),
    CategoryIconInfo(
      id: 'sports_esports',
      label: 'Jogos',
      iconData: Icons.sports_esports,
      defaultColorHex: '#6D28D9',
      keywords: [
        'jogo',
        'jogos',
        'game',
        'videogame',
        'playstation',
        'xbox',
        'steam',
      ],
    ),
    CategoryIconInfo(
      id: 'sports_soccer',
      label: 'Futebol e esportes',
      iconData: Icons.sports_soccer,
      defaultColorHex: '#15803D',
      keywords: ['futebol', 'volei', 'basquete', 'quadra', 'campeonato'],
    ),
    CategoryIconInfo(
      id: 'music_note',
      label: 'Música',
      iconData: Icons.music_note,
      defaultColorHex: '#BE185D',
      keywords: ['musica', 'spotify', 'instrumento'],
    ),
    CategoryIconInfo(
      id: 'menu_book',
      label: 'Livros e materiais',
      iconData: Icons.menu_book,
      defaultColorHex: '#92400E',
      keywords: ['livro', 'livraria', 'papelaria', 'material escolar'],
    ),
    CategoryIconInfo(
      id: 'volunteer_activism',
      label: 'Doações e dízimo',
      iconData: Icons.volunteer_activism,
      defaultColorHex: '#E11D48',
      keywords: ['doacao', 'doacoes', 'dizimo', 'oferta', 'igreja', 'caridade'],
    ),
    CategoryIconInfo(
      id: 'celebration',
      label: 'Festas',
      iconData: Icons.celebration,
      defaultColorHex: '#DB2777',
      keywords: ['festa', 'aniversario', 'casamento', 'natal'],
    ),
    CategoryIconInfo(
      id: 'dns',
      label: 'Servidores e hospedagem',
      iconData: Icons.dns,
      defaultColorHex: '#0F766E',
      keywords: [
        'servidor',
        'servidores',
        'hospedagem e servidor',
        'datacenter',
        'vps',
      ],
    ),
    CategoryIconInfo(
      id: 'cloud',
      label: 'Nuvem',
      iconData: Icons.cloud,
      defaultColorHex: '#0284C7',
      keywords: ['nuvem', 'cloud', 'infraestrutura'],
    ),
    CategoryIconInfo(
      id: 'language',
      label: 'Domínios e sites',
      iconData: Icons.language,
      defaultColorHex: '#2563EB',
      keywords: ['dominio', 'dominios', 'site', 'website'],
    ),
    CategoryIconInfo(
      id: 'code',
      label: 'Projetos e desenvolvimento',
      iconData: Icons.code,
      defaultColorHex: '#7C3AED',
      keywords: ['projeto', 'desenvolvimento', 'programacao'],
    ),
    CategoryIconInfo(
      id: 'campaign',
      label: 'Marketing e anúncios',
      iconData: Icons.campaign,
      defaultColorHex: '#C026D3',
      keywords: [
        'marketing',
        'anuncio',
        'publicidade',
        'propaganda',
        'divulgacao',
        'trafego',
      ],
    ),
    CategoryIconInfo(
      id: 'palette',
      label: 'Design e arte',
      iconData: Icons.palette,
      defaultColorHex: '#DB2777',
      keywords: ['design', 'arte', 'identidade visual'],
    ),
    CategoryIconInfo(
      id: 'devices',
      label: 'Equipamentos',
      iconData: Icons.devices,
      defaultColorHex: '#475569',
      keywords: ['equipamento', 'eletronico', 'periferico', 'hardware'],
    ),
    CategoryIconInfo(
      id: 'local_shipping',
      label: 'Fornecedores e frete',
      iconData: Icons.local_shipping,
      defaultColorHex: '#B45309',
      keywords: ['fornecedor', 'frete', 'entrega', 'logistica', 'correios'],
    ),
    CategoryIconInfo(
      id: 'inventory_2',
      label: 'Estoque e produtos',
      iconData: Icons.inventory_2,
      defaultColorHex: '#A16207',
      keywords: ['estoque', 'produto', 'mercadoria', 'insumo', 'embalagem'],
    ),
    CategoryIconInfo(
      id: 'business_center',
      label: 'Escritório',
      iconData: Icons.business_center,
      defaultColorHex: '#1E40AF',
      keywords: ['escritorio', 'coworking', 'material de escritorio'],
    ),
    CategoryIconInfo(
      id: 'gavel',
      label: 'Jurídico',
      iconData: Icons.gavel,
      defaultColorHex: '#57534E',
      keywords: ['juridico', 'advogado', 'advocacia', 'cartorio', 'processo'],
    ),
    CategoryIconInfo(
      id: 'calculate',
      label: 'Contabilidade',
      iconData: Icons.calculate,
      defaultColorHex: '#0369A1',
      keywords: ['contabilidade', 'contador'],
    ),
    CategoryIconInfo(
      id: 'group',
      label: 'Pessoas',
      iconData: Icons.group,
      defaultColorHex: '#7C3AED',
      keywords: ['pessoas', 'cliente', 'clientes'],
    ),
    CategoryIconInfo(
      id: 'add_circle',
      label: 'Outras entradas',
      iconData: Icons.add_circle,
      defaultColorHex: '#00897B',
      keywords: ['outras receitas', 'outras entradas'],
    ),
    CategoryIconInfo(
      id: 'more_horiz',
      label: 'Outras saídas',
      iconData: Icons.more_horiz,
      defaultColorHex: '#64748B',
      keywords: ['outras despesas', 'outros', 'outras', 'diversos'],
    ),
    CategoryIconInfo(
      id: 'category',
      label: 'Outros / Geral',
      iconData: Icons.category,
      defaultColorHex: '#475569',
    ),
  ];

  /// Cores predefinidas para personalização na paleta.
  static const List<String> presetColors = [
    '#1E5BB8', // Azul Moradia
    '#D97706', // Âmbar Energia
    '#06B6D4', // Ciano Água
    '#10B981', // Verde Mercado
    '#EA580C', // Laranja Restaurante
    '#4F46E5', // Índigo Transporte
    '#0D9488', // Turquesa Saúde
    '#7C3AED', // Violeta Folha
    '#B45309', // Ocre Tributos
    '#0891B2', // Azul-petróleo Software
    '#EF4444', // Vermelho vivo
    '#EC4899', // Rosa
    '#64748B', // Ardósia
  ];

  /// Encontra o ícone pelo identificador estável, com fallback seguro para desconhecidos.
  static IconData getIcon(String? iconId) {
    if (iconId == null || iconId.isEmpty) return Icons.category;
    for (final info in icons) {
      if (info.id == iconId) return info.iconData;
    }
    return Icons.category;
  }

  /// Retorna a informação completa do ícone ou fallback.
  static CategoryIconInfo getIconInfo(String? iconId) {
    if (iconId != null) {
      for (final info in icons) {
        if (info.id == iconId) return info;
      }
    }
    return icons.last; // 'category'
  }

  static String _normalize(String text) {
    const accents = {
      'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', //
      'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
      'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
      'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
      'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ç': 'c',
    };
    return text
        .toLowerCase()
        .split('')
        .map((char) => accents[char] ?? char)
        .join()
        .replaceAll(RegExp('[^a-z0-9]+'), ' ')
        .trim();
  }

  static const _genericIcons = {'add_circle', 'more_horiz'};

  /// Sugere o ícone pelo nome da categoria, ou nulo quando nada combina.
  /// Vale a primeira palavra reconhecida; no empate, a expressão mais longa.
  static CategoryIconInfo? suggestForName(String name) {
    // "Outras despesas do carro" fala do carro: "outras" só vale sozinha.
    return _match(name, generic: false) ?? _match(name, generic: true);
  }

  static CategoryIconInfo? _match(String name, {required bool generic}) {
    final text = ' ${_normalize(name)} ';
    CategoryIconInfo? best;
    var bestIndex = text.length;
    var bestLength = 0;
    for (final info in icons) {
      if (_genericIcons.contains(info.id) != generic) continue;
      for (final keyword in info.keywords) {
        final index = text.indexOf(
          keyword.length <= 4 ? ' $keyword ' : ' $keyword',
        );
        if (index < 0) continue;
        if (index < bestIndex ||
            (index == bestIndex && keyword.length > bestLength)) {
          best = info;
          bestIndex = index;
          bestLength = keyword.length;
        }
      }
    }
    return best;
  }

  /// Ícones cujo nome ou palavra-chave combina com a busca.
  static List<CategoryIconInfo> search(String query) {
    final text = _normalize(query);
    if (text.isEmpty) return icons;
    return [
      for (final info in icons)
        if (_normalize(info.label).contains(text) ||
            info.keywords.any((keyword) => keyword.contains(text)))
          info,
    ];
  }

  /// Retorna a cor padrão associada a um identificador de ícone.
  static String getDefaultColorHex(String? iconId, {String? type}) {
    if (iconId != null) {
      for (final info in icons) {
        if (info.id == iconId) return info.defaultColorHex;
      }
    }
    return type == 'income' ? '#0F8A5F' : '#1E5BB8';
  }

  /// Converte cor hexadecimal para `Color` com fallback robusto.
  static Color colorFromHex(String? hexString, {bool isIncome = false}) {
    if (hexString == null || hexString.isEmpty) {
      return isIncome ? const Color(0xFF0F8A5F) : const Color(0xFF1E5BB8);
    }
    try {
      final hex = hexString.replaceAll('#', '').trim();
      if (hex.length == 6) {
        return Color(int.parse('FF$hex', radix: 16));
      }
      if (hex.length == 8) {
        return Color(int.parse(hex, radix: 16));
      }
    } catch (_) {}
    return isIncome ? const Color(0xFF0F8A5F) : const Color(0xFF1E5BB8);
  }

  /// Ajusta a cor para contraste ideal em fundos claros (ex.: âmbar #D97706 -> mais escuro para texto).
  static Color readableOnLight(Color color) {
    // Se a luminância for alta (ex.: âmbar claro, amarelo), escurece levemente
    if (color.computeLuminance() > 0.45) {
      return HSLColor.fromColor(color).withLightness(0.35).toColor();
    }
    return color;
  }

  /// Clareia cores escuras para o símbolo não sumir no tema escuro.
  static Color symbolColor(Color color, Brightness brightness) {
    if (brightness == Brightness.light) return readableOnLight(color);
    final hsl = HSLColor.fromColor(color);
    return hsl.lightness >= 0.68 ? color : hsl.withLightness(0.68).toColor();
  }
}
