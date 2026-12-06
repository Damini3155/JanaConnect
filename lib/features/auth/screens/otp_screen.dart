import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:geo_tag_camera/app/routes.dart';
import 'package:geo_tag_camera/app/theme.dart';
import 'package:geo_tag_camera/features/auth/services/auth_service.dart';

/// Step 2 of citizen login: enter the 6-digit OTP sent by SMS.
/// Registered numbers go to the home screen; new numbers go to registration.
class OtpScreen extends StatefulWidget {
  const OtpScreen({super.key});

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final _otpController = TextEditingController();
  String? _error;
  int _secondsLeft = 30;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    setState(() => _secondsLeft = 30);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (_secondsLeft <= 1) {
        t.cancel();
        setState(() => _secondsLeft = 0);
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _otpController.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final auth = Provider.of<AuthService>(context, listen: false);
    setState(() => _error = null);
    try {
      final registered = await auth.verifyOtp(_otpController.text);
      if (!mounted) return;
      _goNext(registered);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _goNext(bool registered) {
    if (registered) {
      Navigator.pushNamedAndRemoveUntil(context, AppRoutes.citizenHome, (_) => false);
    } else {
      Navigator.pushReplacementNamed(context, AppRoutes.register);
    }
  }

  Future<void> _resend() async {
    final auth = Provider.of<AuthService>(context, listen: false);
    setState(() => _error = null);
    try {
      final autoVerified = await auth.sendOtp(auth.pendingPhone ?? '', resend: true);
      if (!mounted) return;
      if (autoVerified) {
        _goNext(await auth.finishAutoVerification());
        return;
      }
      _startTimer();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('A new OTP has been sent.')),
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthService>(context);
    final phone = auth.pendingPhone ?? '';
    final shownPhone = phone.length == 10 ? '+91 ${phone.substring(0, 5)} ${phone.substring(5)}' : phone;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Verify Mobile Number')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.sms_outlined, size: 48, color: AppColors.primary),
              const SizedBox(height: 16),
              const Text(
                'Enter the 6-digit OTP',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.onSurface),
              ),
              const SizedBox(height: 6),
              Text(
                'Sent by SMS to $shownPhone',
                style: const TextStyle(fontSize: 14, color: AppColors.onSurfaceVariant),
              ),
              if (!auth.firebaseEnabled) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Demo mode (Firebase not connected): use OTP ${AuthService.demoOtp}',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              TextField(
                controller: _otpController,
                keyboardType: TextInputType.number,
                autofocus: true,
                maxLength: 6,
                textAlign: TextAlign.center,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: const TextStyle(fontSize: 28, letterSpacing: 12, fontWeight: FontWeight.w700),
                decoration: const InputDecoration(counterText: '', hintText: '••••••'),
                onChanged: (v) {
                  if (v.length == 6 && !auth.isLoading) _verify();
                },
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 13)),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: auth.isLoading ? null : _verify,
                  child: auth.isLoading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                        )
                      : const Text('Verify & Continue'),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: _secondsLeft > 0
                    ? Text(
                        'Resend OTP in $_secondsLeft s',
                        style: const TextStyle(color: AppColors.onSurfaceVariant),
                      )
                    : TextButton(
                        onPressed: auth.isLoading ? null : _resend,
                        child: const Text('Resend OTP'),
                      ),
              ),
              Center(
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Change mobile number'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
