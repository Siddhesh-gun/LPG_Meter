import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/custom_bottom_nav_bar.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  String? _userId;
  String? _username;
  String? _userHandle;
  String? _email;
  String? _meternumber;
  String? _photo;
  String? _address;

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  String _cleanUsername(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    String val = raw.trim();
    if (val.contains('@')) {
      val = val.split('@').first;
    }
    return val;
  }

  String _formatFullName(String? fname, String? lname, String? name, String? email) {
    final first = fname?.trim() ?? '';
    final last = lname?.trim() ?? '';
    if (first.isNotEmpty || last.isNotEmpty) {
      return '$first $last'.trim();
    }
    final rawName = name?.trim() ?? '';
    if (rawName.isNotEmpty && !rawName.contains('@')) {
      return rawName;
    }
    if (email != null && email.contains('@')) {
      final userPart = email.split('@').first;
      String cleaned = userPart.replaceAll(RegExp(r'\d+'), '');
      if (cleaned.isEmpty) cleaned = userPart;
      final parts = cleaned.split(RegExp(r'[\._\s]+')).where((p) => p.isNotEmpty).toList();
      if (parts.isNotEmpty) {
        return parts.map((p) => p[0].toUpperCase() + (p.length > 1 ? p.substring(1) : '')).join(' ');
      }
      return userPart;
    }
    return 'Customer';
  }

  Future<void> _loadUserData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      final token = prefs.getString('token');
      final userEmail = prefs.getString('userEmail') ?? '';

      final savedFname = prefs.getString('firstName') ?? '';
      final savedLname = prefs.getString('lastName') ?? '';
      final savedUsername = prefs.getString('username') ?? '';

      String displayName = _formatFullName(savedFname, savedLname, null, userEmail);
      if (mounted) {
        setState(() {
          _username = displayName;
          if (savedUsername.isNotEmpty) _userHandle = _cleanUsername(savedUsername);
        });
      }

      if (userId != null) {
        final response = await http.get(
          Uri.parse('https://lpg.freesia.ae/api/v1/android/user/$userId'),
          headers: {
            'Content-Type': 'application/json',
            if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          },
        );

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          final userObj = data['user'];
          final rawPhoto = userObj['photo'] ?? userObj['profile_image'];
          final fname = (userObj['first_name'] ?? userObj['firstname'])?.toString().trim();
          final lname = (userObj['last_name'] ?? userObj['lastname'])?.toString().trim();
          final rawHandle = (userObj['username'] ?? userObj['user_name'])?.toString().trim() ?? '';
          final emailAddr = userObj['email']?.toString().trim() ?? userEmail;
          final handle = _cleanUsername(rawHandle);

          String fullName = _formatFullName(fname, lname, userObj['name']?.toString(), emailAddr);

          if (mounted) {
            setState(() {
              _userId = userObj['id'].toString();
              _userHandle = handle.isNotEmpty ? handle : (_cleanUsername(savedUsername).isNotEmpty ? _cleanUsername(savedUsername) : _cleanUsername(emailAddr));
              _username = fullName;
              _email = emailAddr;
              _meternumber = userObj['meternumber'];
              _photo = _formatPhotoUrl(rawPhoto);
              _address = userObj['full_address'];
            });
          }
        } else {
          throw Exception('Failed to load user data: ${response.body}');
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error loading profile: $e')));
      }
    }
  }

  String? _formatPhotoUrl(String? url) {
    if (url == null || url.trim().isEmpty) return null;
    url = url.trim();
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }
    if (url.startsWith('/')) {
      return 'https://lpg.freesia.ae$url';
    }
    return 'https://lpg.freesia.ae/$url';
  }

  Future<void> _logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    if (!mounted) return;
    Navigator.pushReplacementNamed(context, '/login');
  }

  @override
  Widget build(BuildContext context) {
    const primaryBlue = Color(0xFF3F6289);

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: Colors.white,
            size: 20,
          ),
          onPressed: () =>
              Navigator.pushReplacementNamed(context, '/dashboard'),
        ),
        title: const Text(
          'My Profile',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: primaryBlue,
        elevation: 0,
        actions: [],
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          children: [
            // Header Profile Area
            Container(
              width: double.infinity,
              padding: const EdgeInsets.only(bottom: 30, top: 20),
              decoration: const BoxDecoration(
                color: primaryBlue,
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(32),
                  bottomRight: Radius.circular(32),
                ),
              ),
              child: Column(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 4),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.1),
                          blurRadius: 10,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: CircleAvatar(
                      radius: 55,
                      backgroundColor: Colors.white,
                      child: _photo != null
                          ? ClipOval(
                              child: Image.network(
                                _photo!,
                                width: 110,
                                height: 110,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Icon(
                                  Icons.person_rounded,
                                  size: 55,
                                  color: primaryBlue,
                                ),
                              ),
                            )
                          : const Icon(
                              Icons.person_rounded,
                              size: 55,
                              color: primaryBlue,
                            ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      _username ?? 'Loading...',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Profile Details Card
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.04),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Account Information',
                        style: TextStyle(
                          fontSize: 18,
                          color: Color(0xFF2A3A4A),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 20),
                      _buildProfileItem(
                        Icons.person_pin_outlined,
                        'Username',
                        _userHandle ?? _username ?? _userId ?? "Loading...",
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Divider(color: Color(0xFFE2E8F0)),
                      ),
                      _buildProfileItem(
                        Icons.person_outline_rounded,
                        'Full Name',
                        _username ?? "Loading...",
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Divider(color: Color(0xFFE2E8F0)),
                      ),
                      _buildProfileItem(
                        Icons.email_outlined,
                        'Email Address',
                        _email ?? "Loading...",
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Divider(color: Color(0xFFE2E8F0)),
                      ),
                      _buildProfileItem(
                        Icons.gas_meter_outlined,
                        'Meter Number',
                        _meternumber ?? "Loading...",
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Divider(color: Color(0xFFE2E8F0)),
                      ),
                      _buildProfileItem(
                        Icons.location_on_outlined,
                        'Address',
                        _address ?? "Loading...",
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 32),

            // Contact Us Button
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton(
                  onPressed: () => Navigator.pushNamed(context, '/contact-us'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryBlue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    elevation: 2,
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.headset_mic_rounded, size: 22),
                      SizedBox(width: 10),
                      Text(
                        'Contact Us',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Logout Button
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton(
                  onPressed: _logout,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFEE2E2),
                    foregroundColor: const Color(0xFFEF4444),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    elevation: 0,
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.logout_rounded, size: 22),
                      SizedBox(width: 8),
                      Text(
                        'Logout',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
      bottomNavigationBar: const CustomBottomNavigationBar(currentIndex: 4),
    );
  }

  Widget _buildProfileItem(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: const Color(0xFF3F6289), size: 22),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF64748B),
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    color: Color(0xFF2A3A4A),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
