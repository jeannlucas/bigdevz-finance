import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/text_formatters.dart';
import 'categories_repository.dart';
import 'category.dart';
import 'category_style_catalog.dart';

typedef CategoryIconChange = ({Category category, CategoryIconInfo suggested});

/// Categorias cujo nome combina com um ícone diferente do atual.
/// As padrão do sistema ficam de fora: não são editáveis.
List<CategoryIconChange> categoryIconChanges(List<Category> categories) => [
  for (final category in categories)
    if (!category.isDefault)
      if (CategoryStyleCatalog.suggestForName(category.name) case final info?)
        if (info.id != category.icon) (category: category, suggested: info),
];

/// Mostra o ícone atual e o sugerido; só troca o que ficar marcado.
/// Devolve `true` quando alguma categoria mudou.
Future<bool> showCategoryIconReview(
  BuildContext context, {
  required CategoriesRepository repository,
  required int spaceId,
  required List<CategoryIconChange> changes,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CategoryIconReview(
        repository: repository,
        spaceId: spaceId,
        changes: changes,
      ),
    ) ??
    false;

class _CategoryIconReview extends StatefulWidget {
  const _CategoryIconReview({
    required this.repository,
    required this.spaceId,
    required this.changes,
  });

  final CategoriesRepository repository;
  final int spaceId;
  final List<CategoryIconChange> changes;

  @override
  State<_CategoryIconReview> createState() => _CategoryIconReviewState();
}

class _CategoryIconReviewState extends State<_CategoryIconReview> {
  late final List<CategoryIconChange> _pending = [...widget.changes];
  late final Set<int> _selected = {
    for (final change in widget.changes) change.category.id,
  };
  bool _saving = false;
  bool _changed = false;
  String? _error;

  Future<void> _apply() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      for (final change in [..._pending]) {
        if (!_selected.contains(change.category.id)) continue;
        await widget.repository.update(
          widget.spaceId,
          change.category.id,
          icon: change.suggested.id,
          color: change.suggested.defaultColorHex,
          // A API mantém a categoria principal quando ela não é enviada.
        );
        _changed = true;
        _pending.remove(change);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is ApiException
            ? error.message
            : 'Não foi possível trocar todos os ícones. Tente de novo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget symbol(IconData icon, Color color) => Icon(
      icon,
      size: 24,
      color: CategoryStyleCatalog.symbolColor(color, theme.brightness),
    );

    return AlertDialog(
      title: const Text('Revisar ícones'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Sugestões pelo nome da categoria. Desmarque o que quiser manter.',
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final (:category, :suggested) in _pending)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _selected.contains(category.id),
                      onChanged: _saving
                          ? null
                          : (value) => setState(
                              () => value == true
                                  ? _selected.add(category.id)
                                  : _selected.remove(category.id),
                            ),
                      title: Text(toFinancialUpper(category.name)),
                      subtitle: Text(suggested.label),
                      secondary: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          symbol(category.iconData, category.colorValue),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6),
                            child: Icon(Icons.arrow_forward, size: 16),
                          ),
                          symbol(suggested.iconData, suggested.defaultColor),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(_changed),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _saving || _selected.isEmpty ? null : _apply,
          child: Text(_saving ? 'Trocando...' : 'Trocar ${_selected.length}'),
        ),
      ],
    );
  }
}
