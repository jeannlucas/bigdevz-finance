import 'package:flutter/material.dart';

import 'app_tokens.dart';

/// Identidade visual oficial BigDev.Z Finance.
/// Utiliza os assets PNG transparentes em `assets/brand/` com preservação de
/// proporções, variantes claras/escuras e dimensões explícitas.
class AppBrand {
  static const String fullLogoAsset = 'assets/brand/logo-bigdevz-finance.png';
  static const String fullLogoDarkAsset =
      'assets/brand/logo-bigdevz-finance-dark.png';
  static const String symbolAsset = 'assets/brand/symbol-finance.png';
  static const String symbolWhiteAsset =
      'assets/brand/symbol-finance-white.png';

  /// Razão de aspecto original de `logo-bigdevz-finance.png` (1055x358).
  static const double fullLogoAspectRatio = 1055 / 358;

  /// Cor teal oficial do símbolo e da palavra FINANCE na marca.
  static const Color brandTeal = Color(0xFF177864);

  /// Variante clara do teal, para leitura sobre fundos escuros.
  static const Color brandTealOnDark = Color(0xFF34C3A3);

  static Color tealFor(Brightness brightness) =>
      brightness == Brightness.dark ? brandTealOnDark : brandTeal;
}

/// Símbolo isolado oficial do BigDev.Z Finance com fundo transparente real.
class BrandSymbol extends StatelessWidget {
  const BrandSymbol({
    super.key,
    this.size = 24,
    this.padding = 0,
    this.borderRadius,
    this.opacity = 1.0,
    this.showBorder = false,
    this.monochromeWhite = false,
  });

  final double size;
  final double padding;
  final double? borderRadius;
  final double opacity;
  final bool showBorder;
  final bool monochromeWhite;

  @override
  Widget build(BuildContext context) {
    final innerSize = (size - padding * 2).clamp(8.0, size);
    final onDark = Theme.of(context).brightness == Brightness.dark;
    final tinted = onDark && !monochromeWhite;

    Widget symbol = SizedBox(
      width: size,
      height: size,
      child: Padding(
        padding: EdgeInsets.all(padding),
        child: Image.asset(
          monochromeWhite || tinted
              ? AppBrand.symbolWhiteAsset
              : AppBrand.symbolAsset,
          color: tinted ? AppBrand.brandTealOnDark : null,
          width: innerSize,
          height: innerSize,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          semanticLabel: 'Símbolo BigDev.Z Finance',
        ),
      ),
    );

    if (opacity < 1.0) {
      symbol = Opacity(opacity: opacity, child: symbol);
    }

    return symbol;
  }
}

/// Logo horizontal completa oficial (`BIGDEV.Z FINANCE`) com fundo transparente
/// e seleção automática entre variante clara e escura.
class BrandFullLogo extends StatelessWidget {
  const BrandFullLogo({
    super.key,
    this.height = 44,
    this.horizontalPadding = 0,
    this.verticalPadding = 0,
    this.borderRadius = AppTokens.r12,
    this.showBorder = false,
    this.darkBackground,
  });

  final double height;
  final double horizontalPadding;
  final double verticalPadding;
  final double borderRadius;
  final bool showBorder;
  final bool? darkBackground;

  @override
  Widget build(BuildContext context) {
    final useDark =
        darkBackground ?? (Theme.of(context).brightness == Brightness.dark);
    final imageWidth = height * AppBrand.fullLogoAspectRatio;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPadding,
        vertical: verticalPadding,
      ),
      child: Image.asset(
        useDark ? AppBrand.fullLogoDarkAsset : AppBrand.fullLogoAsset,
        width: imageWidth,
        height: height,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        semanticLabel: 'BigDev.Z Finance',
      ),
    );
  }
}

/// Cabeçalho da marca para AppBar/TopBar (compacto) ou áreas expandidas.
/// Otimizado para caber confortavelmente na AppBar sem competir com o seletor PF/PJ.
class BrandHeader extends StatelessWidget {
  const BrandHeader({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (!compact) {
      return const BrandFullLogo(height: 40, showBorder: true);
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryTextColor = isDark ? Colors.white : AppTokens.brandText;
    final secondaryTextColor = isDark
        ? const Color(0xFF94A3B8)
        : AppBrand.brandTeal;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const BrandSymbol(size: 32, padding: 3, borderRadius: AppTokens.r8),
        const SizedBox(width: 8),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'BigDev',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: primaryTextColor,
                    letterSpacing: -0.4,
                    height: 1.1,
                  ),
                ),
                Text(
                  '.Z',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: AppBrand.tealFor(Theme.of(context).brightness),
                    letterSpacing: -0.4,
                    height: 1.1,
                  ),
                ),
              ],
            ),
            Text(
              'FINANCE',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
                color: secondaryTextColor,
                letterSpacing: 1.6,
                height: 1.0,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Marca-d'água decorativa para cartões financeiros usando o símbolo
/// monocromático branco transparente com baixa opacidade.
class BrandWatermark extends StatelessWidget {
  const BrandWatermark({
    super.key,
    this.size = 140,
    this.opacity = 0.03,
    this.color = Colors.white,
  });

  final double size;
  final double opacity;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: -size * 0.14,
      bottom: -size * 0.14,
      child: IgnorePointer(
        child: Opacity(
          opacity: opacity.clamp(0.02, 0.05),
          child: Image.asset(
            AppBrand.symbolWhiteAsset,
            width: size,
            height: size,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            excludeFromSemantics: true,
          ),
        ),
      ),
    );
  }
}

/// Assinatura da marca no rodapé do cartão financeiro.
class CardBrandSignature extends StatelessWidget {
  const CardBrandSignature({super.key, this.color = Colors.white70});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const BrandSymbol(
          size: 16,
          padding: 0,
          opacity: 0.85,
          monochromeWhite: true,
        ),
        const SizedBox(width: 6),
        Text(
          'BIGDEV.Z',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.0,
            color: color,
          ),
        ),
      ],
    );
  }
}
