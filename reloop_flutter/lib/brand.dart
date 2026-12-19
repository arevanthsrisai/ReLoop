import 'package:flutter/material.dart';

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
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
  ),
  navigationBarTheme: const NavigationBarThemeData(
    backgroundColor: Colors.white,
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
  }) : assert(pages.length == 5);
  final List<Widget> pages, actions;
  final int initialIndex;
  @override
  State<LoopShell> createState() => _LoopShellState();
}

class _LoopShellState extends State<LoopShell> {
  late int index = widget.initialIndex;
  static const tabs = ['Supply', 'Demand', 'Trips', 'Orders', 'Impact'];
  static const icons = [
    Icons.storefront,
    Icons.inventory_2_outlined,
    Icons.local_shipping_outlined,
    Icons.receipt_long,
    Icons.eco_outlined,
  ];
  void select(int i) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => index = i);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 860;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: forest,
        foregroundColor: Colors.white,
        actionsIconTheme: const IconThemeData(color: Colors.white),
        actionsPadding: const EdgeInsets.only(right: 4),
        titleSpacing: 20,
        title: const FittedBox(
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
                width: 206,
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
                      for (int i = 0; i < 5; i++)
                        ListTile(
                          leading: Icon(icons[i]),
                          title: Text(tabs[i]),
                          selected: index == i,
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
                index: index,
                sizing: StackFit.expand,
                children: widget.pages,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: index,
              onDestinationSelected: select,
              destinations: [
                for (int i = 0; i < 5; i++)
                  NavigationDestination(icon: Icon(icons[i]), label: tabs[i]),
              ],
            ),
    );
  }
}
