import '../PSTool/PSArtwork.dart';
import 'package:piggywalletspinearn/PSTool/PSLocale.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:persistent_bottom_nav_bar/persistent_bottom_nav_bar.dart';
import 'package:piggywalletspinearn/PSHome/PSHome.dart';
import 'package:piggywalletspinearn/PSHome/PSQuiz.dart';
import 'package:piggywalletspinearn/PSHome/PSWheel.dart';
import 'package:piggywalletspinearn/PSTool/PSNumberHelpers.dart';
import 'package:piggywalletspinearn/PSTool/ps_stroke_text.dart';
import '../PSPigVC/PSPigCash.dart';
import '../PSPigVC/PSPigHome.dart';
import '../PSPigVC/PSPigQuiz.dart';
import '../PSPigVC/PSPigWheel.dart';
import '../PSTool/ps_extension_help.dart';
import '../PSTool/ps_init_sdk.dart';

class PigTabController {
  PigTabController._();

  static const int homeIndex = 0;
  static const int quizIndex = 1;
  static const int wheelIndex = 2;
  static const int cashIndex = 3;
  static final LayerLink wheelIconLink = LayerLink();
  static bool _externalNavigationReady = false;
  static int? _pendingExternalTab;

  /// 当前选中的 tab
  static final ValueNotifier<int> currentIndex = ValueNotifier<int>(homeIndex);

  /// 外部切换
  static void switchTo(int index) {
    currentIndex.value = index;
  }

  static void openExternalTab(int index) {
    if (_externalNavigationReady) {
      switchTo(index);
    } else {
      _pendingExternalTab = index;
    }
  }

  static void enableExternalNavigation() {
    _externalNavigationReady = true;
    final index = _pendingExternalTab;
    _pendingExternalTab = null;
    if (index != null) switchTo(index);
  }
}

final GlobalKey<_PigBottomExampleState> homeKey =
    GlobalKey<_PigBottomExampleState>();

class PigBottomExample extends StatefulWidget {
  const PigBottomExample({Key? key}) : super(key: key);

  @override
  State<PigBottomExample> createState() => _PigBottomExampleState();
}

class _PigBottomExampleState extends State<PigBottomExample> {
  /// ✅ 不再自己维护 int
  final ValueNotifier<int> _indexNotifier = PigTabController.currentIndex;

  final List<Widget> _screens = const [PSHome(), PSQuiz(), PSWheel()];

  final List<Widget> _screenbs = const [
    PSPigHome(),
    PSPigQuiz(),
    PSPigWheel(),
    PSPigCash(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) PSSDKHelpers().onHomeReached();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,

      /// ✅ 只监听 index
      body: ValueListenableBuilder<int>(
        valueListenable: _indexNotifier,
        builder: (_, index, __) {
          return IndexedStack(index: index, children: _screenbs);
        },
      ),

      /// ✅ 底部栏也监听
      bottomNavigationBar: ValueListenableBuilder<int>(
        valueListenable: _indexNotifier,
        builder: (_, index, __) {
          return CustomNavBarWidget(
            [
              PersistentBottomNavBarItem(
                icon: Image(image: PSArtwork.provider('ps_home_icon')),
                inactiveIcon: Image(image: PSArtwork.provider('ps_home_icon')),
                title: PSLocale.tr("Earn"),
                activeColorPrimary: Colors.transparent,
                inactiveColorPrimary: Colors.transparent,
              ),
              PersistentBottomNavBarItem(
                icon: Image(image: PSArtwork.provider('ps_quiz_icon')),
                inactiveIcon: Image(image: PSArtwork.provider('ps_quiz_icon')),
                title: PSLocale.tr("Quiz"),
                activeColorPrimary: Colors.transparent,
                inactiveColorPrimary: Colors.transparent,
              ),
              PersistentBottomNavBarItem(
                icon: Image(image: PSArtwork.provider('ps_wheel_icon')),
                inactiveIcon: Image(image: PSArtwork.provider('ps_wheel_icon')),
                title: PSLocale.tr("Wheel"),
                activeColorPrimary: Colors.transparent,
                inactiveColorPrimary: Colors.transparent,
              ),
              PersistentBottomNavBarItem(
                icon: Image(image: PSArtwork.provider('ps_cash_icon')),
                inactiveIcon: Image(image: PSArtwork.provider('ps_cash_icon')),
                title: PSLocale.tr("Cash"),
                activeColorPrimary: Colors.transparent,
                inactiveColorPrimary: Colors.transparent,
              ),
            ],
            selectedIndex: index,
            wheelIconLink: PigTabController.wheelIconLink,

            /// ✅ 不再 setState
            onItemSelected: (i) {
              PigTabController.switchTo(i);
            },
          );
          return CustomNavBarWidget(
            [
              PersistentBottomNavBarItem(
                icon: Image(image: PSArtwork.provider('ps_home_icon')),
                inactiveIcon: Image(image: PSArtwork.provider('ps_home_icon')),
                title: PSLocale.tr("Piggy"),
                activeColorPrimary: Colors.transparent,
                inactiveColorPrimary: Colors.transparent,
              ),
              PersistentBottomNavBarItem(
                icon: Image(image: PSArtwork.provider('ps_quiz_icon')),
                inactiveIcon: Image(image: PSArtwork.provider('ps_quiz_icon')),
                title: PSLocale.tr("Quiz"),
                activeColorPrimary: Colors.transparent,
                inactiveColorPrimary: Colors.transparent,
              ),
              PersistentBottomNavBarItem(
                icon: Image(image: PSArtwork.provider('ps_wheel_icon')),
                inactiveIcon: Image(image: PSArtwork.provider('ps_wheel_icon')),
                title: PSLocale.tr("Wheel"),
                activeColorPrimary: Colors.transparent,
                inactiveColorPrimary: Colors.transparent,
              ),
            ],
            selectedIndex: index,

            /// ✅ 不再 setState
            onItemSelected: (i) {
              PigTabController.switchTo(i);
            },
          );
        },
      ),
    );
  }
}

class CustomNavBarWidget extends StatefulWidget {
  const CustomNavBarWidget(
    this.items, {
    required this.selectedIndex,
    required this.onItemSelected,
    this.wheelIconLink,
    Key? key,
  }) : super(key: key);

  static const Size iconSize = Size(56, 54);
  static const Color _bottomBackground = Color(0xFF0D3F83);

  final int selectedIndex;
  final List<PersistentBottomNavBarItem> items;
  final ValueChanged<int> onItemSelected;
  final LayerLink? wheelIconLink;

  @override
  State<CustomNavBarWidget> createState() => _CustomNavBarWidgetState();
}

class _CustomNavBarWidgetState extends State<CustomNavBarWidget>
    with TickerProviderStateMixin {
  @override
  Widget build(BuildContext context) {
    final bar = DecoratedBox(
      decoration: BoxDecoration(
        image: DecorationImage(
          image: AssetImage(
            widget.items.length == 3
                ? 'ps_tabbar_bg'.image()
                : 'ps_pig_tab_bg'.image(),
          ),
          fit: BoxFit.fill,
        ),
      ),
      child: SizedBox(
        width: double.infinity,
        height: 81,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: List.generate(widget.items.length, (index) {
            final item = widget.items[index];
            final bool isSelected = widget.selectedIndex == index;
            return Expanded(
              child: ParticleButton(
                onTap: () => widget.onItemSelected(index),
                child: _buildItem(
                  item,
                  isSelected,
                  iconLink: index == PigTabController.wheelIndex
                      ? widget.wheelIconLink
                      : null,
                ),
              ),
            );
          }),
        ),
      ),
    );

    // Keep tab controls above the gesture inset while painting behind it.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        systemNavigationBarColor: CustomNavBarWidget._bottomBackground,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarContrastEnforced: false,
      ),
      child: ColoredBox(
        color: CustomNavBarWidget._bottomBackground,
        child: SafeArea(top: false, child: bar),
      ),
    );
  }

  Widget _buildItem(
    PersistentBottomNavBarItem item,
    bool isSelected, {
    LayerLink? iconLink,
  }) {
    final icon = SizedBox.fromSize(
      size: CustomNavBarWidget.iconSize,
      child: isSelected ? item.icon : item.inactiveIcon,
    );
    return SizedBox(
      height: 81,
      child: Stack(
        clipBehavior: Clip.none, // 👈 关键
        alignment: Alignment.center,
        children: [
          /// 🔹 选中背景图
          if (isSelected)
            Positioned(
              left: 0,
              top: 6,
              right: 0,
              bottom: 0,
              child: Image.asset('ps_tabbar_s'.image(), fit: BoxFit.fill),
            ),

          /// 图标
          AnimatedPositioned(
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOut,
            top: isSelected ? -8 : 14, // 👈 关键点
            child: AnimatedScale(
              scale: isSelected ? 1.1 : 1.0,
              duration: const Duration(milliseconds: 500),
              curve: Curves.elasticOut,
              child: iconLink == null
                  ? icon
                  : CompositedTransformTarget(link: iconLink, child: icon),
            ),
          ),

          /// 文字
          Positioned(
            left: 5,
            right: 5,
            bottom: 8,
            height: 20,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 250),
              opacity: isSelected ? 1 : 0,
              child: PSStrokeText(
                text: item.title ?? '',
                size: 16,
                color: '#FAF5D7'.color(),
                weight: FontWeight.w400,
                skWidth: 1,
                skColor: '#000000'.color(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
