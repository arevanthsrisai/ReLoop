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
  scaffoldBackgroundColor: const Color(0xfff6f9f4),
  dividerTheme: const DividerThemeData(color: Color(0xffdbe5dc), space: 1),
  textTheme: const TextTheme(
    bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: Color(0xff203f34)),
    bodyLarge: TextStyle(fontSize: 16, height: 1.4, color: Color(0xff203f34)),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(48, 46),
      side: const BorderSide(color: Color(0xff9cb8aa)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
      side: const BorderSide(color: Color(0xffe0e6de)),
      borderRadius: BorderRadius.circular(12),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(64, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    enabledBorder: OutlineInputBorder(
      borderSide: const BorderSide(color: Color(0xff99b2a5)),
      borderRadius: BorderRadius.circular(8),
    ),
    errorMaxLines: 4,
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
  ),
  navigationBarTheme: const NavigationBarThemeData(
    backgroundColor: Colors.white,
    height: 70,
    indicatorColor: Color(0xffdcf4cd),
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
                      color: const Color(0xffedf5eb),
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
                              title: Text(tabs[i]),
                              selected: safeIndex == i,
                              selectedTileColor: const Color(0xffcdebc2),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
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
                        ExcludeFocus(excluding: i != safeIndex, child: page),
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
