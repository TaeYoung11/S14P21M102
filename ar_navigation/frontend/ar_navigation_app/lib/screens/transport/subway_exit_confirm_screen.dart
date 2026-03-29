import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../ar/models/route_step.dart';

/// 지하철 출구 도착 확인 화면.
class SubwayExitConfirmScreen extends StatefulWidget {
  final String exitName;
  final String stationName;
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
    with TickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnim;
  late AnimationController _entryController;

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

    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..forward();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _entryController.dispose();
    _exitController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _confirmAndProceed({String? overrideExitName}) {
    if (RouteManager.instance.isActive) {
      RouteManager.instance.nextStep(overrideNextTitle: overrideExitName);
    } else {
      Navigator.pop(context);
    }
  }

  void _enterEditMode() {
    setState(() => _isEditing = true);
    Future.delayed(const Duration(milliseconds: 100), () {
      _focusNode.requestFocus();
    });
  }

  void _submitEdited() {
    final newExit = _exitController.text.trim();
    if (newExit.isEmpty) return;
    setState(() => _isEditing = false);
    _confirmAndProceed(overrideExitName: newExit);
  }

  Widget _animEntry(int index, Widget child) {
    final d = (index * 0.1).clamp(0.0, 0.6);
    final e = (d + 0.45).clamp(0.0, 1.0);
    return SlideTransition(
      position: Tween<Offset>(begin: const Offset(0, 0.12), end: Offset.zero).animate(
        CurvedAnimation(parent: _entryController, curve: Interval(d, e, curve: Curves.easeOutCubic)),
      ),
      child: FadeTransition(
        opacity: CurvedAnimation(parent: _entryController, curve: Interval(d, e)),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !RouteManager.instance.isActive,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (RouteManager.instance.isActive) {
          await RouteManager.instance.previousStep();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0F1A2E),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                const SizedBox(height: 16),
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
                    icon: Container(
                      width: 42, height: 42,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.arrow_back, color: Colors.white, size: 22),
                    ),
                  ),
                ),

                const Spacer(),

                // 도착 아이콘 (펄스)
                _animEntry(0, ScaleTransition(
                  scale: _pulseAnim,
                  child: Container(
                    width: 110, height: 110,
                    decoration: BoxDecoration(
                      gradient: AppGradients.primary,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.3),
                          blurRadius: 30,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.exit_to_app_rounded, color: Colors.white, size: 52),
                  ),
                )),

                const SizedBox(height: 28),

                // 메인 카드
                _animEntry(1, Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(26),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: _isEditing
                        ? _buildEditPanel()
                        : _buildConfirmPanel(),
                  ),
                )),

                const Spacer(),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConfirmPanel() {
    return Column(
      key: const ValueKey('confirm'),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: AppColors.primarySurface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            widget.stationName,
            style: TextStyle(color: AppColors.primary, fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          '출구에 도착했습니다!',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF1A2B3D)),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.primarySurface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.door_back_door_outlined, color: AppColors.primary, size: 22),
            ),
            const SizedBox(width: 10),
            Text(
              widget.exitName,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Color(0xFF243447)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '위 출구가 맞나요?',
          style: AppTextStyles.muted14.copyWith(fontSize: 15),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 26),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _enterEditMode,
                icon: const Icon(Icons.edit_outlined, size: 20),
                label: const Text('아니에요'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.muted,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  side: BorderSide(color: AppColors.inputBorder, width: 1.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  gradient: AppGradients.primary,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(color: AppColors.primary.withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 4)),
                  ],
                ),
                child: ElevatedButton.icon(
                  onPressed: () => _confirmAndProceed(),
                  icon: const Icon(Icons.check_circle_outline, size: 20),
                  label: const Text('맞아요!'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEditPanel() {
    return Column(
      key: const ValueKey('edit'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 38, height: 38,
              decoration: BoxDecoration(gradient: AppGradients.violet, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.edit_rounded, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 12),
            const Text('출구 번호 수정', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF1A2B3D))),
          ],
        ),
        const SizedBox(height: 8),
        Text('현재 계신 출구 번호 또는 이름을 입력하세요.', style: AppTextStyles.muted14),
        const SizedBox(height: 20),
        TextField(
          controller: _exitController,
          focusNode: _focusNode,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          inputFormatters: [LengthLimitingTextInputFormatter(20)],
          onSubmitted: (_) => _submitEdited(),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            hintText: '예: 4번 출구',
            hintStyle: TextStyle(color: AppColors.mutedLight),
            prefixIcon: const Icon(Icons.door_back_door_outlined),
            filled: true,
            fillColor: AppColors.inputBg,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: AppColors.primary.withValues(alpha: 0.6), width: 2),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            suffixIcon: IconButton(
              icon: const Icon(Icons.clear),
              onPressed: () => _exitController.clear(),
            ),
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => setState(() {
                  _isEditing = false;
                  _exitController.text = widget.exitName;
                }),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.muted,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  side: BorderSide(color: AppColors.inputBorder),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                child: const Text('취소'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  gradient: AppGradients.primary,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(color: AppColors.primary.withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 4)),
                  ],
                ),
                child: ElevatedButton(
                  onPressed: _submitEdited,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  child: const Text('확인 후 이동'),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
