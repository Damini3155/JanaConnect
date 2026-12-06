import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:geo_tag_camera/app/routes.dart';
import 'package:geo_tag_camera/app/theme.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/core/constants/staff_directory.dart';
import 'package:geo_tag_camera/core/widgets/app_logo.dart';
import 'package:geo_tag_camera/features/auth/services/auth_service.dart';

/// Simplified Login screen with Mobile OTP as primary and separate Employee login.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phoneController = TextEditingController();
  String _selectedLang = 'English';
  String? _phoneError;

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _onSendOtp() async {
    final authService = Provider.of<AuthService>(context, listen: false);
    setState(() => _phoneError = null);
    try {
      final autoVerified = await authService.sendOtp(_phoneController.text);
      if (!mounted) return;
      if (autoVerified) {
        // Android read the SMS by itself — skip the OTP screen.
        final registered = await authService.finishAutoVerification();
        if (!mounted) return;
        if (registered) {
          Navigator.pushNamedAndRemoveUntil(context, AppRoutes.citizenHome, (_) => false);
        } else {
          Navigator.pushNamed(context, AppRoutes.register);
        }
        return;
      }
      Navigator.pushNamed(context, AppRoutes.otp);
    } catch (e) {
      if (mounted) setState(() => _phoneError = e.toString());
    }
  }

  void _routeByUserRole(String role) {
    switch (role) {
      case UserRole.admin:
        Navigator.pushReplacementNamed(context, AppRoutes.adminDashboard);
        break;
      case UserRole.worker:
        Navigator.pushReplacementNamed(context, AppRoutes.workerHome);
        break;
      case UserRole.citizen:
      default:
        Navigator.pushReplacementNamed(context, AppRoutes.citizenHome);
        break;
    }
  }

  void _onDevRoleLogin(String role) {
    final authService = Provider.of<AuthService>(context, listen: false);
    authService.devSwitchRole(role);
    _routeByUserRole(role);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Language Selector Header
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.translate, size: 16, color: AppColors.primary),
                        const SizedBox(width: 6),
                        DropdownButton<String>(
                          value: _selectedLang,
                          underline: const SizedBox(),
                          isDense: true,
                          style: const TextStyle(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'English', child: Text('English')),
                            DropdownMenuItem(value: 'मराठी', child: Text('मराठी')),
                            DropdownMenuItem(value: 'हिंदी', child: Text('हिंदी')),
                          ],
                          onChanged: (val) {
                            if (val != null) setState(() => _selectedLang = val);
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // Header Branding Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.outline),
                ),
                child: Column(
                  children: [
                    const AppLogo(size: 64, showBackground: false),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.account_balance, size: 14, color: AppColors.primary),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Official Pimpri Chinchwad Municipal Corporation',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.primary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      AppConstants.appName,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Citizen Civic Portal • नागरिक नागरी सेवा पोर्टल',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // Citizen Login Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.outline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'Citizen Login',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.onSurface,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.successLight,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.verified_user_outlined, size: 12, color: AppColors.success),
                              SizedBox(width: 4),
                              Text(
                                'OTP Secured',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.success,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Login instantly using OTP sent to your registered mobile',
                      style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 16),

                    ...[
                      const Text(
                        'Enter 10-Digit Mobile Number *',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        maxLength: 10,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onFieldSubmitted: (_) => _onSendOtp(),
                        decoration: InputDecoration(
                          counterText: '',
                          errorText: _phoneError,
                          errorMaxLines: 3,
                          prefixIcon: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                            child: Text(
                              '+91',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                          hintText: '10-digit mobile number',
                          fillColor: AppColors.surfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Row(
                        children: [
                          Icon(Icons.sms_outlined, size: 14, color: AppColors.onSurfaceVariant),
                          SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'A 6-digit verification code will be sent via SMS',
                              style: TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: ElevatedButton.icon(
                          onPressed: context.watch<AuthService>().isLoading ? null : _onSendOtp,
                          icon: context.watch<AuthService>().isLoading
                              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.arrow_forward_rounded, color: Colors.white),
                          label: const Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'Get OTP / Send OTP',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                              ),
                              Text(
                                'ओटीपी मिळवा (Marathi)',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w400),
                              ),
                            ],
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 14),
                    const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline, size: 16, color: AppColors.onSurfaceVariant),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'New here? Just verify your number — you will be asked for your details after the OTP.',
                            style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Employee & Staff Section (Separate & Clear)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.shield_outlined, color: AppColors.primary, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text(
                                'PCMC Staff & Officer Login',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'Staff Only',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Authorized municipal officers & field engineers',
                            style: TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.arrow_circle_right_outlined, color: AppColors.primary, size: 28),
                      onPressed: () => _showEmployeeModal(context),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              const Text(
                'Protected by DigiLocker & Civic OAuth 2.0',
                style: TextStyle(fontSize: 11, color: AppColors.onSurfaceMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showStaffPicker(BuildContext ctx) {
    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (_, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Select Your Profile',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.primary),
            ),
            const SizedBox(height: 4),
            const Text(
              'Department in-charges (demo accounts)',
              style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant),
            ),
            for (final dept in StaffDirectory.departments) ...[
              Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 4),
                child: Text(
                  dept.toUpperCase(),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.onSurfaceVariant, letterSpacing: 0.6),
                ),
              ),
              for (final s in StaffDirectory.forDepartment(dept))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: AppColors.primary.withValues(alpha: 0.1),
                    child: Text(s.name[0], style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700)),
                  ),
                  title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${s.designation} • ${s.id}'),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    Provider.of<AuthService>(context, listen: false).loginAsStaff(s);
                    Navigator.pushReplacementNamed(context, AppRoutes.workerHome);
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  void _showEmployeeModal(BuildContext ctx) {
    showModalBottomSheet(
      context: ctx,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Municipal Staff Portal',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.primary),
              ),
              const SizedBox(height: 6),
              const Text(
                'Select your official staff role to access operations',
                style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.admin_panel_settings_outlined, color: AppColors.primary),
                title: const Text('Municipal Admin Dashboard', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Manage complaints, assign engineers & view analytics'),
                onTap: () {
                  Navigator.pop(context);
                  _onDevRoleLogin(UserRole.admin);
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.engineering_outlined, color: AppColors.primary),
                title: const Text('Department In-charge Login', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Select your name to view assigned tasks'),
                onTap: () {
                  Navigator.pop(context);
                  _showStaffPicker(ctx);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
