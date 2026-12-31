/// 全局主题：手绘便利贴（米色方格纸 + 粗墨线描边 + 粉彩便签 + 硬边阴影）
/// 对应需求文档 2.2 节、F-16 视觉风格；浅色为米色纸，深色为深棕纸。
library;

import 'package:material_ui/material_ui.dart';

import 'hand_drawn.dart';

class AppTheme {
  AppTheme._();

  /// 点缀主色（珊瑚红），用于强调文字、选中描边与游标
  static const Color accent = Color(0xFFE05B43);
  static const Color accentDark = Color(0xFFF29B7E);

  /// 波形选区左右边界条颜色：起点珊瑚红，终点叶绿，双色清晰区分
  static Color selectionStartHandle(Brightness brightness) =>
      brightness == Brightness.dark ? accentDark : accent;

  static Color selectionEndHandle(Brightness brightness) =>
      brightness == Brightness.dark
          ? const Color(0xFF9AD9AB)
          : const Color(0xFF3E8E6B);

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final ink = HandDrawn.inkOf(brightness);
    final inkSoft = HandDrawn.inkSoftOf(brightness);
    final paper = HandDrawn.paperOf(brightness);
    final card = HandDrawn.cardOf(brightness);
    final scheme = _palette(brightness);
    final noteYellow =
        isDark ? HandDrawn.darkNotes[0] : HandDrawn.noteYellow;

    final textTheme = Typography.material2021()
        .black
        .apply(
          fontFamily: HandDrawn.fontFamily,
          bodyColor: ink,
          displayColor: ink,
        )
        .copyWith(
          titleLarge: TextStyle(
            fontFamily: HandDrawn.fontFamily,
            fontSize: 22,
            height: 1.3,
            color: ink,
            letterSpacing: 0.6,
          ),
          titleMedium: TextStyle(
            fontFamily: HandDrawn.fontFamily,
            fontSize: 18,
            height: 1.3,
            color: ink,
            letterSpacing: 0.4,
          ),
          titleSmall: TextStyle(
            fontFamily: HandDrawn.fontFamily,
            fontSize: 15.5,
            height: 1.3,
            color: ink,
            letterSpacing: 0.3,
          ),
          bodyLarge: TextStyle(
            fontFamily: HandDrawn.fontFamily,
            fontSize: 16,
            height: 1.4,
            color: ink,
          ),
          bodyMedium: TextStyle(
            fontFamily: HandDrawn.fontFamily,
            fontSize: 14.5,
            height: 1.4,
            color: ink,
          ),
          bodySmall: TextStyle(
            fontFamily: HandDrawn.fontFamily,
            fontSize: 12.5,
            height: 1.35,
            color: inkSoft,
          ),
          labelLarge: TextStyle(
            fontFamily: HandDrawn.fontFamily,
            fontSize: 15,
            height: 1.25,
            color: ink,
            letterSpacing: 0.3,
          ),
          labelMedium: TextStyle(
            fontFamily: HandDrawn.fontFamily,
            fontSize: 13.5,
            height: 1.25,
            color: ink,
          ),
          labelSmall: TextStyle(
            fontFamily: HandDrawn.fontFamily,
            fontSize: 11.5,
            height: 1.25,
            color: inkSoft,
          ),
        );

    final inkBorder = BorderSide(color: ink, width: 2);
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: inkBorder,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: HandDrawn.fontFamily,
      scaffoldBackgroundColor: paper,
      canvasColor: card,
      splashColor: scheme.primary.withValues(alpha: 0.12),
      highlightColor: scheme.primary.withValues(alpha: 0.06),
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      iconTheme: IconThemeData(color: ink, size: 22),
      visualDensity: VisualDensity.standard,

      appBarTheme: AppBarThemeData(
        backgroundColor: card,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: ink, size: 24),
        actionsIconTheme: IconThemeData(color: ink, size: 24),
        titleTextStyle:
            textTheme.titleLarge?.copyWith(fontSize: 21, letterSpacing: 1.2),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: card,
        modalBackgroundColor: card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: ink.withValues(alpha: 0.45),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          side: inkBorder,
        ),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: inkBorder,
        ),
        titleTextStyle: textTheme.titleMedium?.copyWith(fontSize: 18),
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: ink),
      ),

      cardTheme: CardThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HandDrawn.radius),
          side: inkBorder,
        ),
      ),

      dividerTheme: DividerThemeData(
        color: ink.withValues(alpha: 0.22),
        thickness: 1.2,
      ),

      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: ink,
          borderRadius: BorderRadius.circular(6),
        ),
        textStyle: TextStyle(
          fontFamily: HandDrawn.fontFamily,
          color: card,
          fontSize: 12,
        ),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          backgroundColor: _stateColor(noteYellow),
          foregroundColor: _stateColor(HandDrawn.noteInk),
          overlayColor: WidgetStatePropertyAll(
            const Color(0x1A000000),
          ),
          elevation: const WidgetStatePropertyAll(0),
          shadowColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(buttonShape),
          side: WidgetStatePropertyAll(inkBorder),
          minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          ),
          textStyle: WidgetStatePropertyAll(
            textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: _stateColor(card),
          foregroundColor: _stateColor(ink),
          overlayColor: WidgetStatePropertyAll(
            scheme.primary.withValues(alpha: 0.08),
          ),
          elevation: const WidgetStatePropertyAll(0),
          shape: WidgetStatePropertyAll(buttonShape),
          side: _stateSide(ink),
          minimumSize: const WidgetStatePropertyAll(Size(0, 42)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          ),
          textStyle: WidgetStatePropertyAll(
            textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          foregroundColor: _stateColor(ink),
          overlayColor: WidgetStatePropertyAll(
            noteYellow.withValues(alpha: 0.45),
          ),
          minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          textStyle: WidgetStatePropertyAll(
            textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ),

      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          foregroundColor: _stateColor(ink),
          overlayColor: WidgetStatePropertyAll(
            scheme.primary.withValues(alpha: 0.1),
          ),
        ),
      ),

      chipTheme: ChipThemeData(
        backgroundColor: card,
        selectedColor: noteYellow,
        disabledColor: card.withValues(alpha: 0.5),
        side: BorderSide(color: ink, width: 1.6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        labelStyle: textTheme.labelLarge?.copyWith(
          color: ink,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: textTheme.labelLarge?.copyWith(
          color: HandDrawn.noteInk,
          fontWeight: FontWeight.w600,
        ),
        checkmarkColor: HandDrawn.noteInk,
        pressElevation: 0,
        elevation: 0,
      ),

      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: isDark ? const Color(0xFF28221B) : card,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(color: inkSoft),
        helperStyle: textTheme.bodySmall?.copyWith(color: inkSoft),
        suffixStyle: textTheme.bodyMedium?.copyWith(color: inkSoft),
        prefixIconColor: ink,
        suffixIconColor: ink,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: ink, width: 1.6),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: ink.withValues(alpha: 0.65), width: 1.6),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.primary, width: 2.2),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide:
              BorderSide(color: inkSoft.withValues(alpha: 0.4), width: 1.6),
        ),
      ),

      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        inactiveTrackColor: ink.withValues(alpha: 0.16),
        thumbColor: noteYellow,
        overlayColor: scheme.primary.withValues(alpha: 0.12),
        valueIndicatorColor: noteYellow,
        valueIndicatorTextStyle: textTheme.bodySmall?.copyWith(
          color: HandDrawn.noteInk,
        ),
        trackHeight: 6,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
        activeTickMarkColor: ink.withValues(alpha: 0.3),
        inactiveTickMarkColor: ink.withValues(alpha: 0.3),
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: ink.withValues(alpha: 0.12),
        circularTrackColor: ink.withValues(alpha: 0.12),
      ),

      listTileTheme: ListTileThemeData(
        iconColor: ink,
        textColor: ink,
        titleTextStyle: textTheme.titleSmall?.copyWith(color: ink),
        subtitleTextStyle: textTheme.bodySmall?.copyWith(color: inkSoft),
        leadingAndTrailingTextStyle:
            textTheme.labelSmall?.copyWith(color: inkSoft),
      ),

      checkboxTheme: CheckboxThemeData(
        side: BorderSide(color: ink, width: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.primary
              : Colors.transparent,
        ),
        checkColor: WidgetStatePropertyAll(card),
      ),

      snackBarTheme: SnackBarThemeData(
        backgroundColor: ink,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: card),
      ),

      textSelectionTheme: TextSelectionThemeData(
        cursorColor: scheme.primary,
        selectionColor: scheme.primary.withValues(alpha: 0.22),
        selectionHandleColor: scheme.primary,
      ),
    );
  }

  static ColorScheme _palette(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final ink = HandDrawn.inkOf(brightness);
    final inkSoft = HandDrawn.inkSoftOf(brightness);
    final paper = HandDrawn.paperOf(brightness);
    final card = HandDrawn.cardOf(brightness);
    if (isDark) {
      return ColorScheme(
        brightness: brightness,
        primary: accentDark,
        onPrimary: const Color(0xFF2A1B14),
        primaryContainer: const Color(0xFF5E4A24),
        onPrimaryContainer: const Color(0xFFFBE7AE),
        secondary: const Color(0xFF9BCE8A),
        onSecondary: const Color(0xFF1B2A17),
        secondaryContainer: const Color(0xFF3E5A34),
        onSecondaryContainer: const Color(0xFFD6F0C8),
        tertiary: const Color(0xFF8FC4DE),
        onTertiary: const Color(0xFF15262F),
        tertiaryContainer: const Color(0xFF2E4C5C),
        onTertiaryContainer: const Color(0xFFD3ECF7),
        error: const Color(0xFFF28B82),
        onError: const Color(0xFF3B0E0A),
        errorContainer: const Color(0xFF5C2A25),
        onErrorContainer: const Color(0xFFFBD7D2),
        surface: card,
        onSurface: ink,
        onSurfaceVariant: inkSoft,
        surfaceContainerLowest: paper,
        surfaceContainerLow: const Color(0xFF2A241E),
        surfaceContainer: card,
        surfaceContainerHigh: const Color(0xFF3A3229),
        surfaceContainerHighest: const Color(0xFF3B332A),
        outline: ink,
        outlineVariant: const Color(0xFF4B4135),
        inverseSurface: ink,
        onInverseSurface: const Color(0xFF2A241D),
        inversePrimary: accent,
        surfaceTint: Colors.transparent,
        shadow: ink,
        scrim: Colors.black,
      );
    }
    return ColorScheme(
      brightness: brightness,
      primary: accent,
      onPrimary: const Color(0xFFFFF8EE),
      primaryContainer: HandDrawn.noteYellow,
      onPrimaryContainer: HandDrawn.noteInk,
      secondary: const Color(0xFF4E8C6A),
      onSecondary: const Color(0xFFFFF8EE),
      secondaryContainer: HandDrawn.noteGreen,
      onSecondaryContainer: HandDrawn.noteInk,
      tertiary: const Color(0xFF3D7EA6),
      onTertiary: const Color(0xFFFFF8EE),
      tertiaryContainer: HandDrawn.noteBlue,
      onTertiaryContainer: HandDrawn.noteInk,
      error: const Color(0xFFC7453A),
      onError: const Color(0xFFFFF8EE),
      errorContainer: const Color(0xFFF7B6AE),
      onErrorContainer: const Color(0xFF4A1512),
      surface: card,
      onSurface: ink,
      onSurfaceVariant: inkSoft,
      surfaceContainerLowest: const Color(0xFFFFFBF2),
      surfaceContainerLow: const Color(0xFFF9F1E2),
      surfaceContainer: card,
      surfaceContainerHigh: const Color(0xFFF1E6D2),
      surfaceContainerHighest: const Color(0xFFEDE0C9),
      outline: ink,
      outlineVariant: const Color(0xFFD8C9AC),
      inverseSurface: ink,
      onInverseSurface: card,
      inversePrimary: const Color(0xFFF5B6D2),
      surfaceTint: Colors.transparent,
      shadow: ink,
      scrim: Colors.black54,
    );
  }

  static WidgetStateProperty<Color?> _stateColor(Color normal) =>
      WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return normal.withValues(alpha: 0.45);
        }
        return normal;
      });

  static WidgetStateProperty<BorderSide?> _stateSide(Color normal) =>
      WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return BorderSide(
            color: normal.withValues(alpha: 0.35),
            width: 2,
          );
        }
        return BorderSide(color: normal, width: 2);
      });
}
