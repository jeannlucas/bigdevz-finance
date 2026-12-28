import 'package:bigdevz_finance/features/categories/category.dart';
import 'package:bigdevz_finance/features/categories/category_icon_color_picker.dart';
import 'package:bigdevz_finance/features/categories/category_icon_review.dart';
import 'package:bigdevz_finance/features/categories/category_style_catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sugere o ícone pelo nome da categoria', () {
    const expected = {
      'ALIMENTAÇÃO': 'restaurant',
      'RESTAURANTES E LANCHONETES': 'restaurant',
      'CARTÕES DE CRÉDITO': 'credit_card',
      'CONSTRUÇÃO DA CASA': 'construction',
      'TAXAS E DOCUMENTAÇÃO': 'description',
      'DESPESAS COM FILHOS': 'child_care',
      'BRINQUEDOS E PRESENTES': 'toys',
      'DESPESAS DA CASA': 'home',
      'INTERNET': 'wifi',
      'IPTU - TERRENO': 'description',
      'SUPERMERCADO': 'shopping_cart',
      'MERCADO PAGO': 'account_balance',
      'MERCADO': 'shopping_cart',
      'DESPESAS FINANCEIRAS': 'account_balance_wallet',
      'JUROS BANCÁRIOS': 'percent',
      'TARIFAS BANCÁRIAS': 'receipt_long',
      'BEBIDAS': 'local_bar',
      'LANCHES E SORVETES': 'fastfood',
      'TABACARIA E ACESSÓRIOS': 'smoking_rooms',
      'VESTUÁRIO E ROUPAS': 'checkroom',
      'DEVOLUÇÕES': 'replay',
      'EMPRÉSTIMOS E FINANCIAMENTOS': 'request_quote',
      'C6 BANK': 'account_balance',
      'FARMÁCIA E MEDICAMENTOS': 'local_pharmacy',
      'ABASTECIMENTO': 'local_gas_station',
      'PEDÁGIO': 'toll',
      'SEGURO DO CARRO': 'shield',
      'VALE ALIMENTAÇÃO / REFEIÇÃO': 'lunch_dining',
      'VENDA DE VEÍCULOS E BENS': 'sell',
      'SALÁRIO': 'payments',
      'RENDIMENTOS FINANCEIROS': 'trending_up',
      'OUTRAS RECEITAS': 'add_circle',
      'OUTRAS DESPESAS': 'more_horiz',
      'OUTRAS DESPESAS DO CARRO': 'directions_car',
      'DOMINIOS': 'language',
      'HOSPEDAGEM E SERVIDORES': 'dns',
      'DAS-MEI': 'description',
      'PROJETOS E DESENVOLVIMENTO': 'code',
      'ESTACIONAMENTO': 'local_parking',
    };
    for (final MapEntry(key: name, value: icon) in expected.entries) {
      expect(CategoryStyleCatalog.suggestForName(name)?.id, icon, reason: name);
    }
    // Palavra curta não casa com pedaço de outra: "gas" não é "gastos".
    expect(CategoryStyleCatalog.suggestForName('GASTOS'), isNull);
  });

  test('revisão lista só o que muda e ignora categorias padrão', () {
    Category category(String name, String icon, {bool isDefault = false}) =>
        Category(
          id: 1,
          spaceId: 1,
          name: name,
          type: 'expense',
          icon: icon,
          color: '#1E5BB8',
          isDefault: isDefault,
        );
    final changes = categoryIconChanges([
      category('INTERNET', 'category'),
      category('PEDÁGIO', 'toll'),
      category('BEBIDAS', 'category', isDefault: true),
      category('XYZ', 'category'),
    ]);
    expect(changes.single.suggested.id, 'wifi');
  });

  testWidgets('busca filtra os ícones', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CategoryIconColorPicker(
              selectedIcon: 'home',
              selectedColor: '#1E5BB8',
              onIconChanged: (_) {},
              onColorChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('category-icon-search')),
      'farmácia',
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.local_pharmacy), findsOneWidget);
    expect(find.byIcon(Icons.bolt), findsNothing);
  });
}
