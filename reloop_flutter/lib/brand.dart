import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const mint = Color(0xffd5f7c5);
const forest = Color(0xff104e3c);
ThemeData loopTheme() => ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(
    seedColor: forest,
    primary: forest,
    surface: Colors.white,
  ),
  scaffoldBackgroundColor: const Color(0xfff3f7f5),
  dividerTheme: const DividerThemeData(color: Color(0xffdbe5dc), space: 1),
  appBarTheme: const AppBarTheme(
    backgroundColor: Colors.white,
    foregroundColor: forest,
    surfaceTintColor: Colors.transparent,
    centerTitle: false,
  ),
  snackBarTheme: const SnackBarThemeData(
    behavior: SnackBarBehavior.fixed,
    backgroundColor: Color(0xff143d34),
  ),
  chipTheme: ChipThemeData(
    selectedColor: const Color(0xffd9f3e6),
    backgroundColor: Colors.white,
    side: const BorderSide(color: Color(0xffc8dcd2)),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  ),
  textTheme: const TextTheme(
    titleLarge: TextStyle(
      fontSize: 21,
      letterSpacing: -.45,
      fontWeight: FontWeight.w700,
      color: forest,
    ),
    titleMedium: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: forest,
    ),
    labelLarge: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
    ),
    bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: Color(0xff203f34)),
    bodyLarge: TextStyle(fontSize: 16, height: 1.4, color: Color(0xff203f34)),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(48, 46),
      side: const BorderSide(color: Color(0xff9cb8aa)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  ),
  dialogTheme: const DialogThemeData(
    backgroundColor: Colors.white,
    insetPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 20),
  ),
  textSelectionTheme: const TextSelectionThemeData(
    cursorColor: forest,
    selectionColor: mint,
  ),
  cardTheme: CardThemeData(
    elevation: 0,
    color: Colors.white,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: Color(0xffd9e5df)),
      borderRadius: BorderRadius.circular(12),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(64, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    focusedBorder: OutlineInputBorder(
      borderSide: const BorderSide(color: forest, width: 2),
      borderRadius: BorderRadius.circular(12),
    ),
    floatingLabelStyle: const TextStyle(
      color: forest,
      fontWeight: FontWeight.w600,
    ),
    enabledBorder: OutlineInputBorder(
      borderSide: const BorderSide(color: Color(0xff99b2a5)),
      borderRadius: BorderRadius.circular(12),
    ),
    errorMaxLines: 4,
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
  ),
  navigationBarTheme: const NavigationBarThemeData(
    backgroundColor: Colors.white,
    height: 70,
    indicatorColor: Color(0xffccefdc),
    elevation: 0,
  ),
);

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
                    widget.actions.length > 3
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
                  children: widget.actions,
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
                      color: const Color(0xfffbfdfc),
                      child: ListView(
                        padding: const EdgeInsets.all(14),
                        children: [
                          const Padding(
                            padding: EdgeInsets.fromLTRB(14, 22, 0, 12),
                            child: Text(
                              'MARKETPLACE',
                              style: TextStyle(
                                letterSpacing: 1.4,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: forest,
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
                              selectedColor: forest,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              horizontalTitleGap: 10,
                              selected: safeIndex == i,
                              selectedTileColor: const Color(0xffdcf3e7),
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
