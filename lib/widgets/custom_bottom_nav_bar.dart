import 'dart:math' as math;
import 'package:flutter/material.dart';

class CustomBottomNavigationBar extends StatelessWidget {
  final int currentIndex;

  const CustomBottomNavigationBar({
    super.key,
    required this.currentIndex,
  });

  void _onTabTapped(BuildContext context, int index) {
    if (index == currentIndex) return;

    switch (index) {
      case 0:
        Navigator.pushReplacementNamed(context, '/dashboard');
        break;
      case 1:
        Navigator.pushReplacementNamed(context, '/bills');
        break;
      case 2:
        if (ModalRoute.of(context)?.settings.name == '/meter-capture') {
          return;
        }
        Navigator.pushNamed(context, '/meter-capture');
        break;
      case 3:
        Navigator.pushReplacementNamed(context, '/statement');
        break;
      case 4:
        Navigator.pushReplacementNamed(context, '/profile');
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    const primaryBlue = Color(0xFF3F6289);
    const unselectedColor = Color(0xFF94A3B8);
    final isUploadSelected = currentIndex == 2;

    return SizedBox(
      height: 75,
      child: Stack(
        alignment: Alignment.bottomCenter,
        clipBehavior: Clip.none,
        children: [
          // ---------------- FLOATING COMPACT BAR ----------------
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            height: 60,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.08),
                  blurRadius: 16,
                  spreadRadius: 1,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                // Tab 0: Home
                _buildNavItem(
                  context: context,
                  index: 0,
                  icon: Icons.home_rounded,
                  label: 'Home',
                  isSelected: currentIndex == 0,
                  primaryColor: primaryBlue,
                  unselectedColor: unselectedColor,
                ),

                // Tab 1: Bills
                _buildNavItem(
                  context: context,
                  index: 1,
                  icon: Icons.receipt_long_rounded,
                  label: 'Bills',
                  isSelected: currentIndex == 1,
                  primaryColor: primaryBlue,
                  unselectedColor: unselectedColor,
                ),

                // Gap for Center Upload Button
                const SizedBox(width: 52),

                // Tab 3: Statement
                _buildNavItem(
                  context: context,
                  index: 3,
                  icon: Icons.assignment_rounded,
                  label: 'Statement',
                  isSelected: currentIndex == 3,
                  primaryColor: primaryBlue,
                  unselectedColor: unselectedColor,
                ),

                // Tab 4: Profile
                _buildNavItem(
                  context: context,
                  index: 4,
                  icon: Icons.person_rounded,
                  label: 'Profile',
                  isSelected: currentIndex == 4,
                  primaryColor: primaryBlue,
                  unselectedColor: unselectedColor,
                ),
              ],
            ),
          ),

          // ---------------- CENTER DIAMOND UPLOAD BUTTON ----------------
          Positioned(
            top: -4,
            child: GestureDetector(
              onTap: () => _onTabTapped(context, 2),
              behavior: HitTestBehavior.opaque,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Transform.rotate(
                    angle: math.pi / 4,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: isUploadSelected ? primaryBlue : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isUploadSelected
                              ? primaryBlue
                              : const Color(0xFFCBD5E1),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: isUploadSelected
                                ? primaryBlue.withOpacity(0.35)
                                : Colors.black.withOpacity(0.08),
                            blurRadius: isUploadSelected ? 14 : 8,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Transform.rotate(
                        angle: -math.pi / 4,
                        child: Icon(
                          Icons.qr_code_scanner_rounded,
                          color:
                              isUploadSelected ? Colors.white : unselectedColor,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Upload',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: isUploadSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: isUploadSelected ? primaryBlue : unselectedColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem({
    required BuildContext context,
    required int index,
    required IconData icon,
    required String label,
    required bool isSelected,
    required Color primaryColor,
    required Color unselectedColor,
  }) {
    return InkWell(
      onTap: () => _onTabTapped(context, index),
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: isSelected ? 24 : 22,
              color: isSelected ? primaryColor : unselectedColor,
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? primaryColor : unselectedColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
