import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const mint = Color(0xffd5f7c5);
const forest = Color(0xff104e3c);
const mapDestination = Color(0xff944216);
const mapDemand = Color(0xff2d6a4f);
const onBrand = Colors.white;

// Forest and mint remain paired on fixed brand panels and map badges.
// On adaptive surfaces use the semantic scheme, never the fixed pair.
extension LoopColors on BuildContext {
  ColorScheme get palette => Theme.of(this).colorScheme;
  Color get accent => palette.primary;
  Color get subdued => palette.onSurfaceVariant;
  Color get soft => palette.primaryContainer;
  Color get caution => palette.tertiary;
  Color get cautionSurface => palette.tertiaryContainer;
}

ThemeData loopTheme([Brightness brightness = Brightness.light]) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: forest,
    brightness: brightness,
    primary: dark ? const Color(0xff90e3bd) : forest,
    onPrimary: dark ? const Color(0xff073728) : Colors.white,
    primaryContainer: dark ? const Color(0xff193f33) : const Color(0xffe2f4ea),
    onPrimaryContainer: dark ? mint : forest,
    secondaryContainer: dark
        ? const Color(0xff245341)
        : const Color(0xffccefdc),
    onSecondaryContainer: dark ? mint : forest,
    tertiary: dark ? const Color(0xffffbf83) : const Color(0xff944216),
    tertiaryContainer: dark ? const Color(0xff4b321e) : const Color(0xfffff2da),
    surface: dark ? const Color(0xff17241f) : Colors.white,
    onSurface: dark ? const Color(0xffecf5f0) : const Color(0xff203f34),
    onSurfaceVariant: dark ? const Color(0xffbfd1c8) : const Color(0xff425e54),
    outline: dark ? const Color(0xff819d90) : const Color(0xff718d7e),
    outlineVariant: dark ? const Color(0xff40574c) : const Color(0xffd9e5df),
  );
  final border = BorderSide(color: scheme.outline);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark
        ? const Color(0xff0e1915)
        : const Color(0xfff3f7f5),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.primary,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: dark ? scheme.primaryContainer : forest,
      contentTextStyle: const TextStyle(color: Colors.white),
      actionTextColor: mint,
    ),
    chipTheme: ChipThemeData(
      selectedColor: scheme.secondaryContainer,
      backgroundColor: scheme.surface,
      side: BorderSide(color: scheme.outlineVariant),
      shape: shape,
    ),
    textTheme: TextTheme(
      titleLarge: TextStyle(
        fontSize: 21,
        letterSpacing: -.45,
        fontWeight: FontWeight.w700,
        color: scheme.primary,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: scheme.primary,
      ),
      labelLarge: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        height: 1.45,
        color: scheme.onSurface,
      ),
      bodyLarge: TextStyle(fontSize: 16, height: 1.4, color: scheme.onSurface),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 46),
        side: border,
        shape: shape,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: scheme.primary,
      selectionColor: scheme.primary.withValues(alpha: .25),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surface,
      shape: shape.copyWith(side: BorderSide(color: scheme.outlineVariant)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: shape,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      focusedBorder: OutlineInputBorder(
        borderSide: BorderSide(color: scheme.primary, width: 2),
        borderRadius: BorderRadius.circular(12),
      ),
      floatingLabelStyle: TextStyle(
        color: scheme.primary,
        fontWeight: FontWeight.w600,
      ),
      enabledBorder: OutlineInputBorder(
        borderSide: border,
        borderRadius: BorderRadius.circular(12),
      ),
      errorMaxLines: 4,
      filled: true,
      fillColor: scheme.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      height: 70,
      indicatorColor: scheme.secondaryContainer,
      elevation: 0,
    ),
  );
}

class Appearance extends InheritedWidget {
  const Appearance({
    super.key,
    required this.mode,
    required this.select,
    required super.child,
  });
  final ThemeMode mode;
  final ValueChanged<ThemeMode> select;
  static Appearance? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Appearance>();
  @override
  bool updateShouldNotify(Appearance oldWidget) => mode != oldWidget.mode;
}

class ThemePicker extends StatelessWidget {
  const ThemePicker({super.key, this.settings = false});
  final bool settings;
  static const options = {
    ThemeMode.light: ('Light', Icons.light_mode_outlined),
    ThemeMode.dark: ('Dark', Icons.dark_mode_outlined),
    ThemeMode.system: ('System Default', Icons.brightness_auto_outlined),
  };
  @override
  Widget build(BuildContext context) {
    final preference = Appearance.of(context);
    if (preference == null) return const SizedBox.shrink();
    if (settings) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Appearance',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Text(
                'Applies immediately in this browser, including demo mode.',
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final e in options.entries)
                    ChoiceChip(
                      avatar: Icon(e.value.$2, size: 18),
                      label: Text(e.value.$1),
                      selected: e.key == preference.mode,
                      onSelected: (_) => preference.select(e.key),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return PopupMenuButton<ThemeMode>(
      tooltip: 'Theme: ${options[preference.mode]!.$1}',
      icon: Icon(
        Theme.of(context).brightness == Brightness.dark
            ? Icons.dark_mode_outlined
            : Icons.light_mode_outlined,
      ),
      onSelected: preference.select,
      itemBuilder: (_) => [
        for (final e in options.entries)
          PopupMenuItem(
            value: e.key,
            child: Row(
              children: [
                Icon(e.value.$2, color: context.accent, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text(e.value.$1)),
                if (e.key == preference.mode)
                  Icon(Icons.check, color: context.accent, size: 18),
              ],
            ),
          ),
      ],
    );
  }
}

class LoopShell extends StatefulWidget {
  const LoopShell({
    super.key,
    required this.pages,
    this.actions = const [],
    this.initialIndex = 0,
    this.tabs = defaultTabs,
    this.icons = defaultIcons,
  }) : assert(pages.length == tabs.length && tabs.length == icons.length);
  static const defaultTabs = ['Supply', 'Demand', 'Trips', 'Orders', 'Impact'];
  static const defaultIcons = [
    Icons.storefront,
    Icons.inventory_2_outlined,
    Icons.local_shipping_outlined,
    Icons.receipt_long,
    Icons.eco_outlined,
  ];
  final List<Widget> pages, actions;
  final List<String> tabs;
  final List<IconData> icons;
  final int initialIndex;
  @override
  State<LoopShell> createState() => LoopShellState();
}

class LoopShellState extends State<LoopShell> {
  late int index = widget.initialIndex.clamp(0, widget.pages.length - 1);
  final shortcutFocus = FocusNode(skipTraversal: true);
  @override
  void dispose() {
    shortcutFocus.dispose();
    super.dispose();
  }

  void select(int i) {
    if (i < 0 || i >= widget.pages.length) return;
    shortcutFocus.requestFocus();
    setState(() => index = i);
  }

  @override
  Widget build(BuildContext context) {
    final tabs = widget.tabs;
    final icons = widget.icons;
    final safeIndex = index.clamp(0, widget.pages.length - 1);
    final wide = MediaQuery.sizeOf(context).width >= 860;
    const digits = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
    ];
    return CallbackShortcuts(
      bindings: {
        for (var i = 0; i < tabs.length && i < digits.length; i++)
          SingleActivator(digits[i], alt: true): () => select(i),
      },
      child: Focus(
        autofocus: true,
        focusNode: shortcutFocus,
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: forest,
            foregroundColor: Colors.white,
            titleTextStyle: const TextStyle(color: Colors.white, fontSize: 22),
            actionsIconTheme: const IconThemeData(color: Colors.white),
            actionsPadding: const EdgeInsets.only(right: 4),
            titleSpacing: MediaQuery.sizeOf(context).width < 420 ? 8 : 20,
            title:
                MediaQuery.sizeOf(context).width < 420 &&
                    widget.actions.length > 2
                ? const Icon(
                    Icons.all_inclusive,
                    semanticLabel: 'ReLoop',
                    size: 32,
                  )
                : const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.all_inclusive, size: 34),
                        SizedBox(width: 8),
                        Text(
                          'ReLoop',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                        ),
                      ],
                    ),
                  ),
            actions: [
              TextButtonTheme(
                data: TextButtonThemeData(
                  style: TextButton.styleFrom(foregroundColor: mint),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [const ThemePicker(), ...widget.actions],
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: Row(
              children: [
                if (wide)
                  SizedBox(
                    width: MediaQuery.textScalerOf(context).scale(14) > 20
                        ? 284
                        : 206,
                    child: Material(
                      color: context.palette.surface,
                      child: ListView(
                        padding: const EdgeInsets.all(14),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 22, 0, 12),
                            child: Text(
                              'MARKETPLACE',
                              style: TextStyle(
                                letterSpacing: 1.4,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: context.accent,
                              ),
                            ),
                          ),
                          for (int i = 0; i < tabs.length; i++)
                            ListTile(
                              leading: Icon(icons[i]),
                              title: Text(
                                tabs[i],
                                style: TextStyle(
                                  fontWeight: safeIndex == i
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                              selectedColor: context.accent,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              horizontalTitleGap: 10,
                              selected: safeIndex == i,
                              selectedTileColor:
                                  context.palette.secondaryContainer,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              onTap: () => select(i),
                            ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: IndexedStack(
                    index: safeIndex,
                    sizing: StackFit.expand,
                    children: [
                      for (final (i, page) in widget.pages.indexed)
                        TickerMode(
                          enabled: i == safeIndex,
                          child: ExcludeFocus(
                            excluding: i != safeIndex,
                            child: page,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: safeIndex,
                  onDestinationSelected: select,
                  destinations: [
                    for (int i = 0; i < tabs.length; i++)
                      NavigationDestination(
                        tooltip: '${tabs[i]} · Alt + ${i + 1}',
                        icon: Icon(icons[i]),
                        label: tabs[i],
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}
