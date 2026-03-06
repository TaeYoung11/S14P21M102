import 'package:flutter/material.dart';
import 'permission_screen.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AR Navigation',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0351C1)),
        scaffoldBackgroundColor: const Color(0xFFF8F9FA),
      ),
      // 최초 실행 시 권한 설정 화면 노출
      home: const PermissionScreen(),
    );
  }
}