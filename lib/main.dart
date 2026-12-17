import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/app_events.dart';
import 'screens/home_screen.dart';
import 'screens/library_screen.dart';
import 'screens/memories_screen.dart';
import 'screens/settings_screen.dart';
import 'services/marked_anime_service.dart';
import 'services/notification_service.dart';
import 'widgets/manga_character.dart';
import 'widgets/manga_character_settings.dart';

final ValueNotifier<ThemeMode> themeNotifier = ValueNotifier(ThemeMode.dark);
final ValueNotifier<Color> primaryColorNotifier = ValueNotifier(const Color(0xFF741C2B));
final ValueNotifier<String> fontNotifier = ValueNotifier('Cairo');
final ValueNotifier<Color> titleColorNotifier = ValueNotifier(const Color(0xFFFFD700));

// 🆕 قائمة الخطوط المتاحة (10 خطوط)
const List<String> appFonts = [
  'Cairo',
  'Tajawal',
  'Almarai',
  'Changa',
  'Noto Kufi Arabic',
  'Amiri',
  'Reem Kufi',
  'El Messiri',
  'Lemonada',
  'Mada',
];

// 🆕 100 لون
class AppThemeColor {
  final String name;
  final Color color;
  const AppThemeColor(this.name, this.color);
}

const List<AppThemeColor> appThemeColors = [
  // ══ الأحمر (10) ══
  AppThemeColor('أحمر داكن', Color(0xFF741C2B)),
  AppThemeColor('قرمزي', Color(0xFFDC143C)),
  AppThemeColor('أحمر', Color(0xFFEF476F)),
  AppThemeColor('أحمر فاتح', Color(0xFFFF5252)),
  AppThemeColor('أحمر وردي', Color(0xFFE63946)),
  AppThemeColor('أحمر قرمزي', Color(0xFFB22222)),
  AppThemeColor('أحمر طوبي', Color(0xFFCD5C5C)),
  AppThemeColor('أحمر دموي', Color(0xFF8B0000)),
  AppThemeColor('أحمر مرجاني', Color(0xFFFF6B6B)),
  AppThemeColor('أحمر خمري', Color(0xFF722F37)),
  // ══ البرتقالي (10) ══
  AppThemeColor('برتقالي', Color(0xFFFF6B35)),
  AppThemeColor('برتقالي فاتح', Color(0xFFFF9F43)),
  AppThemeColor('برتقالي داكن', Color(0xFFCC5500)),
  AppThemeColor('برتقالي محروق', Color(0xFFD2691E)),
  AppThemeColor('برتقالي ذهبي', Color(0xFFFFA500)),
  AppThemeColor('قرع', Color(0xFFFF7518)),
  AppThemeColor('عنبر', Color(0xFFFFBF00)),
  AppThemeColor('عنبري داكن', Color(0xFFFF8E00)),
  AppThemeColor('برتقالي مائل للأحمر', Color(0xFFFF5722)),
  AppThemeColor('كركمي', Color(0xFFE8A33D)),
  // ══ الأصفر (10) ══
  AppThemeColor('أصفر', Color(0xFFFFD166)),
  AppThemeColor('أصفر ذهبي', Color(0xFFFFC300)),
  AppThemeColor('أصفر ليموني', Color(0xFFEFFF00)),
  AppThemeColor('أصفر داكن', Color(0xFFB8860B)),
  AppThemeColor('أصفر فاتح', Color(0xFFFFF176)),
  AppThemeColor('خردل', Color(0xFFE1AD01)),
  AppThemeColor('عسلي', Color(0xFFF0B429)),
  AppThemeColor('ذهبي', Color(0xFFFFD700)),
  AppThemeColor('ذهبي قديم', Color(0xFFDAA520)),
  AppThemeColor('قش', Color(0xFFE4C57E)),
  // ══ الأخضر (10) ══
  AppThemeColor('أخضر', Color(0xFF27866F)),
  AppThemeColor('أخضر فاتح', Color(0xFF06D6A0)),
  AppThemeColor('أخضر زمردي', Color(0xFF50C878)),
  AppThemeColor('أخضر زيتي', Color(0xFF808000)),
  AppThemeColor('أخضر داكن', Color(0xFF2D6A4F)),
  AppThemeColor('أخضر نعناعي', Color(0xFF98FF98)),
  AppThemeColor('أخضر غابات', Color(0xFF228B22)),
  AppThemeColor('أخضر ليموني', Color(0xFF32CD32)),
  AppThemeColor('أخضر شاي', Color(0xFFD0F0C0)),
  AppThemeColor('أخضر بحري', Color(0xFF2E8B57)),
  // ══ الفيروزي (10) ══
  AppThemeColor('فيروزي', Color(0xFF4ECDC4)),
  AppThemeColor('أزرق سماوي', Color(0xFF00B4D8)),
  AppThemeColor('فيروزي داكن', Color(0xFF008080)),
  AppThemeColor('أزرق مائي', Color(0xFF03A9F4)),
  AppThemeColor('سماوي فاتح', Color(0xFF87CEEB)),
  AppThemeColor('تركواز', Color(0xFF40E0D0)),
  AppThemeColor('أزرق مخضر', Color(0xFF008B8B)),
  AppThemeColor('أزرق جليدي', Color(0xFFAFEEEE)),
  AppThemeColor('أزرق سماوي داكن', Color(0xFF0077BE)),
  AppThemeColor('أزرق بترولي', Color(0xFF005F6B)),
  // ══ الأزرق (10) ══
  AppThemeColor('أزرق', Color(0xFF247BA0)),
  AppThemeColor('أزرق فاتح', Color(0xFF64B5F6)),
  AppThemeColor('أزرق داكن', Color(0xFF1D3557)),
  AppThemeColor('أزرق ملكي', Color(0xFF4169E1)),
  AppThemeColor('أزرق نيلي', Color(0xFF1976D2)),
  AppThemeColor('أزرق كوبالت', Color(0xFF0047AB)),
  AppThemeColor('أزرق بحري', Color(0xFF000080)),
  AppThemeColor('أزرق صلب', Color(0xFF4682B4)),
  AppThemeColor('أزرق بودرة', Color(0xFFB0E0E6)),
  AppThemeColor('أزرق ليلي', Color(0xFF191970)),
  // ══ البنفسجي (10) ══
  AppThemeColor('بنفسجي', Color(0xFF8B65C6)),
  AppThemeColor('بنفسجي فاتح', Color(0xFF9B59B6)),
  AppThemeColor('بنفسجي داكن', Color(0xFF6A4C93)),
  AppThemeColor('أرجواني', Color(0xFF9932CC)),
  AppThemeColor('بنفسجي أرجواني', Color(0xFFB19CD9)),
  AppThemeColor('لافندر', Color(0xFFE6E6FA)),
  AppThemeColor('بنفسجي عميق', Color(0xFF4B0082)),
  AppThemeColor('بنفسجي ملكي', Color(0xFF7851A9)),
  AppThemeColor('بنفسجي وردي', Color(0xFFC71585)),
  AppThemeColor('أرجواني داكن', Color(0xFF5B2C6F)),
  // ══ الوردي (10) ══
  AppThemeColor('وردي', Color(0xFFB34E68)),
  AppThemeColor('وردي فاتح', Color(0xFFFF7EB6)),
  AppThemeColor('وردي داكن', Color(0xFFC2185B)),
  AppThemeColor('وردي باستيل', Color(0xFFFFB6C1)),
  AppThemeColor('وردي ساخن', Color(0xFFFF69B4)),
  AppThemeColor('وردي عميق', Color(0xFFE91E63)),
  AppThemeColor('وردي فوشيا', Color(0xFFFF1493)),
  AppThemeColor('وردي زهري', Color(0xFFFFC0CB)),
  AppThemeColor('توتي', Color(0xFFA020F0)),
  AppThemeColor('وردي ترابي', Color(0xFFBC8F8F)),
  // ══ البني (10) ══
  AppThemeColor('بني', Color(0xFF8B4513)),
  AppThemeColor('بني فاتح', Color(0xFFA0522D)),
  AppThemeColor('بني داكن', Color(0xFF5D4037)),
  AppThemeColor('بني ذهبي', Color(0xFFB8860B)),
  AppThemeColor('بني محمر', Color(0xFFA52A2A)),
  AppThemeColor('بني قرفة', Color(0xFFD2691E)),
  AppThemeColor('بني خشبي', Color(0xFF654321)),
  AppThemeColor('بني شوكولاتة', Color(0xFF6F4E37)),
  AppThemeColor('بني رملي', Color(0xFFC19A6B)),
  AppThemeColor('بني تان', Color(0xFFD2B48C)),
  // ══ الرمادي (10) ══
  AppThemeColor('رمادي', Color(0xFF808080)),
  AppThemeColor('رمادي فاتح', Color(0xFFBDBDBD)),
  AppThemeColor('رمادي داكن', Color(0xFF424242)),
  AppThemeColor('فضي', Color(0xFFC0C0C0)),
  AppThemeColor('فحمي', Color(0xFF36454F)),
  AppThemeColor('رمادي دخاني', Color(0xFF708090)),
  AppThemeColor('رمادي فحمي', Color(0xFF2F4F4F)),
  AppThemeColor('رمادي حجري', Color(0xFF808080)),
  AppThemeColor('رمادي بلاتيني', Color(0xFFE5E4E2)),
  AppThemeColor('فحم', Color(0xFF1C1C1C)),
];

bool isAutoDarkModeEnabled = false;

void checkAutoTheme() {
  if (!isAutoDarkModeEnabled) return;
  final hour = DateTime.now().hour;
  final shouldBeDark = hour >= 18 || hour < 6;
  themeNotifier.value = shouldBeDark ? ThemeMode.dark : ThemeMode.light;
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await NotificationService().init();
    await NotificationService().requestPermission();
  } catch (_) {}

  final prefs = await SharedPreferences.getInstance();
  isAutoDarkModeEnabled = prefs.getBool('auto_dark_mode') ?? false;

  if (isAutoDarkModeEnabled) {
    checkAutoTheme();
    Timer.periodic(const Duration(minutes: 30), (_) => checkAutoTheme());
  } else {
    final isDark = prefs.getBool('isDarkMode') ?? true;
    themeNotifier.value = isDark ? ThemeMode.dark : ThemeMode.light;
  }

  final savedColorValue = prefs.getInt('primaryColorValue') ?? 0xFF741C2B;
  primaryColorNotifier.value = Color(savedColorValue);
  fontNotifier.value = prefs.getString('app_font') ?? 'Cairo';
  final titleColorValue = prefs.getInt('title_color') ?? 0xFFFFD700;
  titleColorNotifier.value = Color(titleColorValue);

  await MangaConfigService.load();

  runApp(const AnimeMemoryApp());
}

class AnimeMemoryApp extends StatefulWidget {
  const AnimeMemoryApp({super.key});
  @override
  State<AnimeMemoryApp> createState() => _AnimeMemoryAppState();
}

class _AnimeMemoryAppState extends State<AnimeMemoryApp>
    with WidgetsBindingObserver {
  StreamSubscription? _eventSub;

  static const Color background = Color(0xFF111318);
  static const Color panel = Color(0xFF1B1F28);

  static const Map<String, String> _eventToMessage = {
    'anime_added': 'add_anime',
    'anime_deleted': 'delete_anime',
    'anime_edited': 'edit_anime',
    'anime_completed': 'complete',
    'one_episode_left': 'one_episode_left',
    'episode_done': 'progress_congrats',
    'added_to_plan': 'added_to_plan',
    'added_to_watching': 'add_anime',
    'favorite_added': 'favorite_added',
    'favorite_removed': 'remove_from_favorites',
    'high_rate': 'high_rate',
    'low_rate': 'low_rate',
    'rated': 'rated_anime',
    'backup_success': 'backup_success',
    'backup_failed': 'backup_fail',
    'restore_success': 'restore_success',
    'restore_failed': 'restore_fail',
    'export_success': 'backup_success',
    'import_success': 'restore_success',
    'news_fetched': 'excited',
    'news_fetch_failed': 'backup_fail',
    'entered_home': 'idle',
    'entered_library': 'search_mode',
    'entered_memories': 'idle',
    'entered_settings': 'thinking',
    'settings_changed': 'new_day',
    'no_internet': 'no_internet',
    'empty_library': 'empty_library',
    'random_pick': 'random_pick',
    'thinking': 'thinking',
    'excited': 'excited',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _eventSub = AppEvents.stream.listen(_handleEvent);
  }

  void _handleEvent(String event) {
    final msgKey = _eventToMessage[event];
    if (msgKey != null && MangaMessages.all.containsKey(msgKey)) {
      FloatingMangaCharacter.say(msgKey);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      FloatingMangaCharacter.say('welcome_back');
    }
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (context, currentMode, _) {
        return ValueListenableBuilder<Color>(
          valueListenable: primaryColorNotifier,
          builder: (context, primaryColor, __) {
            return MaterialApp(
              debugShowCheckedModeBanner: false,
              title: 'ذاكرة الأوتاكو',
              themeMode: currentMode,
              theme: ThemeData(
                useMaterial3: true,
                brightness: Brightness.light,
                scaffoldBackgroundColor: const Color(0xFFF4F5F8),
                colorScheme: ColorScheme.light(
                    primary: primaryColor,
                    secondary: primaryColor.withOpacity(0.7),
                    surface: Colors.white,
                    error: const Color(0xFFFF5A65)),
              ),
              darkTheme: ThemeData(
                useMaterial3: true,
                brightness: Brightness.dark,
                scaffoldBackgroundColor: background,
                colorScheme: ColorScheme.dark(
                    primary: primaryColor,
                    secondary: primaryColor.withOpacity(0.7),
                    surface: panel,
                    error: const Color(0xFFFF5A65)),
                filledButtonTheme: FilledButtonThemeData(
                    style: FilledButton.styleFrom(
                        backgroundColor: primaryColor,
                        foregroundColor: Colors.white,
                        elevation: 12,
                        shadowColor: primaryColor.withOpacity(0.8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                                color: primaryColor.withOpacity(0.6),
                                width: 1)))),
                navigationBarTheme: NavigationBarThemeData(
                    backgroundColor: panel,
                    indicatorColor: primaryColor,
                    elevation: 15,
                    shadowColor: primaryColor.withOpacity(0.6),
                    labelBehavior:
                        NavigationDestinationLabelBehavior.alwaysShow,
                    height: 72),
              ),
              builder: (context, child) {
                return Stack(
                  children: [
                    if (child != null) child,
                    ValueListenableBuilder<MangaCharacterConfig>(
                      valueListenable: mangaConfigNotifier,
                      builder: (context, config, _) {
                        if (!config.isVisible) return const SizedBox.shrink();
                        return Positioned.fill(
                          child: Directionality(
                            textDirection: TextDirection.rtl,
                            child: MangaCharacter(
                              key: FloatingMangaCharacter.key,
                              size: config.size,
                              autoMove: config.autoMove,
                              enableBlink: config.enableBlink,
                              initialMessage: 'welcome_back',
                              margin: const EdgeInsets.only(
                                top: 16,
                                bottom: 100,
                                left: 16,
                                right: 16,
                              ),
                              hairColor: config.hairColor,
                              eyeColor: config.eyeColor,
                              skinTone: config.skinTone,
                              faceShape: config.faceShape,
                              hairStyle: config.hairStyle,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                );
              },
              home: const MainNavigation(),
            );
          },
        );
      },
    );
  }
}

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});
  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int selectedIndex = 0;
  int _pendingMarkedCount = 0;
  int _upcomingMarkedCount = 0;
  StreamSubscription? _markedSub;

  final List<Widget> screens = const [
    HomeScreen(),
    LibraryScreen(),
    MemoriesScreen(),
    SettingsScreen()
  ];

  static const List<String> _tabEvents = [
    'entered_home',
    'entered_library',
    'entered_memories',
    'entered_settings',
  ];

  @override
  void initState() {
    super.initState();
    _checkMarkedAnimes();
    _markedSub = AppEvents.stream.listen((event) {
      if (event == 'marked_animes_changed') {
        _checkMarkedAnimes();
      }
    });
  }

  @override
  void dispose() {
    _markedSub?.cancel();
    super.dispose();
  }

  Future<void> _checkMarkedAnimes() async {
    try {
      final service = MarkedAnimeService();
      final all = await service.getAll();
      if (!mounted) return;
      final pending = all.where((m) => m.isReleased && !m.isNotified).length;
      final upcoming = all.where((m) => !m.isReleased).length;
      setState(() {
        _pendingMarkedCount = pending;
        _upcomingMarkedCount = upcoming;
      });
    } catch (_) {}
  }

  Widget _buildNewsIcon(IconData icon) {
    final count = _pendingMarkedCount > 0
        ? _pendingMarkedCount
        : _upcomingMarkedCount;
    if (count == 0) return Icon(icon);
    final isPending = _pendingMarkedCount > 0;
    return Badge.count(
      count: count > 99 ? 99 : count,
      backgroundColor: isPending ? Colors.orange : Colors.cyan,
      textColor: Colors.white,
      child: Icon(icon),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: SafeArea(
            child: IndexedStack(index: selectedIndex, children: screens)),
        bottomNavigationBar: NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: (index) {
            setState(() => selectedIndex = index);
            AppEvents.fire(_tabEvents[index]);
            _checkMarkedAnimes();
          },
          destinations: [
            const NavigationDestination(
                icon: Icon(Icons.dashboard_outlined),
                selectedIcon: Icon(Icons.dashboard),
                label: 'الرئيسية'),
            const NavigationDestination(
                icon: Icon(Icons.movie_creation_outlined),
                selectedIcon: Icon(Icons.movie_creation),
                label: 'المكتبة'),
            NavigationDestination(
                icon: _buildNewsIcon(Icons.newspaper_outlined),
                selectedIcon: _buildNewsIcon(Icons.newspaper),
                label: 'الأخبار'),
            const NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: 'الإعدادات'),
          ],
        ),
      ),
    );
  }
}