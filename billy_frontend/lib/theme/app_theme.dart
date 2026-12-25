import 'package:flutter/material.dart';

/// Billy 디자인 시스템 — 흰 바탕, 먹색 글자, 단추 색 하나. 색이 붙은 것은 확인이 필요하다는 뜻이다.
/// 화면에서는 색·글자·간격을 여기 토큰으로만 쓴다(하드코딩 금지).
class BillyColors {
  // 단추·고른 것
  static const primary = Color(0xFF1B2A4A);
  static const primarySoft = surfaceAlt;

  // 상태색 — 글자·아이콘에만 쓴다. 바탕은 모두 옅은 회색 하나.
  static const success = Color(0xFF15803D);
  static const warning = Color(0xFFB45309);
  static const error = Color(0xFFC81E1E);
  static const errorSoft = Color(0xFFFDF1F0);

  // 바탕
  static const background = Color(0xFFFFFFFF);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFF4F5F7);
  static const onDark = Color(0xFFFFFFFF); // 먹색 단추 위 글자

  // 글자 — 어르신도 읽기 쉽게 보조 글자도 흰 바탕 대비 7:1 이상, 흐린 글자도 4.5:1 이상
  static const textPrimary = Color(0xFF14181F);
  static const textSecondary = Color(0xFF4B5563);
  static const textHint = Color(0xFF6B7280);
  static const border = Color(0xFFE3E6EB);
  static const barMuted = Color(0xFFC3CAD5); // 견줄 달의 막대
  static const scrim = Color(0x8A000000); // 사진 위 글자 띠
  static const photoBackdrop = Color(0xFF000000); // 사진 크게 보기 배경
}

/// 간격 단계(4의 배수).
class BillySpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const xxxl = 32.0;
  /// 폰 좌우 여백 / 넓은 화면 최대 폭.
  static const gutter = 20.0;
  static const maxContent = 560.0;

  /// 창이 이보다 넓으면 두 칸으로 나눈다(왼쪽 요약과 단추, 오른쪽 목록). [wideContent] 는 그 둘을 합친 폭.
  static const wideFrom = 960.0;
  static const wideContent = 1120.0;
}

class BillyRadius {
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
}

/// 글자 단계 — 굵기는 번들 폰트(400·700) 두 가지만 쓴다.
/// 어르신 사용자 기준(2026-12): 본문 16px, 가장 작은 글씨도 13px. 설정 › 글자 크기에서 더 키울 수 있다(main.dart textScaler).
class BillyText {
  static const _f = 'NotoSansKR';
  static const tabular = [FontFeature.tabularFigures()];

  static const display = TextStyle(fontFamily: _f, fontSize: 32, fontWeight: FontWeight.w700, height: 1.25, letterSpacing: -0.4);
  static const headline = TextStyle(fontFamily: _f, fontSize: 23, fontWeight: FontWeight.w700, height: 1.3, letterSpacing: -0.3);
  static const title = TextStyle(fontFamily: _f, fontSize: 19, fontWeight: FontWeight.w700, height: 1.35, letterSpacing: -0.2);
  static const subtitle = TextStyle(fontFamily: _f, fontSize: 17, fontWeight: FontWeight.w700, height: 1.4);
  static const body = TextStyle(fontFamily: _f, fontSize: 16, fontWeight: FontWeight.w400, height: 1.5);
  static const bodyStrong = TextStyle(fontFamily: _f, fontSize: 16, fontWeight: FontWeight.w700, height: 1.5);
  static const caption = TextStyle(fontFamily: _f, fontSize: 14.5, fontWeight: FontWeight.w400, height: 1.5);
  static const captionStrong = TextStyle(fontFamily: _f, fontSize: 14.5, fontWeight: FontWeight.w700, height: 1.5);
  static const tiny = TextStyle(fontFamily: _f, fontSize: 13, fontWeight: FontWeight.w700, height: 1.35, letterSpacing: 0.1);

  /// 금액 — 자릿수가 맞게 고정폭 숫자.
  static TextStyle money(double size, {Color color = BillyColors.textPrimary, FontWeight weight = FontWeight.w700}) =>
      TextStyle(fontFamily: _f, fontSize: size, fontWeight: weight, color: color, fontFeatures: tabular, letterSpacing: -0.2);
}

class AppTheme {
  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(
      seedColor: BillyColors.primary,
      primary: BillyColors.primary,
      secondary: BillyColors.primary,
      surface: BillyColors.surface,
      error: BillyColors.error,
    );
    OutlineInputBorder outline(Color c, [double w = 1]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(BillyRadius.md), borderSide: BorderSide(color: c, width: w));
    return ThemeData(
      splashFactory: InkRipple.splashFactory,
      useMaterial3: true,
      fontFamily: 'NotoSansKR',
      // 웹·데스크톱도 폰과 같은 넉넉한 누름 영역(기본은 데스크톱에서 촘촘하게 줄인다)
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      colorScheme: scheme,
      scaffoldBackgroundColor: BillyColors.background,
      textTheme: const TextTheme(
        headlineSmall: BillyText.headline,
        titleLarge: BillyText.title,
        titleMedium: BillyText.subtitle,
        bodyLarge: BillyText.body,
        bodyMedium: BillyText.body,
        bodySmall: BillyText.caption,
        labelLarge: BillyText.bodyStrong,
      ).apply(bodyColor: BillyColors.textPrimary, displayColor: BillyColors.textPrimary),
      appBarTheme: const AppBarTheme(
        backgroundColor: BillyColors.surface,
        foregroundColor: BillyColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: BillyColors.surface,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: 'NotoSansKR', color: BillyColors.textPrimary, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.2),
        iconTheme: IconThemeData(color: BillyColors.textPrimary),
      ),
      cardTheme: CardThemeData(
        color: BillyColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BillyRadius.lg),
          side: BorderSide.none,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(72, 56),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BillyRadius.md)),
          textStyle: BillyText.bodyStrong,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: BillyColors.primary,
          foregroundColor: BillyColors.onDark,
          elevation: 0,
          minimumSize: const Size(72, 56),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BillyRadius.md)),
          textStyle: BillyText.bodyStrong,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(72, 56),
          side: const BorderSide(color: BillyColors.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BillyRadius.md)),
          textStyle: BillyText.bodyStrong,
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(textStyle: BillyText.bodyStrong, minimumSize: const Size(48, 48))),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(48, 48), iconSize: 26)),
      segmentedButtonTheme: SegmentedButtonThemeData(
        // 고른 칸은 진한 파랑 바탕·흰 글자 — 체크 표시 없이도 한눈에(체크 표시가 폰 폭에서 글을 두 줄로 밀어냈다)
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(48, 50),
          textStyle: BillyText.bodyStrong,
          selectedBackgroundColor: BillyColors.primary,
          selectedForegroundColor: BillyColors.onDark,
          side: const BorderSide(color: BillyColors.border),
        ),
      ),
      listTileTheme: ListTileThemeData(
        titleTextStyle: BillyText.bodyStrong.copyWith(color: BillyColors.textPrimary),
        subtitleTextStyle: BillyText.caption.copyWith(color: BillyColors.textSecondary),
        minVerticalPadding: 10,
      ),
      popupMenuTheme: PopupMenuThemeData(color: BillyColors.surface, surfaceTintColor: BillyColors.surface, textStyle: BillyText.body.copyWith(color: BillyColors.textPrimary)),
      inputDecorationTheme: InputDecorationTheme(
        // 칸 아래 도움말·오류가 한 줄에서 '…'로 잘리지 않게(폰 폭·큰 글자)
        helperMaxLines: 3,
        helperStyle: BillyText.caption.copyWith(color: BillyColors.textSecondary),
        errorMaxLines: 3,
        filled: true,
        fillColor: BillyColors.surface,
        isDense: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        labelStyle: BillyText.body.copyWith(color: BillyColors.textSecondary),
        hintStyle: BillyText.body.copyWith(color: BillyColors.textHint),
        border: outline(BillyColors.border),
        enabledBorder: outline(BillyColors.border),
        focusedBorder: outline(BillyColors.primary, 1.6),
        errorBorder: outline(BillyColors.error),
      ),
      dividerTheme: const DividerThemeData(color: BillyColors.border, thickness: 1, space: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        contentTextStyle: BillyText.body.copyWith(color: BillyColors.onDark),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BillyRadius.md)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: BillyColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BillyRadius.xl)),
        titleTextStyle: BillyText.title.copyWith(color: BillyColors.textPrimary),
        contentTextStyle: BillyText.body.copyWith(color: BillyColors.textPrimary),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: BillyColors.surface,
        showDragHandle: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(BillyRadius.xl))),
      ),
      chipTheme: ChipThemeData(
        labelStyle: BillyText.captionStrong,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        side: const BorderSide(color: BillyColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BillyRadius.sm)),
      ),
    );
  }
}
