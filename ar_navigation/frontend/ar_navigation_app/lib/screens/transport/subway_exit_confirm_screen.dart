import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../ar/models/route_step.dart';

/// 지하철 출구 도착 확인 화면.
///
/// 도보 AR 이동 중 [start_exit_x/y] 또는 [end_exit_x/y] 좌표에
/// 도착했을 때 표시됩니다.
///
/// - 확인(맞아요): 로딩 화면으로 이동 (다음 여정 단계)
/// - 아니에요: 출구 번호/이름을 직접 입력하여 수정
class SubwayExitConfirmScreen extends StatefulWidget {
  /// API에서 내려온 원본 출구 이름 또는 번호 (예: "4번 출구")
  final String exitName;

  /// 역 이름 (예: "역삼역")
  final String stationName;

  /// 현재 RouteStep (다음 단계 전환에 사용)
  final RouteStep? routeStep;

  const SubwayExitConfirmScreen({
    super.key,
    required this.exitName,
    required this.stationName,
    this.routeStep,
  });

  @override
  State<SubwayExitConfirmScreen> createState() =>
      _SubwayExitConfirmScreenState();
}

class _SubwayExitConfirmScreenState extends State<SubwayExitConfirmScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnim;

  // 출구 번호 수정 모드
  bool _isEditing = false;
  final _exitController = TextEditingController();
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _exitController.text = widget.exitName;

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    _pulseAnim = Tween<double>(begin: 0.95, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _exitController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  // ─── Actions ────────────────────────────────────────────────────────────────

  /// 출구가 맞을 때 → 다음 여정 단계(로딩 화면)로 이동
  void _confirmAndProceed({String? overrideExitName}) {
    if (RouteManager.instance.isActive) {
      RouteManager.instance.nextStep(overrideNextTitle: overrideExitName);
    } else {
      Navigator.pop(context);
    }
  }

  /// 출구가 틀렸을 때 → 편집 모드 전환
  void _enterEditMode() {
    setState(() => _isEditing = true);
    Future.delayed(const Duration(milliseconds: 100), () {
      _focusNode.requestFocus();
    });
  }

  /// 수정된 출구 번호로 확인
  void _submitEdited() {
    final newExit = _exitController.text.trim();
    if (newExit.isEmpty) return;

    // 편집 완료 후 확인 진행
    setState(() => _isEditing = false);
    _confirmAndProceed(overrideExitName: newExit);
  }

  // ─── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !RouteManager.instance.isActive,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        // 활성 여정 중에는 뒤로가기 → 이전 단계
        if (RouteManager.instance.isActive) {
          await RouteManager.instance.previousStep();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF1A1A2E),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                const SizedBox(height: 16),
                // 뒤로가기
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    onPressed: () {
                      if (RouteManager.instance.isActive) {
                        RouteManager.instance.previousStep();
                      } else {
                        Navigator.pop(context);
                      }
                    },
                    icon: const CircleAvatar(
                      backgroundColor: Colors.white24,
                      child: Icon(Icons.arrow_back, color: Colors.white),
                    ),
                  ),
                ),

                const Spacer(),

                // ── 도착 아이콘 (펄스 애니메이션) ──
                ScaleTransition(
                  scale: _pulseAnim,
                  child: Container(
                    padding: const EdgeInsets.all(28),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.4),
                        width: 2,
                      ),
                    ),
                    child: const Icon(
                      Icons.exit_to_app_rounded,
                      color: AppColors.primary,
                      size: 64,
                    ),
                  ),
                ),

                const SizedBox(height: 28),

                // ── 메인 카드 ──
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.2),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: _isEditing
                      ? _buildEditPanel()
                      : _buildConfirmPanel(),
                ),

                const Spacer(),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ─── 확인 패널 ─────────────────────────────────────────────────────────────

  Widget _buildConfirmPanel() {
    return Column(
      children: [
        // 역 이름 배지
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            widget.stationName,
            style: const TextStyle(
              color: AppColors.primary,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),

        const SizedBox(height: 16),

        // 제목
        const Text(
          '출구에 도착했습니다!',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: Color(0xFF1A1A2E),
          ),
          textAlign: TextAlign.center,
        ),

        const SizedBox(height: 10),

        // 출구 번호
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.door_back_door_outlined,
                color: Colors.black45, size: 20),
            const SizedBox(width: 6),
            Text(
              widget.exitName,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w600,
                color: Color(0xFF334155),
              ),
            ),
          ],
        ),

        const SizedBox(height: 6),

        const Text(
          '위 출구가 맞나요?',
          style: TextStyle(fontSize: 14, color: Colors.black54),
          textAlign: TextAlign.center,
        ),

        const SizedBox(height: 24),

        // ── 버튼 행 ──
        Row(
          children: [
            // 아니에요 버튼
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _enterEditMode,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('아니에요'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.black54,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  side: const BorderSide(color: Colors.black26, width: 1.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            // 맞아요 버튼
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () => _confirmAndProceed(),
                icon: const Icon(Icons.check_circle_outline, size: 18),
                label: const Text('맞아요!'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ─── 출구 수정 패널 ────────────────────────────────────────────────────────

  Widget _buildEditPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '출구 번호 수정',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Color(0xFF1A1A2E),
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          '현재 계신 출구 번호 또는 이름을 입력하세요.',
          style: TextStyle(fontSize: 13, color: Colors.black54),
        ),

        const SizedBox(height: 18),

        // 텍스트 필드
        TextField(
          controller: _exitController,
          focusNode: _focusNode,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          inputFormatters: [LengthLimitingTextInputFormatter(20)],
          onSubmitted: (_) => _submitEdited(),
          decoration: InputDecoration(
            hintText: '예: 4번 출구',
            prefixIcon: const Icon(Icons.door_back_door_outlined),
            filled: true,
            fillColor: const Color(0xFFF1F5F9),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: AppColors.primary.withValues(alpha: 0.6),
                width: 2,
              ),
            ),
            suffixIcon: IconButton(
              icon: const Icon(Icons.clear),
              onPressed: () => _exitController.clear(),
            ),
          ),
        ),

        const SizedBox(height: 20),

        // 버튼 행
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => setState(() {
                  _isEditing = false;
                  _exitController.text = widget.exitName;
                }),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.black54,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  side: const BorderSide(color: Colors.black26),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text('취소'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                onPressed: _submitEdited,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text('확인 후 이동'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
