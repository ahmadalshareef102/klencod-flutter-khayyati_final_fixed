import 'package:flutter/material.dart';

import 'theme/app_theme.dart';

/// صفحة بخلفية داكنة وشعار مركز تعز (للدخول والإعداد الأولي).
class BrandPage extends StatelessWidget {
  const BrandPage({
    super.key,
    required this.child,
    this.title = 'خياطتي',
    this.subtitle = 'نظام إدارة الخياطة والتفصيل',
    this.logoSize = 168,
  });

  final Widget child;
  final String title;
  final String subtitle;
  final double logoSize;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.dark(Brand.burgundy),
      child: Builder(
        builder: (context) => Scaffold(
          body: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Brand.ink, Color(0xFF2A0F18)],
              ),
            ),
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: logoSize,
                            height: logoSize,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                  color: Brand.gold.withValues(alpha: 0.7), width: 2),
                              boxShadow: [
                                BoxShadow(
                                  color: Brand.gold.withValues(alpha: 0.18),
                                  blurRadius: 30,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: ClipOval(
                              child: Image.asset('assets/brand/mt_logo.png', fit: BoxFit.cover),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                            color: Brand.goldSoft,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 14, color: Color(0xFFCFC3B0)),
                        ),
                        const SizedBox(height: 28),
                        child,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
