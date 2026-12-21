import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  // ---------- COMMON ----------
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscureText = true;

  // ---------- FORGOT PASSWORD ----------
  bool _showForgot = false;
  bool _otpSent = false;
  bool _obscureNewPass = true;
  bool _obscureConfirmPass = true;
  final _otpController = TextEditingController();
  final _newPassController = TextEditingController();
  final _confirmPassController = TextEditingController();

  // ---------- LOGIN ----------
  Future<void> _login() async {
    setState(() => _isLoading = true);
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (!email.contains('@')) {
      _showSnack('Please enter a valid email');
      setState(() => _isLoading = false);
      return;
    }

    try {
      final resp = await http.post(
        Uri.parse('https://lpg.freesia.ae/api/v1/android/login'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'email': email, 'password': password}),
      );

      if (resp.statusCode == 200) {
        final data = json.decode(resp.body);
        if (data['success'] == true) {
          final prefs = await SharedPreferences.getInstance();
          final userObj = data['user'];
          final fname = (userObj['first_name'] ?? userObj['firstname'])?.toString().trim() ?? '';
          final lname = (userObj['last_name'] ?? userObj['lastname'])?.toString().trim() ?? '';
          final rawUsername = (userObj['username'] ?? userObj['user_name'])?.toString().trim() ?? '';
          String fullName = '$fname $lname'.trim();

          await prefs.setString('userId', userObj['id'].toString());
          await prefs.setString('userEmail', userObj['email'] ?? '');
          await prefs.setString('firstName', fname);
          await prefs.setString('lastName', lname);
          await prefs.setString('username', rawUsername.isNotEmpty ? rawUsername : email);
          await prefs.setString('fullName', fullName);

          if (data['token'] != null && data['token'].toString().isNotEmpty) {
            await prefs.setString('token', data['token'].toString());
          }

          Navigator.pushReplacementNamed(context, '/dashboard');
          return;
        } else {
          _showSnack(data['error'] ?? data['message'] ?? 'Invalid email or password');
        }
      } else if (resp.statusCode == 401 || resp.statusCode == 400) {
        try {
          final data = json.decode(resp.body);
          _showSnack(data['error'] ?? data['message'] ?? 'Invalid email or password');
        } catch (_) {
          _showSnack('Invalid email or password');
        }
      } else {
        try {
          final data = json.decode(resp.body);
          _showSnack(data['error'] ?? data['message'] ?? 'Login failed (${resp.statusCode})');
        } catch (_) {
          _showSnack('Login failed. Please try again.');
        }
      }
    } catch (e) {
      _showSnack('Error: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  // ---------- FORGOT PASSWORD ----------
  Future<void> _sendOtp() async {
    final email = _emailController.text.trim();
    if (!email.contains('@')) {
      _showSnack('Please enter a valid email address');
      return;
    }
    setState(() => _isLoading = true);
    try {
      final resp = await http.post(
        Uri.parse(
          'https://lpg.freesia.ae/api/v1/authRouter/forgot-password',
        ),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'email': email}),
      );
      final data = json.decode(resp.body);
      if (resp.statusCode == 200 && data['success']) {
        setState(() => _otpSent = true);
        _showSnack('OTP sent to $email');
      } else {
        _showSnack(data['message'] ?? data['error'] ?? 'Failed to send OTP');
      }
    } catch (e) {
      _showSnack('Error: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _resendOtp() async {
    final email = _emailController.text.trim();
    if (!email.contains('@')) {
      _showSnack('Enter a valid email');
      return;
    }
    setState(() => _isLoading = true);
    try {
      final resp = await http.post(
        Uri.parse('https://lpg.freesia.ae/api/v1/authRouter/resend-otp'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'email': email}),
      );
      final data = json.decode(resp.body);
      if (resp.statusCode == 200 && data['success']) {
        _showSnack('OTP resent to $email');
      } else {
        _showSnack(data['message'] ?? data['error'] ?? 'Failed to resend OTP');
      }
    } catch (e) {
      _showSnack('Error: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _resetPassword() async {
    final email = _emailController.text.trim();
    final otp = _otpController.text.trim();
    final newPass = _newPassController.text;
    final confirmPass = _confirmPassController.text;

    if (!email.contains('@')) {
      _showSnack('Enter a valid email');
      return;
    }
    if (otp.length != 6) {
      _showSnack('OTP must be 6 digits');
      return;
    }
    if (newPass != confirmPass) {
      _showSnack('Passwords do not match');
      return;
    }
    if (newPass.length < 6) {
      _showSnack('Password must be at least 6 characters');
      return;
    }

    setState(() => _isLoading = true);
    try {
      final resp = await http.post(
        Uri.parse('https://lpg.freesia.ae/api/v1/authRouter/reset-password'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'email': email,
          'otp': otp,
          'newPassword': newPass,
          'confirmPassword': confirmPass,
        }),
      );
      final data = json.decode(resp.body);
      if (resp.statusCode == 200 && data['success']) {
        _showSnack('Password changed successfully');
        setState(() {
          _showForgot = false;
          _otpSent = false;
          _otpController.clear();
          _newPassController.clear();
          _confirmPassController.clear();
        });
      } else {
        _showSnack(data['message'] ?? data['error'] ?? 'Reset failed');
      }
    } catch (e) {
      _showSnack('Error: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: 24.0,
              vertical: 32.0,
            ),
            child: Container(
              padding: const EdgeInsets.all(32.0),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF3F6289).withOpacity(0.08),
                    blurRadius: 24,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/Freesia_logo1.png',
                    height: 120,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.gas_meter,
                      size: 80,
                      color: Color(0xFF3F6289),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    !_showForgot
                        ? 'Welcome Back'
                        : (_otpSent ? 'Reset Password' : 'Forgot Password'),
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF2A3A4A),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    !_showForgot
                        ? 'Smart LPG Meter Reader'
                        : (_otpSent
                              ? 'Enter the OTP code & your new password'
                              : 'Enter your registered email to receive an OTP code'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15, color: Colors.black54),
                  ),
                  const SizedBox(height: 32),

                  // ------------------- EMAIL FIELD -------------------
                  TextField(
                    controller: _emailController,
                    enabled: !_otpSent,
                    style: const TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.w500),
                    decoration: const InputDecoration(
                      labelText: 'Email Address',
                      labelStyle: TextStyle(color: Colors.black87),
                      prefixIcon: Icon(Icons.email_outlined, color: Color(0xFF3F6289)),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ------------------- NORMAL LOGIN -------------------
                  if (!_showForgot) ...[
                    TextField(
                      controller: _passwordController,
                      obscureText: _obscureText,
                      style: const TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.w500),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        labelStyle: const TextStyle(color: Colors.black87),
                        prefixIcon: const Icon(Icons.lock_outline, color: Color(0xFF3F6289)),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureText
                                ? Icons.visibility_off
                                : Icons.visibility,
                            color: const Color(0xFF3F6289),
                          ),
                          onPressed: () =>
                              setState(() => _obscureText = !_obscureText),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _isLoading
                            ? null
                            : () => setState(() {
                                _showForgot = true;
                                _otpSent = false;
                              }),
                        child: const Text(
                          'Forgot Password?',
                          style: TextStyle(
                            color: Color(0xFF3F6289),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _login,
                        style: ElevatedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                height: 24,
                                width: 24,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2.5,
                                ),
                              )
                            : const Text(
                                'Sign In',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                      ),
                    ),
                  ],

                  // ------------------- FORGOT STEP 1: SEND OTP -------------------
                  if (_showForgot && !_otpSent) ...[
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _sendOtp,
                        style: ElevatedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                height: 24,
                                width: 24,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2.5,
                                ),
                              )
                            : const Text(
                                'Send OTP Code',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: () => setState(() {
                          _showForgot = false;
                          _otpSent = false;
                        }),
                        child: const Text(
                          'Back to Sign In',
                          style: TextStyle(color: Colors.black54),
                        ),
                      ),
                    ),
                  ],

                  // ------------------- FORGOT STEP 2: OTP + NEW PASSWORD -------------------
                  if (_showForgot && _otpSent) ...[
                    TextField(
                      controller: _otpController,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      style: const TextStyle(color: Colors.black, fontSize: 18, fontWeight: FontWeight.bold, letterSpacing: 2.0),
                      decoration: const InputDecoration(
                        labelText: 'OTP Code',
                        labelStyle: TextStyle(color: Colors.black87),
                        counterText: '',
                        prefixIcon: Icon(Icons.pin_outlined, color: Color(0xFF3F6289)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _newPassController,
                      obscureText: _obscureNewPass,
                      style: const TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.w500),
                      decoration: InputDecoration(
                        labelText: 'New Password',
                        labelStyle: const TextStyle(color: Colors.black87),
                        prefixIcon: const Icon(Icons.lock_outline, color: Color(0xFF3F6289)),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureNewPass
                                ? Icons.visibility_off
                                : Icons.visibility,
                            color: const Color(0xFF3F6289),
                          ),
                          onPressed: () => setState(
                            () => _obscureNewPass = !_obscureNewPass,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _confirmPassController,
                      obscureText: _obscureConfirmPass,
                      style: const TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.w500),
                      decoration: InputDecoration(
                        labelText: 'Confirm Password',
                        labelStyle: const TextStyle(color: Colors.black87),
                        prefixIcon: const Icon(Icons.lock_outline, color: Color(0xFF3F6289)),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureConfirmPass
                                ? Icons.visibility_off
                                : Icons.visibility,
                            color: const Color(0xFF3F6289),
                          ),
                          onPressed: () => setState(
                            () => _obscureConfirmPass = !_obscureConfirmPass,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _isLoading ? null : _resendOtp,
                        child: const Text(
                          'Resend OTP',
                          style: TextStyle(
                            color: Color(0xFF3F6289),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _isLoading
                                ? null
                                : () => setState(() {
                                    _showForgot = false;
                                    _otpSent = false;
                                    _otpController.clear();
                                    _newPassController.clear();
                                    _confirmPassController.clear();
                                  }),
                            child: const Text(
                              'Cancel',
                              style: TextStyle(color: Colors.black54),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _isLoading ? null : _resetPassword,
                            child: _isLoading
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text(
                                    'Reset Password',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: const SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: 16.0),
          child: Text(
            'Developed by RAJYUG IT SOLUTIONS LLC',
            style: TextStyle(
              fontSize: 12,
              color: Colors.black45,
              letterSpacing: 0.5,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
