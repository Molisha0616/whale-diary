import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_settings.dart';
import 'services/asr_service.dart';
import 'ui/pages/home_page.dart';
import 'ui/widgets/ambient_background.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 只允许竖屏：转一下也不跟着横过去
  await SystemChrome.setPreferredOrientations(
    [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown],
  );
  // 图片缓存收紧：大图按目标尺寸解码后，缓存不必留太多
  PaintingBinding.instance.imageCache.maximumSizeBytes = 80 << 20;
  PaintingBinding.instance.imageCache.maximumSize = 120;
  await AppSettings.load();
  // 后台清掉重复导入的旧语音模型，别堵住启动
  AsrService.cleanupOldModels();
  runApp(const WhaleDiaryApp());
}

class WhaleDiaryApp extends StatelessWidget {
  const WhaleDiaryApp({super.key});

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF58B4E0);
    return AnimatedBuilder(
      animation: Listenable.merge([
        AppSettings.fontScale,
        AppSettings.bgImage,
        AppSettings.bgOverlay,
      ]),
      builder: (context, _) {
        final scale = AppSettings.fontScale.value;
        final bg = AppSettings.bgImage.value;
        final overlay = AppSettings.bgOverlay.value;

        return MaterialApp(
          title: '鲸鱼日记',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: Colors.transparent,
            colorScheme: const ColorScheme.dark(
              primary: accent,
              secondary: Color(0xFF8FE3FF),
              surface: Color(0xFF101A24),
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Colors.transparent,
              elevation: 0,
              centerTitle: false,
            ),
            snackBarTheme: const SnackBarThemeData(
              backgroundColor: Color(0xFF1E1E1E),
              contentTextStyle: TextStyle(color: Colors.white, fontSize: 13),
              behavior: SnackBarBehavior.floating,
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: const Color(0x0DFFFFFF),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0x14FFFFFF)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0x14FFFFFF)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0x8858B4E0)),
              ),
              labelStyle: TextStyle(color: Colors.white.withValues(alpha: 0.6)),
              hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.35)),
            ),
            dialogTheme: DialogThemeData(
              backgroundColor: const Color(0xFF0E1620),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
            ),
            bottomSheetTheme: const BottomSheetThemeData(
              backgroundColor: Color(0xFF0E1620),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
            ),
            chipTheme: ChipThemeData(
              backgroundColor: const Color(0x0DFFFFFF),
              selectedColor: const Color(0x3358B4E0),
              side: const BorderSide(color: Color(0x14FFFFFF)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
              labelStyle:
                  const TextStyle(fontSize: 12, color: Color(0xFFCFE0EE)),
            ),
            textButtonTheme: TextButtonThemeData(
              style:
                  TextButton.styleFrom(foregroundColor: const Color(0xFF8FE3FF)),
            ),
            useMaterial3: true,
          ),
          builder: (context, child) {
            final scaled = MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            );
            if (bg == null) {
              return Stack(
                children: [
                  const Positioned.fill(child: AmbientBackground()),
                  Positioned.fill(child: scaled),
                ],
              );
            }
            return Stack(
              children: [
                Positioned.fill(
                  child: Image.file(
                    File(bg),
                    key: ValueKey(bg),
                    fit: BoxFit.cover,
                    cacheWidth: 1080, // 背景图别按原图解码
                    errorBuilder: (_, __, ___) =>
                        const ColoredBox(color: Colors.black),
                  ),
                ),
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: overlay),
                  ),
                ),
                scaled,
              ],
            );
          },
          home: const HomePage(),
        );
      },
    );
  }
}


