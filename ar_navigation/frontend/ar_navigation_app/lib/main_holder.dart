import 'package:flutter/material.dart';

class MainHolder extends StatefulWidget {
  const MainHolder({super.key});

  @override
  State<MainHolder> createState() => _MainHolderState();
}

class _MainHolderState extends State<MainHolder> {
  int _selectedIndex = 2; // 초기값 Home

  // 나중에 각 화면 파일을 만들어서 여기에 넣어주면 됩니다!
  final List<Widget> _screens = [
    const Center(child: Text('목적지 변경 화면')),
    const Center(child: Text('설정 화면')),
    const Center(child: Text('Home (지도) 화면')),
    const Center(child: Text('AR 가이드 화면')),
    const Center(child: Text('진동 설정')),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack을 쓰면 탭 이동 시 기존 화면 상태가 유지되어 효율적입니다.
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 10)],
        ),
        child: BottomNavigationBar(
          currentIndex: _selectedIndex,
          onTap: (index) => setState(() => _selectedIndex = index),
          type: BottomNavigationBarType.fixed,
          backgroundColor: Colors.white,
          selectedItemColor: Theme.of(context).primaryColor,
          unselectedItemColor: Colors.grey,
          selectedLabelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          unselectedLabelStyle: const TextStyle(fontSize: 12),
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.edit_location_alt_outlined), activeIcon: Icon(Icons.edit_location_alt), label: 'AR변경'),
            BottomNavigationBarItem(icon: Icon(Icons.settings_outlined), activeIcon: Icon(Icons.settings), label: '설정'),
            BottomNavigationBarItem(icon: Icon(Icons.home_outlined), activeIcon: Icon(Icons.home), label: 'Home'),
            BottomNavigationBarItem(icon: Icon(Icons.view_in_ar_outlined), activeIcon: Icon(Icons.view_in_ar), label: 'AR가기'),
            BottomNavigationBarItem(icon: Icon(Icons.vibration_outlined), activeIcon: Icon(Icons.vibration), label: '진동'),
          ],
        ),
      ),
    );
  }
}